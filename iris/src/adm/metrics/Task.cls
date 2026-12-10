/// Scheduled task (every minute): recomputes the application metrics (<method>adm.metrics.Collector.Refresh</method>) that
/// <class>AdmSAM.Metrics</class> publishes. Created by <method>adm.metrics.Collector.Install</method>.
Class adm.metrics.Task Extends %SYS.Task.Definition
{

Parameter TaskName = "adm - application flow metrics (Prometheus)";

Method OnTask() As %Status
{
	Do ##class(adm.metrics.Collector).Refresh()
	Quit $$$OK
}

/// Creates (or replaces) the task: every pEveryMinutes minutes, as _SYSTEM, in the COMMON namespace.
ClassMethod Install(pEveryMinutes As %Integer = 1) As %Status
{
	New $NAMESPACE
	Set $NAMESPACE="%SYS"
	Set tName=..#TaskName
	Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT ID FROM %SYS.Task WHERE Name = ?",tName)
	While tRS.%Next() { Do ##class(%SYS.Task).%DeleteId(tRS.%Get("ID")) }
	Set tTask=##class(%SYS.Task).%New()
	Set tTask.Name=tName
	Set tTask.Description="Flow tracking measures (messages, queues, errors, HL7 types) for Prometheus"
	Set tTask.NameSpace="COMMON"
	Set tTask.TaskClass="adm.metrics.Task"
	Set tTask.TimePeriod=0
	Set tTask.TimePeriodEvery=1
	Set tTask.DailyFrequency=1
	Set tTask.DailyFrequencyTime=0
	Set tTask.DailyIncrement=pEveryMinutes
	Set tTask.DailyStartTime=0
	Set tTask.DailyEndTime=86399
	Set tTask.StartDate=+$HOROLOG
	Set tTask.RunAsUser="_SYSTEM"
	Quit tTask.%Save()
}

}
