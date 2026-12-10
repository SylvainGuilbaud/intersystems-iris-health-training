/// Transformation of an HL7 ORU message (lab results) into the patient identity to store in the patient referential.
/// Same mapping as training.referential.ADTToPatient, which it reuses: the PID segment of an ORU sits in nested groups
/// (PIDgrpgrp / PIDgrp), where the "PID:n" paths of training.referential.Util cannot reach it. The MSH and the PID segments are therefore copied
/// into a flat message first. A lab message is poorer than an ADT and the operation never erases a stored value with an empty one:
/// an unknown patient is created (unqualified), a known one is completed.
Class training.referential.ORUToPatient Extends Ens.DataTransform [ DependsOn = (EnsLib.HL7.Message, training.referential.ADTToPatient) ]
{

ClassMethod Transform(source As EnsLib.HL7.Message, ByRef target As training.referential.msg.PatientRequest, ByRef aux) As %Status
{
	Set tSC = $$$OK
	Try {
		// keep the MSH and the first PID of the message (segments are separated by a carriage return)
		Set tAll = source.OutputToString(, .tSC)
		Quit:$$$ISERR(tSC)
		Set (tMSH, tPID) = ""
		For i = 1:1:$Length(tAll, $Char(13)) {
			Set tLine = $Piece(tAll, $Char(13), i)
			Set:((tMSH = "") && ($Extract(tLine, 1, 3) = "MSH")) tMSH = tLine
			Set:((tPID = "") && ($Extract(tLine, 1, 3) = "PID")) tPID = tLine
		}
		// no PID: an empty identity, which the operation rejects with a clear message (no IPP)
		Set tFlat = ##class(EnsLib.HL7.Message).ImportFromString(tMSH _ $Char(13) _ $Select(tPID '= "": tPID _ $Char(13), 1: ""), .tSC)
		Quit:$$$ISERR(tSC)
		Set tFlat.DocType = "2.5:ADT_A01"
		Set tSC = ##class(training.referential.ADTToPatient).Transform(tFlat, .target, .aux)
	} Catch ex {
		Set tSC = ex.AsStatus()
	}
	Quit tSC
}

}
