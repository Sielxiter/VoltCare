# Salesforce Backend Files

- `BorneTelemetryTrigger.trigger`

  Listens when Salesforce receives `Borne_Telemetry__e` Platform Events and sends them to the handler.

- `BorneTelemetryHandler.cls`

  The main backend logic. It reads `Event_Type__c`, then creates measurements/sessions or updates charging-point status. It also prevents duplicate MQTT messages and ignores outdated status changes.

- `BorneTelemetryHandlerTest.cls`

  Automated tests for telemetry, session start/end, fault interruption, and duplicate prevention.

- `BorneTelemetryHandler.cls-meta.xml`

  Salesforce metadata that declares the handler as an active Apex class.

- `BorneTelemetryHandlerTest.cls-meta.xml`

  Metadata for the test class.

- `BorneTelemetryTrigger.trigger-meta.xml`

  Metadata that activates the trigger.

- `VoltCare_Backend_Access.permissionset-meta.xml`

  Gives the integration/backend user permission to read and update VoltCare’s custom objects and fields.

- `SALESFORCE_BACKEND_EVENT_BEHAVIOR.md`

  The simple functional specification: for every event type, it states which object and fields are created or updated.
