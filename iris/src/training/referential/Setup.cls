Include Ensemble

/// Installs the patient referential flow in the TRAINING namespace (and only there): every ADT message received by the
/// "Patient Information from IHE PAM" services (and every ORU message received by the "LAB RESULT from DGLAB" ones) is also sent to the "Patient Referential Router", which transforms it
/// (training.referential.ADTToPatient) and stores the patient identity in the table data.patient through the operation
/// "Patient Referential".
/// <example>
/// do ##class(training.referential.Setup).Install()
/// </example>
/// The productions of the namespace are not always the ones of the sources (TRAINING may run DGLABPKG.FoundationProduction), so the items
/// are merged into every production that exists here. Idempotent: running it again replaces the two items by their current
/// definition and does not duplicate the target in the services. The same &lt;Item&gt; definitions are in TRAININGPKG.FoundationProduction.
Class training.referential.Setup Extends %RegisteredObject
{

Parameter NAMESPACE = "TRAINING";

/// Productions that get the flow (when they exist in the namespace)
Parameter PRODUCTIONS = "TRAININGPKG.FoundationProduction,DGLABPKG.FoundationProduction";

/// Name of the router, which is added to the targets of the ADT services
Parameter ROUTER = "Patient Referential Router";

/// Services whose messages feed the referential (ADT of IHE PAM, ORU of the lab): their name starts with one of these prefixes
Parameter SERVICEPREFIXES = "Patient Information from IHE PAM,LAB RESULT from DGLAB";

XData Items
{
<Items>
  <Item Name="Patient Referential Router" Category="Patient Referential" ClassName="EnsLib.HL7.MsgRouter.RoutingEngine" PoolSize="1" Enabled="true" Foreground="false" Comment="Sends the identity of every ADT to the patient referential (data.patient)" LogTraceEvents="true" Schedule="">
    <Setting Target="Host" Name="BusinessRuleName">training.referential.Rules</Setting>
    <Setting Target="Host" Name="Validation"></Setting>
  </Item>
  <Item Name="Patient Referential" Category="Patient Referential" ClassName="training.referential.PatientOperation" PoolSize="1" Enabled="true" Foreground="false" Comment="Creates or updates the patient (by IPP) in the table data.patient" LogTraceEvents="true" Schedule="">
  </Item>
</Items>
}

/// Adds the items to every production of the namespace and the router to the targets of the ADT services. When pUpdate is 1
/// and the production is running, it is updated.
ClassMethod Install(pUpdate As %Boolean = 1) As %Status
{
	If $Namespace '= ..#NAMESPACE Quit $$$ERROR($$$GeneralError, "The patient referential is installed in the namespace " _ ..#NAMESPACE _ " only (current: " _ $Namespace _ ")")
	Set tSC = ..BuildIndex()
	Quit:$$$ISERR(tSC) tSC
	Set tList = ..#PRODUCTIONS
	For i = 1:1:$Length(tList, ",") {
		Set tProduction = $Piece(tList, ",", i)
		Continue:'##class(Ens.Config.Production).%ExistsId(tProduction)
		Set tSC = ..AddToProduction(tProduction, pUpdate)
		Quit:$$$ISERR(tSC)
	}
	Quit tSC
}

/// Index on the IPP of the referential (the lookup key of every ADT); built once, for the patients already there
ClassMethod BuildIndex() As %Status
{
	Quit:$Data(^data.patientI("IPPIdx")) $$$OK
	Quit ##class(data.patient).%BuildIndices($ListBuild("IPPIdx"))
}

ClassMethod AddToProduction(pProduction As %String, pUpdate As %Boolean = 1) As %Status
{
	Set tSC = $$$OK
	Try {
		Set tProd = ##class(Ens.Config.Production).%OpenId(pProduction)
		If '$IsObject(tProd) {
			Set tSC = $$$ERROR($$$GeneralError, "Production " _ pProduction _ " not found in namespace " _ $Namespace)
			Quit
		}

		Set tXData = ##class(%Dictionary.CompiledXData).%OpenId($ClassName() _ "||Items")
		Set tReader = ##class(%XML.Reader).%New()
		Set tSC = tReader.OpenStream(tXData.Data)
		Quit:$$$ISERR(tSC)
		Do tReader.Correlate("Item", "Ens.Config.Item")

		// the two items are owned by this class: an existing one is replaced by the current definition
		While tReader.Next(.tItem, .tSC) {
			For i = tProd.Items.Count():-1:1 {
				If tProd.Items.GetAt(i).Name = tItem.Name {
					Do tProd.Items.RemoveAt(i)
					Quit
				}
			}
			Do tProd.Items.Insert(tItem)
		}
		Quit:$$$ISERR(tSC)

		// the ADT services also send their messages to the router
		Set tServices = 0
		For i = 1:1:tProd.Items.Count() {
			Set tItem = tProd.Items.GetAt(i)
			Continue:'..IsFeeder(tItem.Name)
			Set tServices = tServices + ..AddTarget(tItem)
		}

		Set tSC = tProd.%Save()
		Quit:$$$ISERR(tSC)
		Set tSC = tProd.SaveToClass()
		Quit:$$$ISERR(tSC)
		Set tSC = $System.OBJ.Compile(pProduction, "ck-d")
		Quit:$$$ISERR(tSC)
		Write pProduction, ": referential items installed, router added to ", tServices, " service(s)", !

		// release the production definition before updating (a stale reference makes Ens.Director fail)
		Set (tProd, tReader, tItem, tXData) = ""
		If pUpdate && ##class(Ens.Director).IsProductionRunning(pProduction) {
			Set tSC = ##class(Ens.Director).UpdateProduction()
		}
	} Catch ex {
		Set tSC = ex.AsStatus()
	}
	Quit tSC
}

/// 1 when the item is a service that feeds the referential (its name starts with one of SERVICEPREFIXES)
ClassMethod IsFeeder(pName As %String) As %Boolean [ Private ]
{
	Set tPrefixes = ..#SERVICEPREFIXES
	For i = 1:1:$Length(tPrefixes, ",") {
		Set tPrefix = $Piece(tPrefixes, ",", i)
		Return:($Extract(pName, 1, $Length(tPrefix)) = tPrefix) 1
	}
	Return 0
}

/// Adds the router to the TargetConfigNames of the service. Returns 1 when the service was modified.
ClassMethod AddTarget(pItem As Ens.Config.Item) As %Boolean [ Private ]
{
	For i = 1:1:pItem.Settings.Count() {
		Set tSetting = pItem.Settings.GetAt(i)
		Continue:((tSetting.Target '= "Host") || (tSetting.Name '= "TargetConfigNames"))
		Set tTargets = $ListFromString(tSetting.Value, ",")
		If $ListFind(tTargets, ..#ROUTER) Return 0
		Set tSetting.Value = tSetting.Value _ $Select(tSetting.Value = "": "", 1: ",") _ ..#ROUTER
		Return 1
	}
	// the service had no target setting: it then has only the router
	Set tSetting = ##class(Ens.Config.Setting).%New()
	Set tSetting.Target = "Host", tSetting.Name = "TargetConfigNames", tSetting.Value = ..#ROUTER
	Do pItem.Settings.Insert(tSetting)
	Return 1
}

}
