/// Transformation of an HL7 ADT message (IHE PAM) into the patient identity to store in the patient referential.
/// The extraction rules are in training.referential.Util.
Class training.referential.ADTToPatient Extends Ens.DataTransformDTL [ DependsOn = (EnsLib.HL7.Message, training.referential.msg.PatientRequest, training.referential.Util) ]
{

Parameter IGNOREMISSINGSOURCE = 1;

Parameter REPORTERRORS = 1;

Parameter TREATEMPTYREPEATINGFIELDASNULL = 0;

XData DTL [ XMLNamespace = "http://www.intersystems.com/dtl" ]
{
<transform sourceClass='EnsLib.HL7.Message' targetClass='training.referential.msg.PatientRequest' sourceDocType='HL7v25IHE:ADT_AXX' create='new' language='objectscript' >
<annotation>Patient identity (PID) of an ADT message to the patient referential. IPP = PID-3 type INS-NIA if present, else type PI, INS = PID-3 type INS-NIR, legal name = PID-5 type L, birth name = PID-5 type D.</annotation>
<assign value='##class(training.referential.Util).IPP(source)' property='target.IPP' action='set' />
<assign value='##class(training.referential.Util).INS(source)' property='target.INS' action='set' />
<assign value='$Extract(##class(training.referential.Util).PidValue(source,"19"),1,20)' property='target.SSN' action='set' />
<assign value='##class(training.referential.Util).LastName(source)' property='target.lastName' action='set' />
<assign value='##class(training.referential.Util).BirthName(source)' property='target.birthName' action='set' />
<assign value='##class(training.referential.Util).FirstName(source)' property='target.firstName' action='set' />
<assign value='##class(training.referential.Util).Sex(source)' property='target.sex' action='set' >
<annotation>1 male, 2 female, 3 other/unknown, as in data.patient</annotation>
</assign>
<assign value='##class(training.referential.Util).Date(##class(training.referential.Util).PidValue(source,"7"))' property='target.DOB' action='set' />
<assign value='##class(training.referential.Util).Date(##class(training.referential.Util).PidValue(source,"29"))' property='target.DOD' action='set' />
<assign value='##class(training.referential.Util).Phone(source,"email")' property='target.email' action='set' />
<assign value='##class(training.referential.Util).Phone(source,"mobile")' property='target.mobilePhone' action='set' />
<assign value='##class(training.referential.Util).Phone(source,"phone")' property='target.phone' action='set' />
<assign value='##class(training.referential.Util).OtherPhone(source)' property='target.otherPhone' action='set' />
<assign value='##class(training.referential.Util).Address(source,"Street")' property='target.street' action='set' />
<assign value='##class(training.referential.Util).Address(source,"PostalCode")' property='target.postalCode' action='set' />
<assign value='##class(training.referential.Util).Address(source,"City")' property='target.city' action='set' />
<assign value='##class(training.referential.Util).Address(source,"Country")' property='target.country' action='set' />
<assign value='$Extract(##class(training.referential.Util).PidValue(source,"28.1"),1,50)' property='target.nationality' action='set' />
<assign value='##class(training.referential.Util).MaritalStatus(source)' property='target.maritalStatus' action='set' />
<assign value='##class(training.referential.Util).Status(source)' property='target.status' action='set' />
<assign value='##class(training.referential.Util).EventType(source)' property='target.eventType' action='set' />
<assign value='$Extract(source.{MSH:10},1,50)' property='target.messageControlId' action='set' />
</transform>
}

}
