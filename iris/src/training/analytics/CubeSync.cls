/// Real-time update of the cube <code>PatientReferentiel</code> (<class>training.analytics.PatientCube</class>): the triggers of
/// <class>data.patient</class> call these methods on every INSERT / UPDATE / DELETE, which processes (%ProcessFact) or deletes (%DeleteFact) the fact
/// of the patient. No DSTIME. An error of the cube never prevents the patient from being saved: it is logged in
/// ^training.analytics.CubeSyncError. Before the first build of the cube, nothing is done.
/// A bulk load can suspend it for the process (<code>Set ^||training.analytics.Suspend = 1</code>), then rebuild the cube.
/// For a bulk load, use <code>INSERT %NOCHECK %NOTRIGGER ...</code>, then rebuild the cube (training.analytics.Setup).
Class training.analytics.CubeSync
{

Parameter CUBE = "PatientReferentiel";

ClassMethod Process(pId As %String, pType As %String = "Mise à jour")
{
	Try {
		Quit:$Data(^||training.analytics.Suspend)||'##class(%DeepSee.Utils).%CubeExists(..#CUBE)
		Set tSC=##class(%DeepSee.Utils).%ProcessFact(..#CUBE,pId)
		// %ProcessFact updates the fact but not the queries already computed (cell cache and results cache): the pivots would keep
		// showing the old totals. The cache of the cube is cleared (tested: needed even for a simple count).
		If $$$ISOK(tSC) Set tSC=##class(%DeepSee.Query.Engine).%ClearCache($ZCONVERT(..#CUBE,"U"))
		If $$$ISERR(tSC) Do ..Log(pId,$SYSTEM.Status.GetErrorText(tSC))
		Do ..LogEvent(pId,pType)
	} Catch ex {
		Do ..Log(pId,ex.DisplayString())
	}
}

ClassMethod Delete(pId As %String)
{
	Try {
		Quit:$Data(^||training.analytics.Suspend)||'##class(%DeepSee.Utils).%CubeExists(..#CUBE)
		Set tSC=##class(%DeepSee.Utils).%DeleteFact(..#CUBE,pId)
		// the queries already computed would keep showing the deleted patient: the cache of the cube is cleared
		If $$$ISOK(tSC) Set tSC=##class(%DeepSee.Query.Engine).%ClearCache($ZCONVERT(..#CUBE,"U"))
		If $$$ISERR(tSC) Do ..Log(pId,$SYSTEM.Status.GetErrorText(tSC))
		Do ..LogEvent(pId,"Suppression")
	} Catch ex {
		Do ..Log(pId,ex.DisplayString())
	}
}

/// Writes the event in the journal (cube PatientActivite)
ClassMethod LogEvent(pId As %String, pType As %String)
{
	Set tEvent=##class(training.analytics.Event).%New()
	Set tEvent.patient=pId,tEvent.type=pType
	Set tEvent.IPP=$Select(pType="Suppression":"",1:##class(data.patient).IPPGetStored(pId))
	Set tSC=tEvent.%Save()
	If $$$ISERR(tSC) Do ..Log(pId,$SYSTEM.Status.GetErrorText(tSC))
}

/// Real-time update of the cube PatientActivite (trigger of PatientEvent)
ClassMethod ProcessEvent(pId As %String)
{
	Try {
		Quit:$Data(^||training.analytics.Suspend)||'##class(%DeepSee.Utils).%CubeExists("PatientActivite")
		Set tSC=##class(%DeepSee.Utils).%ProcessFact("PatientActivite",pId)
		If $$$ISOK(tSC) Set tSC=##class(%DeepSee.Query.Engine).%ClearCache("PATIENTACTIVITE")
		If $$$ISERR(tSC) Do ..Log(pId,$SYSTEM.Status.GetErrorText(tSC))
	} Catch ex {
		Do ..Log(pId,ex.DisplayString())
	}
}

ClassMethod Log(pId As %String, pText As %String) [ Private ]
{
	Set ^training.analytics.CubeSyncError($ZDATETIME($NOW(),3,1,3),pId)=pText
}

}
