/// Installs the patient analytics in the TRAINING namespace: compiles the cube, builds it (for the patients already in data.patient),
/// loads the pivots and the dashboard (folder "Patients") and enables the analytics on the web application of the namespace.
/// After that, every patient saved is in the cube in real time (triggers of data.patient). Idempotent.
/// <example>
/// do ##class(training.analytics.Setup).Install()
/// </example>
Class training.analytics.Setup Extends %RegisteredObject
{

Parameter NAMESPACE = "TRAINING";

/// Folder of the pivots and dashboards (XML in DeepSee export format), relative to the source root
Parameter DASHBOARDS = "/code/training/analytics/dashboards";

ClassMethod Install(pDashboards As %String = {..#DASHBOARDS}) As %Status
{
	If $Namespace '= ..#NAMESPACE Quit $$$ERROR($$$GeneralError, "The patient analytics are installed in the namespace " _ ..#NAMESPACE _ " only (current: " _ $Namespace _ ")")
	Set tSC = $System.OBJ.Compile("training.analytics.*", "ck")
	Quit:$$$ISERR(tSC) tSC
	Set tSC = ##class(%DeepSee.Utils).%BuildCube("PatientReferentiel", 0, 0)
	Quit:$$$ISERR(tSC) tSC
	Write "cube PatientReferentiel: ", ##class(%DeepSee.Utils).%GetCubeFactClass("PatientReferentiel"), " built", !
	Do ..BackfillEvents()
	Set tSC = ##class(%DeepSee.Utils).%BuildCube("PatientActivite", 0, 0)
	Quit:$$$ISERR(tSC) tSC
	If ##class(%File).DirectoryExists(pDashboards) {
		Set tSC = $System.OBJ.ImportDir(pDashboards, "*.xml", "ck")
		Quit:$$$ISERR(tSC) tSC
	}
	Do ..EnableWebApplications()
	Quit $$$OK
}

/// The journal of the activity is filled from the patients already there (creation, then update when the dates differ), only when it is empty
ClassMethod BackfillEvents()
{
	Set tRS = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM training_analytics.Event")
	Do tRS.%Next()
	Quit:(tRS.%GetData(1) > 0)
	Set ^||training.analytics.Suspend = 1
	Set tRS = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, IPP, createdAt, updatedAt FROM data.patient")
	While tRS.%Next() {
		Set tE = ##class(training.analytics.Event).%New()
		Set tE.patient = tRS.%Get("ID"), tE.IPP = tRS.%Get("IPP"), tE.type = "Création", tE.at = tRS.%Get("createdAt")
		Do tE.%Save()
		If (tRS.%Get("updatedAt") '= "") && (tRS.%Get("updatedAt") ]] tRS.%Get("createdAt")) {
			Set tE = ##class(training.analytics.Event).%New()
			Set tE.patient = tRS.%Get("ID"), tE.IPP = tRS.%Get("IPP"), tE.type = "Mise à jour", tE.at = tRS.%Get("updatedAt")
			Do tE.%Save()
		}
	}
	Kill ^||training.analytics.Suspend
}

/// Enables the analytics (DeepSeeEnabled) on the default web application of the namespace (/csp/training, as in iris.script)
ClassMethod EnableWebApplications() [ Private ]
{
	New $Namespace
	Zn "%SYS"
	Set tApp = "/csp/" _ $ZCONVERT(..#NAMESPACE, "L")
	Quit:'##class(Security.Applications).Exists(tApp)
	Set tProps("DeepSeeEnabled") = 1
	Do ##class(Security.Applications).Modify(tApp, .tProps)
}

}
