/// Extraction of the patient identity from an HL7 v2.5 ADT message (IHE PAM / French extension), used by
/// training.referential.ADTToPatient. Every method returns "" when the data is absent or invalid, so a poor message
/// never fails the transformation (the operation decides what is mandatory: only the IPP).
Class training.referential.Util Extends %RegisteredObject
{

/// OID of the INS-NIR assigning authority (PID-3.4.2)
Parameter INSOID = "1.2.250.1.213.1.4.8";

/// The PID segment of the message wherever it is: at the top level in an ADT, nested in groups in an ORU (PIDgrpgrp(1).PIDgrp.PID),
/// where the path "PID:n" does not reach it. An empty segment (all fields empty) when there is none.
ClassMethod Pid(pMsg As EnsLib.HL7.Message) As EnsLib.HL7.Segment
{
	For i = 1:1:pMsg.SegCount {
		Set tSeg = pMsg.GetSegmentAt(i)
		Return:$IsObject(tSeg)&&(tSeg.Name = "PID") tSeg
	}
	Return ##class(EnsLib.HL7.Segment).%New()
}

/// Value of a field of the PID segment, pPath relative to the segment (e.g. "7", "28.1")
ClassMethod PidValue(pMsg As EnsLib.HL7.Message, pPath As %String) As %String
{
	Return ..Pid(pMsg).GetValueAt(pPath)
}

/// OID of the INS-NIA assigning authority (PID-3.4.2): provisional national identifier, used as the IPP when the message carries one
Parameter NIAOID = "1.2.250.1.213.1.4.9";

/// Index of the PID-3 repetition holding the identifier pType ("INS": the INS-NIR; "IPP": the INS-NIA when there is one, else the PI
/// identifier, else the first one that is not an INS-NIR / INS-NIA); 0 if none
ClassMethod FindIdentifier(pMsg As EnsLib.HL7.Message, pType As %String) As %Integer
{
	Set tCount = +..Pid(pMsg).GetValueAt("3(*)")
	// the INS-NIA (type INS-NIA or OID of the NIA) takes precedence over the local PI identifier: it is the IPP of the referential
	If pType = "IPP" {
		For i = 1:1:tCount {
			Return:(..IsNiaRepetition(pMsg, i) && (..Pid(pMsg).GetValueAt("3(" _ i _ ").1") '= "")) i
		}
	}
	// 1st pass: the identifier typed as requested; 2nd pass (IPP only): the first one that is not an INS-NIR
	For i = 1:1:tCount {
		Set tIsIns = ..IsInsRepetition(pMsg, i)
		If pType = "INS" {
			Return:(tIsIns) i
		} ElseIf (..Pid(pMsg).GetValueAt("3(" _ i _ ").5") = "PI") && (..Pid(pMsg).GetValueAt("3(" _ i _ ").1") '= "") {
			Return i
		}
	}
	If pType = "IPP" {
		For i = 1:1:tCount {
			Return:(('..IsInsRepetition(pMsg, i)) && ('..IsNiaRepetition(pMsg, i)) && (..Pid(pMsg).GetValueAt("3(" _ i _ ").1") '= "")) i
		}
	}
	Return 0
}

ClassMethod IsNiaRepetition(pMsg As EnsLib.HL7.Message, i As %Integer) As %Boolean [ Private ]
{
	Return (..Pid(pMsg).GetValueAt("3(" _ i _ ").5") = "INS-NIA") || (..Pid(pMsg).GetValueAt("3(" _ i _ ").4.2") = ..#NIAOID)
}

ClassMethod IsInsRepetition(pMsg As EnsLib.HL7.Message, i As %Integer) As %Boolean [ Private ]
{
	Return (..Pid(pMsg).GetValueAt("3(" _ i _ ").5") = "INS-NIR") || (..Pid(pMsg).GetValueAt("3(" _ i _ ").4.2") = ..#INSOID)
}

/// IPP: the PID-3 identifier of type INS-NIA if present, else of type PI
ClassMethod IPP(pMsg As EnsLib.HL7.Message) As %String
{
	Set i = ..FindIdentifier(pMsg, "IPP")
	Return $Select(i: $Extract(..Pid(pMsg).GetValueAt("3(" _ i _ ").1"), 1, 20), 1: "")
}

/// INS-NIR: the PID-3 identifier of type INS-NIR
ClassMethod INS(pMsg As EnsLib.HL7.Message) As %String
{
	Set i = ..FindIdentifier(pMsg, "INS")
	Return $Select(i: $Extract(..Pid(pMsg).GetValueAt("3(" _ i _ ").1"), 1, 50), 1: "")
}

/// Index of the PID-5 repetition with the name type pType (L legal, D birth); 0 if none
ClassMethod FindName(pMsg As EnsLib.HL7.Message, pType As %String) As %Integer
{
	Set tCount = +..Pid(pMsg).GetValueAt("5(*)")
	For i = 1:1:tCount {
		Return:(..Pid(pMsg).GetValueAt("5(" _ i _ ").7") = pType) i
	}
	Return 0
}

/// Used family name: the legal name (type L), else the first name that is not a birth name
ClassMethod LastName(pMsg As EnsLib.HL7.Message) As %String
{
	Set i = ..UsedName(pMsg)
	Return $Select(i: $Extract(..Pid(pMsg).GetValueAt("5(" _ i _ ").1"), 1, 250), 1: "")
}

ClassMethod FirstName(pMsg As EnsLib.HL7.Message) As %String
{
	Set i = ..UsedName(pMsg)
	Return $Select(i: $Extract(..Pid(pMsg).GetValueAt("5(" _ i _ ").2"), 1, 250), 1: "")
}

ClassMethod BirthName(pMsg As EnsLib.HL7.Message) As %String
{
	Set i = ..FindName(pMsg, "D")
	Return $Select(i: $Extract(..Pid(pMsg).GetValueAt("5(" _ i _ ").1"), 1, 250), 1: "")
}

ClassMethod UsedName(pMsg As EnsLib.HL7.Message) As %Integer [ Private ]
{
	Set i = ..FindName(pMsg, "L")
	Quit:i i
	Set tCount = +..Pid(pMsg).GetValueAt("5(*)")
	For i = 1:1:tCount {
		Return:(..Pid(pMsg).GetValueAt("5(" _ i _ ").7") '= "D") i
	}
	Return 0
}

/// PID-8 to the data.patient code: 1 male, 2 female, 3 any other value (O, U, A, N), "" if empty
ClassMethod Sex(pMsg As EnsLib.HL7.Message) As %String
{
	Set tSex = $ZConvert(..Pid(pMsg).GetValueAt("8"), "U")
	Return $Case(tSex, "": "", "M": 1, "F": 2, : 3)
}

/// HL7 timestamp (YYYYMMDD[HHMM...]) to a $Horolog date, "" when it is not a valid date
ClassMethod Date(pTimestamp As %String) As %String
{
	Set tDate = $Extract(pTimestamp, 1, 8)
	Return:(tDate '? 8N) ""
	Return $ZDateH(tDate, 8, , , , , , , "")
}

/// Index of the PID-11 repetition: the home address (type H), else the first one
ClassMethod AddressIndex(pMsg As EnsLib.HL7.Message) As %Integer [ Private ]
{
	Set tCount = +..Pid(pMsg).GetValueAt("11(*)")
	Return:'tCount 0
	For i = 1:1:tCount {
		Return:(..Pid(pMsg).GetValueAt("11(" _ i _ ").7") = "H") i
	}
	Return 1
}

/// Address component: Street, PostalCode, City or Country. The postal code must be 5 digits (data.address), else it is ignored.
ClassMethod Address(pMsg As EnsLib.HL7.Message, pPart As %String) As %String
{
	Set i = ..AddressIndex(pMsg)
	Return:'i ""
	Set tValue = $Case(pPart,
		"Street": $Extract(..Pid(pMsg).GetValueAt("11(" _ i _ ").1"), 1, 38),
		"City": $Extract(..Pid(pMsg).GetValueAt("11(" _ i _ ").3"), 1, 32),
		"PostalCode": ..Pid(pMsg).GetValueAt("11(" _ i _ ").5"),
		"Country": $Extract(..Pid(pMsg).GetValueAt("11(" _ i _ ").6"), 1, 38),
		: "")
	Return:(pPart = "PostalCode") $Select((tValue ? 5N): tValue, 1: "")
	Return tValue
}

/// Telephone number of the PID-13 repetitions. pKind: "mobile" (equipment type CP), "email" (Internet or e-mail field) or "phone"
/// (the others).
ClassMethod Phone(pMsg As EnsLib.HL7.Message, pKind As %String) As %String
{
	Set tCount = +..Pid(pMsg).GetValueAt("13(*)")
	For i = 1:1:tCount {
		Set tEquipment = ..Pid(pMsg).GetValueAt("13(" _ i _ ").3")
		Set tEmail = ..Pid(pMsg).GetValueAt("13(" _ i _ ").4")
		Set tNumber = $Select(..Pid(pMsg).GetValueAt("13(" _ i _ ").1") '= "": ..Pid(pMsg).GetValueAt("13(" _ i _ ").1"), 1: ..Pid(pMsg).GetValueAt("13(" _ i _ ").12"))
		Set tKind = $Select((tEquipment = "Internet") || (tEmail '= ""): "email", tEquipment = "CP": "mobile", 1: "phone")
		Continue:(tKind '= pKind)
		Return:(pKind = "email") $Extract(tEmail, 1, 250)
		Return:(tNumber '= "") $Extract(tNumber, 1, 20)
	}
	Return ""
}

/// Business phone number (PID-14)
ClassMethod OtherPhone(pMsg As EnsLib.HL7.Message) As %String
{
	Set tNumber = $Select(..Pid(pMsg).GetValueAt("14(1).1") '= "": ..Pid(pMsg).GetValueAt("14(1).1"), 1: ..Pid(pMsg).GetValueAt("14(1).12"))
	Return $Extract(tNumber, 1, 20)
}

/// Marital status PID-16 (HL7 table 0002): W (widowed) is V in data.patient; a value unknown to data.patient is ignored
ClassMethod MaritalStatus(pMsg As EnsLib.HL7.Message) As %String
{
	Set tValue = $ZConvert(..Pid(pMsg).GetValueAt("16.1"), "U")
	Set:(tValue = "W") tValue = "V"
	Return $Select(tValue = "": "", "C,P,D,V,U,A,M,S" [ tValue: tValue, 1: "")
}

/// Status of the identity: deleted by A23; else PID-32 (VALI = qualified, any other value = unqualified); "" if the message does not tell
ClassMethod Status(pMsg As EnsLib.HL7.Message) As %String
{
	Return:(..EventType(pMsg) = "A23") "deleted"
	Set tReliability = ..Pid(pMsg).GetValueAt("32")
	Return $Case(tReliability, "": "", "VALI": "qualified", : "unqualified")
}

/// Trigger event: MSH-9.2, else EVN-1
ClassMethod EventType(pMsg As EnsLib.HL7.Message) As %String
{
	Set tEvent = pMsg.GetValueAt("MSH:9.2")
	Return $Select(tEvent '= "": tEvent, 1: pMsg.GetValueAt("EVN:1"))
}

}
