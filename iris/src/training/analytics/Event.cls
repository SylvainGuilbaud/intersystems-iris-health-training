/// Journal of the changes of the patient referential: one row per creation, update or deletion of a <class>data.patient</class>
/// (written by <class>training.analytics.CubeSync</class>, from the triggers of data.patient). Source of the cube PatientActivite, which
/// gives the activity per day with several series on one axis (the dimensions of PatientReferentiel, created / updated, cannot be aligned).
Class training.analytics.Event Extends %Persistent
{

/// Id of the data.patient
Property patient As %String(MAXLEN = 20);

Property IPP As %String(MAXLEN = 20);

Property type As %String(VALUELIST = ",Création,Mise à jour,Suppression");

Property at As %TimeStamp [ InitialExpression = {$ZDateTime($Horolog, 3)} ];

Index AtIdx On at;

/// Real-time update of the cube PatientActivite
Trigger CubeInsert [ Event = INSERT, Foreach = row/object, Time = AFTER ]
{
	Do ##class(training.analytics.CubeSync).ProcessEvent({ID})
}

Storage Default
{
<Data name="EventDefaultData">
<Value name="1">
<Value>%%CLASSNAME</Value>
</Value>
<Value name="2">
<Value>patient</Value>
</Value>
<Value name="3">
<Value>IPP</Value>
</Value>
<Value name="4">
<Value>type</Value>
</Value>
<Value name="5">
<Value>at</Value>
</Value>
</Data>
<DataLocation>^training.analytics.EventD</DataLocation>
<DefaultData>EventDefaultData</DefaultData>
<IdLocation>^training.analytics.EventD</IdLocation>
<IndexLocation>^training.analytics.EventI</IndexLocation>
<StreamLocation>^training.analytics.EventS</StreamLocation>
<Type>%Storage.Persistent</Type>
}

}
