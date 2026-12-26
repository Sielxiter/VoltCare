trigger BorneTelemetryTrigger on Borne_Telemetry__e (after insert) {
    BorneTelemetryHandler.handle(Trigger.New);
}
