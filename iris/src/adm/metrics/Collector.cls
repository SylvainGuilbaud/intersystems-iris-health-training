/// Application metrics for flow tracking, published to Prometheus by <class>AdmSAM.Metrics</class> on /api/monitor/metrics
/// (together with the system metrics and the native iris_interop_* ones, enabled by <method>Install</method>).
/// 
/// Every interoperability namespace of the instance is measured (namespaces are created on the fly in this project: the list
/// is read at each collection), the label "ns" tells them apart. Prometheus adds "instance" (iris-health-training-dev / -prod).
/// Metrics (prefix "training_"), all gauges:
/// <ul>
/// <li>production_state{ns,production}, production_running{ns,production}: 1 running, 2 stopped, 3 suspended, 4 troubled, 5 network stopped;</li>
/// <li>flow_messages_day{ns,source,target,status}, flow_messages_recent{ns,source,target}: requests (not responses) between two components;</li>
/// <li>flow_processing_seconds_avg / _max{ns,target}: time between creation and end of processing of the requests of the last 5 minutes;</li>
/// <li>flow_last_message_timestamp_seconds{ns,target}: last request (over 24 h);</li>
/// <li>flow_queue_depth{ns,queue}: messages waiting in the queue of each component;</li>
/// <li>flow_log_events_hour{ns,config,level}: errors, warnings and alerts of the Event Log over 1 h;</li>
/// <li>hl_messages_day{ns,source,type}: HL7 messages by structure (ADT_A01, ORU_R01...) over 24 h;</li>
/// <li>Names carry no digit: IRIS rewrites "5m" as "_5m" and "hl7" as "hl_7" in the published names;</li>
/// <li>metrics_collect_seconds, metrics_collect_timestamp_seconds, metrics_errors{ns,id}: health of the collection itself.</li>
/// </ul>
/// The collection runs in a scheduled task (<class>adm.metrics.Task</class>) because the metrics API is unauthenticated and sees
/// only %SYS: the results are copied to ^IRIS.Temp.AdmMetrics, which the SAM class reads.
Class adm.metrics.Collector Extends %RegisteredObject
{

/// Registers everything (idempotent): native interoperability metrics in each interop namespace, the scheduled task, a first
/// measure, and the SAM class (compiled in %SYS from pSamSource, then registered with the metrics API). Run it from any namespace.
ClassMethod Install(pSamSource As %String = "/code/AdmSAM/Metrics.cls") As %Status
{
	Set tSC=$$$OK
	Try {
		New $NAMESPACE
		Set tList=..Namespaces()
		Set tPtr=0
		While $LISTNEXT(tList,tPtr,tNS) {
			Try {
				Set $NAMESPACE=tNS
				Do ##class(Ens.Util.Statistics).EnableSAMForNamespace(.tPrev,1)
			} Catch ex { Write "  ",tNS,": ",ex.DisplayString(),! }
		}
		Set $NAMESPACE="%SYS"
		Set tSC=##class(adm.metrics.Task).Install() Quit:$$$ISERR(tSC)
		Do ##class(adm.metrics.Collector).Refresh()
		Set tSC=$SYSTEM.OBJ.Load(pSamSource,"ck") Quit:$$$ISERR(tSC)
		Set tSC=##class(SYS.Monitor.SAM.Config).AddApplicationClass("AdmSAM.Metrics","%SYS")
	} Catch ex { Set tSC=ex.AsStatus() }
	Quit tSC
}

/// Recomputes the measures and copies them in the cache read by <class>AdmSAM.Metrics</class>.
ClassMethod Refresh()
{
	Kill tM
	Set tStart=$ZHOROLOG
	Do ..Collect(.tM)
	Set tM("metrics_collect_seconds")=$ZHOROLOG-tStart
	Kill ^IRIS.Temp.AdmMetrics
	Merge ^IRIS.Temp.AdmMetrics("m")=tM
}

/// Interoperability namespaces to measure, as a $LIST (HealthShare system namespaces excluded).
ClassMethod Namespaces() As %List
{
	Set tList=""
	Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT Nsp FROM %SYS.Namespace_List() WHERE remote = 0 AND status = 1")
	While tRS.%Next() {
		Set tNS=tRS.%Get("Nsp")
		If $EXTRACT(tNS,1,2)="HS" Continue   // HealthShare system namespaces (HSLIB, HSSYS, HSCUSTOM...)
		If '##class(%EnsembleMgr).IsEnsembleNamespace(tNS) Continue
		Set tList=tList_$LISTBUILD(tNS)
	}
	Quit tList
}

/// Computes all the measures; every namespace and every block is isolated: a failure only raises metrics_errors.
ClassMethod Collect(Output pM)
{
	Set tList=..Namespaces()
	Set tPtr=0
	While $LISTNEXT(tList,tPtr,tNS) {
		Do ..CollectNamespace(tNS,.pM)
	}
	Set pM("metrics_collect_timestamp_seconds")=..Epoch($ZDATETIME($ZTIMESTAMP,3,1,0))
}

ClassMethod CollectNamespace(pNS As %String, ByRef pM)
{
	New $NAMESPACE
	Try { Set $NAMESPACE=pNS } Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","namespace"))=1 Quit }
	// ---- real case of the component names: Ens.MessageHeader and Ens_Util.Log return them upper-cased (SQLUPPER collation)
	Kill tCase
	Set tCase("ENS.SCHEDULESERVICE")="Ens.ScheduleService"
	Try {
		Set tRS=##class(%ResultSet).%New("Ens.Queue:Enumerate")
		Do tRS.Execute()
		While tRS.Next() { Set tCase($ZCONVERT(tRS.Get("Name"),"U"))=tRS.Get("Name") }
		Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT Name FROM Ens_Config.Item")
		While tRS.%Next() { Set tCase($ZCONVERT(tRS.Name,"U"))=tRS.Name }
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","names"))=1 }
	// ---- production state
	Try {
		Do ##class(Ens.Director).GetProductionStatus(.tProd,.tState)
		If tProd'="" {
			Set pM("production_state",..Key("ns",pNS,"production",tProd))=+tState
			Set pM("production_running",..Key("ns",pNS,"production",tProd))=(tState=1)
		}
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","production"))=1 }
	// ---- requests of the last 24 h, by source, target and status
	Try {
		Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT SourceConfigName src, TargetConfigName tgt, Status st, COUNT(*) n, MAX(TimeCreated) lastm FROM Ens.MessageHeader WHERE Type = 1 AND TimeCreated >= DATEADD(hh,-24,GETUTCDATE()) GROUP BY SourceConfigName, TargetConfigName, Status")
		While tRS.%Next() {
			Set tStatus=$ZCONVERT(##class(Ens.MessageHeader).StatusLogicalToDisplay(tRS.st),"L")
			Set pM("flow_messages_day",..Key("ns",pNS,"source",..Real(.tCase,tRS.src),"target",..Real(.tCase,tRS.tgt),"status",tStatus))=tRS.n
			Set tEpoch=..Epoch(tRS.lastm)
			Set tName=..Real(.tCase,tRS.tgt)
			If tEpoch>$GET(tLast(tName)) { Set tLast(tName)=tEpoch }
		}
		Set tTarget=""
		For { Set tTarget=$ORDER(tLast(tTarget),1,tEpoch) Quit:tTarget=""
			Set pM("flow_last_message_timestamp_seconds",..Key("ns",pNS,"target",tTarget))=tEpoch
		}
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","flow_messages_day"))=1 }
	// ---- requests of the last 5 minutes (throughput) and time to process them
	Try {
		Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT SourceConfigName src, TargetConfigName tgt, COUNT(*) n FROM Ens.MessageHeader WHERE Type = 1 AND TimeCreated >= DATEADD(mi,-5,GETUTCDATE()) GROUP BY SourceConfigName, TargetConfigName")
		While tRS.%Next() {
			Set pM("flow_messages_recent",..Key("ns",pNS,"source",..Real(.tCase,tRS.src),"target",..Real(.tCase,tRS.tgt)))=tRS.n
		}
		Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT TargetConfigName tgt, AVG(DATEDIFF('ms',TimeCreated,TimeProcessed)) av, MAX(DATEDIFF('ms',TimeCreated,TimeProcessed)) mx FROM Ens.MessageHeader WHERE Type = 1 AND TimeCreated >= DATEADD(mi,-5,GETUTCDATE()) AND TimeProcessed IS NOT NULL AND TimeProcessed >= TimeCreated GROUP BY TargetConfigName")
		While tRS.%Next() {
			Set pM("flow_processing_seconds_avg",..Key("ns",pNS,"target",..Real(.tCase,tRS.tgt)))=+tRS.av/1000
			Set pM("flow_processing_seconds_max",..Key("ns",pNS,"target",..Real(.tCase,tRS.tgt)))=+tRS.mx/1000
		}
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","flow_messages_recent"))=1 }
	// ---- queues
	Try {
		Set tRS=##class(%ResultSet).%New("Ens.Queue:Enumerate")
		Do tRS.Execute()
		While tRS.Next() {
			Set pM("flow_queue_depth",..Key("ns",pNS,"queue",tRS.Get("Name")))=+tRS.Get("Count")
		}
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","flow_queue_depth"))=1 }
	// ---- Event Log over 1 h: 2 error, 3 warning, 6 alert
	Try {
		Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT ConfigName cfg, Type t, COUNT(*) n FROM Ens_Util.Log WHERE Type IN (2,3,6) AND TimeLogged >= DATEADD(hh,-1,GETUTCDATE()) GROUP BY ConfigName, Type")
		While tRS.%Next() {
			Set pM("flow_log_events_hour",..Key("ns",pNS,"config",..Real(.tCase,tRS.cfg),"level",$CASE(tRS.t,2:"error",3:"warning",:"alert")))=tRS.n
		}
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","flow_log_events_hour"))=1 }
	// ---- HL7 messages by structure over 24 h
	Try {
		If ##class(%Dictionary.CompiledClass).%ExistsId("EnsLib.HL7.Message") {
			Set tRS=##class(%SQL.Statement).%ExecDirect(,"SELECT h.SourceConfigName src, m.Name nm, COUNT(*) n FROM Ens.MessageHeader h JOIN EnsLib_HL7.Message m ON h.MessageBodyId = m.%ID WHERE h.MessageBodyClassName = 'EnsLib.HL7.Message' AND h.Type = 1 AND h.TimeCreated >= DATEADD(hh,-24,GETUTCDATE()) GROUP BY h.SourceConfigName, m.Name")
			While tRS.%Next() {
				Set pM("hl_messages_day",..Key("ns",pNS,"source",..Real(.tCase,tRS.src),"type",tRS.nm))=tRS.n
			}
		}
	} Catch ex { Set pM("metrics_errors",..Key("ns",pNS,"id","hl_messages_day"))=1 }
}

/// Real case of a component name (see the map built in <method>CollectNamespace</method>); unknown names are kept as is.
ClassMethod Real(ByRef pCase, pName As %String) As %String
{
	If pName="" Quit ""
	Quit $GET(pCase($ZCONVERT(pName,"U")),pName)
}

/// Subscript of a labelled measure: $LISTBUILD(label1, value1, label2, value2...). Quotes and backslashes are neutralised
/// (they would break the Prometheus text format), an empty value becomes "-".
ClassMethod Key(pLabels...) As %List
{
	Set tList=""
	For i=1:1:pLabels {
		Set tValue=$TRANSLATE($GET(pLabels(i)),"""\"_$CHAR(10,13),"'/  ")
		Set tList=tList_$LISTBUILD($SELECT(tValue="":"-",1:tValue))
	}
	Quit tList
}

/// Seconds since 1970 of a UTC timestamp "YYYY-MM-DD HH:MM:SS[.fff]".
ClassMethod Epoch(pTS As %String) As %Integer
{
	If pTS="" Quit 0
	Set tStr=$PIECE(pTS,".")
	If $LENGTH(tStr," ")=1 { Set tStr=tStr_" 00:00:00" }
	Try { Set tH=$ZDATETIMEH(tStr,3) } Catch { Set tH="" }
	If tH="" Quit 0
	Quit ($PIECE(tH,",")-47117)*86400+$PIECE(tH,",",2)
}

}
