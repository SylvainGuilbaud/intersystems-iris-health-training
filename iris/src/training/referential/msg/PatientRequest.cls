/// Patient identity and demographics extracted from an HL7 ADT message by training.referential.ADTToPatient.
/// Carried to training.referential.PatientOperation, which stores it in the patient referential (table data.patient).
/// Every property is optional except IPP: an empty property never erases the value already stored in the referential.
Class training.referential.msg.PatientRequest Extends Ens.Request
{

/// Permanent patient identifier (PID-3, identifier type PI): the business key of the referential
Property IPP As %String(MAXLEN = 20);

/// National health identity, INS-NIR (PID-3, identifier type INS-NIR)
Property INS As %String(MAXLEN = 50);

/// Social security number (PID-19)
Property SSN As %String(MAXLEN = 20);

/// Used (legal) family name (PID-5, name type L)
Property lastName As %String(MAXLEN = 250);

/// Birth family name (PID-5, name type D)
Property birthName As %String(MAXLEN = 250);

Property firstName As %String(MAXLEN = 250);

/// As stored in data.patient: 1 = male, 2 = female, 3 = other/unknown (PID-8)
Property sex As %Integer;

/// Date of birth (PID-7)
Property DOB As %Date;

/// Date of death (PID-29)
Property DOD As %Date;

Property email As %String(MAXLEN = 250);

Property mobilePhone As %String(MAXLEN = 20);

Property phone As %String(MAXLEN = 20);

Property otherPhone As %String(MAXLEN = 20);

/// Home address (PID-11): it is stored only when both the postal code and the city are given
Property street As %String(MAXLEN = 38);

Property postalCode As %String(MAXLEN = 5);

Property city As %String(MAXLEN = 32);

Property country As %String(MAXLEN = 38);

Property nationality As %String(MAXLEN = 50);

/// C,P,D,V,U,A,M,S as in data.patient (PID-16)
Property maritalStatus As %String(MAXLEN = 1);

/// qualified, unqualified or deleted (PID-32 and the event type)
Property status As %String(MAXLEN = 20);

/// HL7 trigger event (A01, A08, A23...), for the traceability only
Property eventType As %String(MAXLEN = 10);

/// MSH-10 of the source message, for the traceability only
Property messageControlId As %String(MAXLEN = 50);

Storage Default
{
<Data name="PatientRequestDefaultData">
<Subscript>"PatientRequest"</Subscript>
<Value name="1">
<Value>IPP</Value>
</Value>
<Value name="2">
<Value>INS</Value>
</Value>
<Value name="3">
<Value>SSN</Value>
</Value>
<Value name="4">
<Value>lastName</Value>
</Value>
<Value name="5">
<Value>birthName</Value>
</Value>
<Value name="6">
<Value>firstName</Value>
</Value>
<Value name="7">
<Value>sex</Value>
</Value>
<Value name="8">
<Value>DOB</Value>
</Value>
<Value name="9">
<Value>DOD</Value>
</Value>
<Value name="10">
<Value>email</Value>
</Value>
<Value name="11">
<Value>mobilePhone</Value>
</Value>
<Value name="12">
<Value>phone</Value>
</Value>
<Value name="13">
<Value>otherPhone</Value>
</Value>
<Value name="14">
<Value>street</Value>
</Value>
<Value name="15">
<Value>postalCode</Value>
</Value>
<Value name="16">
<Value>city</Value>
</Value>
<Value name="17">
<Value>country</Value>
</Value>
<Value name="18">
<Value>nationality</Value>
</Value>
<Value name="19">
<Value>maritalStatus</Value>
</Value>
<Value name="20">
<Value>status</Value>
</Value>
<Value name="21">
<Value>eventType</Value>
</Value>
<Value name="22">
<Value>messageControlId</Value>
</Value>
</Data>
<DefaultData>PatientRequestDefaultData</DefaultData>
<Type>%Storage.Persistent</Type>
}

}
