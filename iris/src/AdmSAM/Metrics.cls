/// Prometheus metrics source (SAM) for the application flows of the instance: publishes, under the prefix "training_", the
/// measures computed by <class>adm.metrics.Collector</class> and stored in ^IRIS.Temp.AdmMetrics.
/// 
/// The metrics API (/api/monitor/metrics) runs without authentication and can only read what %SYS can read: this class therefore
/// runs no query, it only reads a temporary global (IRISTEMP: visible from every namespace, not journaled).
/// Cache layout: ^IRIS.Temp.AdmMetrics("m", name) = value, or ^IRIS.Temp.AdmMetrics("m", name, $LISTBUILD(label1, value1, label2, value2...)) = value.
///
/// This class is compiled in %SYS (<method>adm.metrics.Collector.Install</method>), in a package that is NOT mapped to COMMON_CODE: the
/// metrics API has no right on the COMMON databases, only on %SYS.
/// Generic on purpose: adding a measure only changes the collector, never this class.
Class AdmSAM.Metrics Extends %SYS.Monitor.SAM.Abstract
{

Parameter PRODUCT = "training";

Method GetSensors() As %Status
{
	Set tName=""
	For {
		Set tName=$ORDER(^IRIS.Temp.AdmMetrics("m",tName)) Quit:tName=""
		If $DATA(^IRIS.Temp.AdmMetrics("m",tName))#2 {
			Do ..SetSensor(tName,^IRIS.Temp.AdmMetrics("m",tName))
		}
		Set tKey=""
		For {
			Set tKey=$ORDER(^IRIS.Temp.AdmMetrics("m",tName,tKey),1,tValue) Quit:tKey=""
			Kill tLabels
			Set tPtr=0
			While $LISTNEXT(tKey,tPtr,tLabel) {
				If '$LISTNEXT(tKey,tPtr,tLabelValue) Quit
				Set tLabels(tLabel)=tLabelValue
			}
			Do ..SetSensorLabels(tName,tValue,.tLabels)
		}
	}
	Quit $$$OK
}

}
