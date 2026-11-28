# VoltCare — MQTT and Platform Event Contract v1

Status: proposed, pending team approval.

## Transport
Simulator publishes to `voltcare/bornes/{borne_id}/events`; gateway subscribes to `voltcare/bornes/+/events`. UTF-8 JSON, MQTT QoS 1, retain=false. Gateway publishes to Salesforce `Borne_Telemetry__e` via authenticated REST API.

## Field dictionary

| MQTT field | Salesforce field | Type / rule |
|---|---|---|
| message_id | Message_Id__c | String, unique UUID per logical event |
| borne_id | Borne_Id__c | String, existing external ID; must match topic |
| event_type | Event_Type__c | String, enum below |
| status | Status__c | String: Disponible, En charge, Hors service |
| timestamp | Timestamp__c | UTC ISO 8601 datetime |
| session_id | Session_Id__c | String, unique session identifier |
| client_id | Client_Id__c | String, Contact external ID |
| temperature | Temperature__c | Number, Celsius |
| voltage | Voltage__c | Number, volts |
| current | Current__c | Number, amperes |
| energy | Energy__c | Nonnegative number, cumulative session kWh |
| error_code | Error_Code__c | String, fault identifier |

First five fields required for all events. Omit nonapplicable optional fields. Reject invalid types, missing required fields and unknown event types. Do not substitute zero for missing measurements.

## Event-specific required fields

| Event | Additional required fields | Processing |
|---|---|---|
| TELEMETRY | temperature, voltage, current; session_id and energy if charging | Store measurement, update communication time |
| SESSION_STARTED | session_id, client_id | Create session, mark En charge |
| SESSION_ENDED | session_id, energy | Close session, store total energy; normally Disponible |
| FAULT | error_code | Mark Hors service, create corrective Case; interrupt active session if applicable |
| STATUS_CHANGED | none | Update status subject to maintenance rules |

## Example
```json
{
  "message_id": "550e8400-e29b-41d4-a716-446655440000",
  "borne_id": "B001",
  "event_type": "TELEMETRY",
  "status": "En charge",
  "session_id": "S001",
  "temperature": 45,
  "voltage": 230,
  "current": 16,
  "energy": 12.5,
  "timestamp": "2026-11-28T10:30:00Z"
}
```

## Reliability
- QoS 1 can deliver duplicates. Preserve message_id across retries and deduplicate in Salesforce using durable processing records with a unique message ID.
- Retry transient REST failures with bounded backoff; log permanent failures without secrets. A successful publish does not guarantee subscriber processing.
- Prevent older events from overwriting newer status; handle session events by session ID. Do not clear an active fault merely because telemetry reports Disponible.
- Configure telemetry frequency and batching to fit Developer Edition limits.

## Pending decisions
Add Client_Id__c to the proposed Platform Event and a durable unique message ID mechanism to the data model. Confirm fault/session transitions, field lengths, retention, retry limits and telemetry frequency with the team. AI and notification contracts are separate.
