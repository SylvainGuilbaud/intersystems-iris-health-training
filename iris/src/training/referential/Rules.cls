/// Routing rule of the "Patient Referential Router": the PID segment of every ADT message (training.referential.ADTToPatient) and of
/// every ORU message, lab results (training.referential.ORUToPatient), is transformed into the patient identity and sent to the
/// operation that stores it in the patient referential.
Class training.referential.Rules Extends Ens.Rule.Definition
{

Parameter RuleAssistClass = "EnsLib.HL7.MsgRouter.RuleAssist";

XData RuleDefinition [ XMLNamespace = "http://www.intersystems.com/rule" ]
{
<ruleDefinition alias="" context="EnsLib.HL7.MsgRouter.RoutingEngine" production="">
<ruleSet name="" effectiveBegin="" effectiveEnd="">
<rule name="ADT to patient referential">
<constraint name="source" value=""></constraint>
<constraint name="docCategory" value=""></constraint>
<constraint name="docName" value=""></constraint>
<when condition="HL7.{MSH:9.1}=&quot;ADT&quot;" comment="">
<send transform="training.referential.ADTToPatient" target="Patient Referential"></send>
<trace value="&quot;ADT identity stored in the patient referential&quot;"></trace>
</when>
</rule>
<rule name="ORU to patient referential">
<constraint name="source" value=""></constraint>
<constraint name="docCategory" value=""></constraint>
<constraint name="docName" value=""></constraint>
<when condition="HL7.{MSH:9.1}=&quot;ORU&quot;" comment="">
<send transform="training.referential.ORUToPatient" target="Patient Referential"></send>
<trace value="&quot;ORU identity stored in the patient referential&quot;"></trace>
</when>
</rule>
</ruleSet>
</ruleDefinition>
}

}
