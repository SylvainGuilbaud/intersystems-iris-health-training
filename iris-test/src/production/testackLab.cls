/// LAB simulator for the production.testack production: always replies
/// MSA|AR with MSH-9 = ACK^A28^ACK (standard HL7 v2.5 form, MSH-9.3 = ACK).
Class production.testackLab Extends EnsLib.HL7.Service.TCPService
{

Method constructReply(pOriginalDoc As EnsLib.EDI.Document, pReplyCode As %String, ByRef pSC As %Status, pEarlyAck As %Integer) As EnsLib.EDI.Document
{
	Set tControlId = pOriginalDoc.GetValueAt("MSH:10")
	Set tRaw = "MSH|^~\&|LAB|SIM|IRIS|GAM|"_$ZDATETIME($H,8,1)_"||ACK^A28^ACK|"_tControlId_"|P|2.5"_$C(13)_"MSA|AR|"_tControlId_"|Rejection"
	Set tReply = ##class(EnsLib.HL7.Message).ImportFromString(tRaw,.pSC)
	Quit tReply
}

}
