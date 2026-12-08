/// Minimal production reproducing the warning:
///   "... MSA code 'AR' matched ReplyCodeActions ... and Reply message type
///    ACK_A28_ACK does not match expected type ACK_A28, resulting in Action code CW"
/// even though ACK^A28^ACK is a valid MSH-9 in HL7 v2.5 (MSH-9.3 = ACK structure).
/// 
/// sender --MLLP:29102--> [testack service] -> [testack operation] --MLLP:6663--> [testack lab]
/// 
/// The trigger is the ":T?" entry of the operation's ReplyCodeActions.
/// Test: test/testack.sh
Class production.testack Extends Ens.Production
{

XData ProductionDefinition
{
<Production Name="production.testack" LogGeneralTraceEvents="false">
  <Description>Minimal reproduction: ACK^A28^ACK rejected by ReplyCodeActions :T?</Description>
  <ActorPoolSize>1</ActorPoolSize>
  <Item Name="testack service" Category="" ClassName="EnsLib.HL7.Service.TCPService" PoolSize="1" Enabled="true" Foreground="false" Comment="" LogTraceEvents="true" Schedule="">
    <Setting Target="Adapter" Name="Port">19100</Setting>
    <Setting Target="Adapter" Name="JobPerConnection">1</Setting>
    <Setting Target="Host" Name="MessageSchemaCategory">2.5</Setting>
    <Setting Target="Host" Name="TargetConfigNames">testack operation</Setting>
    <Setting Target="Host" Name="AckMode">App</Setting>
    <Setting Target="Host" Name="UseAckCommitCodes">0</Setting>
    <Setting Target="Host" Name="ArchiveIO">1</Setting>
  </Item>
  <Item Name="testack operation" Category="" ClassName="EnsLib.HL7.Operation.TCPOperation" PoolSize="1" Enabled="true" Foreground="false" Comment="" LogTraceEvents="true" Schedule="">
    <Setting Target="Adapter" Name="IPAddress">127.0.0.1</Setting>
    <Setting Target="Adapter" Name="Port">19099</Setting>
    <Setting Target="Adapter" Name="ResponseTimeout">15</Setting>
    <Setting Target="Host" Name="ReplyCodeActions">:?R=W,:?E=W,:~=F,:?A=C,:T?=C,:*=F</Setting>
    <Setting Target="Host" Name="ArchiveIO">1</Setting>
  </Item>
  <Item Name="testack lab" Category="" ClassName="production.testackLab" PoolSize="1" Enabled="true" Foreground="false" Comment="LAB simulator: replies AR as ACK^A28^ACK" LogTraceEvents="true" Schedule="">
    <Setting Target="Adapter" Name="Port">19099</Setting>
    <Setting Target="Adapter" Name="JobPerConnection">1</Setting>
    <Setting Target="Host" Name="MessageSchemaCategory">2.5</Setting>
    <Setting Target="Host" Name="ArchiveIO">1</Setting>
  </Item>
</Production>
}

}
