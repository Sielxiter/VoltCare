# VoltCare — Salesforce backend event behavior

This document is the implementation guide for Member 4. It explains what the Apex subscriber must do after the gateway publishes a `Borne_Telemetry__e` Platform Event.

## 1. Important idea

`Borne_Telemetry__e` is only a message. It is not a permanent record that users can view later.

The Apex trigger receives the message, reads `Event_Type__c`, finds the charging point with:

```apex
Borne__c.External_Id__c == event.Borne_Id__c
```

Then it creates or updates the permanent Salesforce records below.

## 2. Rules that apply to every event

Before processing an event, Apex must:

1. Find the `Borne__c` record using `Borne_Id__c` and `Borne__c.External_Id__c`.
2. Reject or log the event if no matching charging point exists.
3. Check `Processed_Event__c.Message_Id__c` first. If this message ID was already processed, do nothing. MQTT QoS 1 can deliver the same event more than once.
4. Only after the business changes succeed, create one `Processed_Event__c` record:
   - `Message_Id__c` = event `Message_Id__c`
   - `Borne__c` = matched charging point
   - `Event_Type__c` = event `Event_Type__c`
   - `Processed_At__c` = current Salesforce time
5. Do not let an older event overwrite a newer status. Compare `event.Timestamp__c` with `Borne__c.Last_Status_Timestamp__c` before changing the charging-point status.
6. Never use `0` as a replacement for a missing measurement. Leave an optional field empty if the event did not send it.

`Integration_Log__c` is optional during the first version, but is useful for recording sanitized errors. Never put OAuth secrets, access tokens, or customer-sensitive payloads in the log.

## 3. Event behavior

### `TELEMETRY`

This is a regular measurement sent by a charging point.

**Required event data:** `Temperature__c`, `Voltage__c`, `Current__c`. When the point is charging, it also needs `Session_Id__c` and `Energy__c`.

**Create one `Mesure_Borne__c` record**

| `Mesure_Borne__c` field | Value from event |
|---|---|
| `External_Id__c` | `Message_Id__c` |
| `Borne__c` | Matched `Borne__c.Id` |
| `Temperature__c` | `Temperature__c` |
| `Voltage__c` | `Voltage__c` |
| `Current__c` | `Current__c` |
| `Energy__c` | `Energy__c`, only if sent |
| `Error_Code__c` | `Error_Code__c`, only if sent |
| `Timestamp__c` | `Timestamp__c` |

**Update the matched `Borne__c` record**

| Field | New value |
|---|---|
| `Last_Communication__c` | Event `Timestamp__c`, if it is newer than the stored value |

Do **not** normally change `Borne__c.Status__c` from a `TELEMETRY` event. In particular, telemetry saying `Disponible` must not clear an existing `Hors service` fault.

If `Session_Id__c` is present, find the matching `Session_Recharge__c` by `External_Id__c`. Update only `Energy__c` with the event value when it is greater than the currently stored energy. Do not create a session from telemetry.

### `SESSION_STARTED`

This begins a charging session.

**Required event data:** `Session_Id__c`, `Client_Id__c`.

**Find records**

- Find `Borne__c` with `External_Id__c = Borne_Id__c`.
- Find `Contact` with `External_Id__c = Client_Id__c`.

If the Contact does not exist, do not invent a customer. Log the problem and leave the event unprocessed so the data problem can be corrected.

**Create one `Session_Recharge__c` record** (only if the same `External_Id__c` does not already exist)

| `Session_Recharge__c` field | Value |
|---|---|
| `External_Id__c` | Event `Session_Id__c` |
| `Borne__c` | Matched `Borne__c.Id` |
| `Client__c` | Matched `Contact.Id` |
| `Start_Time__c` | Event `Timestamp__c` |
| `Status__c` | `En cours` |

**Update the matched `Borne__c` record**

| Field | New value |
|---|---|
| `Status__c` | `En charge` |
| `Last_Status_Timestamp__c` | Event `Timestamp__c` |
| `Last_Communication__c` | Event `Timestamp__c` |

Only update the status if this event is newer than the stored status timestamp and the charging point is not already in an active `Hors service` fault.

### `SESSION_ENDED`

This ends a charging session normally.

**Required event data:** `Session_Id__c`, `Energy__c`.

**Update the existing `Session_Recharge__c` record** found with `External_Id__c = Session_Id__c`.

| `Session_Recharge__c` field | New value |
|---|---|
| `End_Time__c` | Event `Timestamp__c` |
| `Energy__c` | Event `Energy__c` |
| `Status__c` | `Terminée` |

`Duration__c` is a formula field. Salesforce calculates it from `Start_Time__c` and `End_Time__c`; Apex must not write to it.

**Update the matched `Borne__c` record**

| Field | New value |
|---|---|
| `Status__c` | `Disponible` normally |
| `Last_Status_Timestamp__c` | Event `Timestamp__c` |
| `Last_Communication__c` | Event `Timestamp__c` |

Do not set the charging point to `Disponible` if it is in an active fault. A `FAULT` event has priority over a normal session end.

### `FAULT`

This reports a fault from a charging point.

**Required event data:** `Error_Code__c`.

**Update the matched `Borne__c` record**

| Field | New value |
|---|---|
| `Status__c` | `Hors service` |
| `Last_Status_Timestamp__c` | Event `Timestamp__c` |
| `Last_Communication__c` | Event `Timestamp__c` |

If an open `Session_Recharge__c` exists for this charging point (`Status__c = En cours`), **update it**:

| `Session_Recharge__c` field | New value |
|---|---|
| `End_Time__c` | Event `Timestamp__c` |
| `Status__c` | `Interrompue` |

The error code is retained in the telemetry measurement created for the fault only if the event contains actual measurement values. Do not create fake values just to make a measurement record.

**Case handoff:** the project plan assigns maintenance Case creation and technician notification to Member 5. Member 4 should expose the fault state (`Borne__c.Status__c = Hors service`) and, if agreed with Member 5, publish a clean handoff such as a Flow-ready field or a dedicated event. Do not create Cases in both Apex and Flow, otherwise duplicate corrective tickets will be created.

### `STATUS_CHANGED`

This is a status-only update. It may report `Disponible`, `En charge`, or `Hors service`.

**Update the matched `Borne__c` record**

| Field | New value |
|---|---|
| `Status__c` | Event `Status__c` |
| `Last_Status_Timestamp__c` | Event `Timestamp__c` |
| `Last_Communication__c` | Event `Timestamp__c` |

Only accept the update when `Timestamp__c` is later than `Last_Status_Timestamp__c`.

For safety, an ordinary `STATUS_CHANGED` event to `Disponible` must not clear a known active fault. The repair/maintenance workflow must explicitly restore the charging point when the fault is resolved.

## 4. Quick decision table

| Event type | Create | Update |
|---|---|---|
| `TELEMETRY` | `Mesure_Borne__c`, `Processed_Event__c` | `Borne__c.Last_Communication__c`; optional open session energy |
| `SESSION_STARTED` | `Session_Recharge__c`, `Processed_Event__c` | `Borne__c` status, status timestamp, communication timestamp |
| `SESSION_ENDED` | `Processed_Event__c` | Existing `Session_Recharge__c`; `Borne__c` status and timestamps |
| `FAULT` | `Processed_Event__c` | `Borne__c` to `Hors service`; any open session to `Interrompue` |
| `STATUS_CHANGED` | `Processed_Event__c` | `Borne__c` status and timestamps |

## 5. Not part of this first Apex subscriber

- **AI prediction:** later Queueable Apex sends measurements to the AI service, then updates `Borne__c.Risk_Score__c` and `Risk_Score_Timestamp__c` only when the prediction is valid and not stale.
- **Preventive maintenance:** a risk score above 70 is handled by the maintenance workflow without closing existing Cases automatically.
- **Corrective Cases and Telegram:** Member 5 owns the Flow-based maintenance and notification workflow. Member 4 and Member 5 must agree on one handoff to prevent duplicate Cases.

## 6. Recommended processing order in Apex

```text
Receive Borne_Telemetry__e events in bulk
        ↓
Find all Borne__c records by External_Id__c
        ↓
Ignore duplicates using Processed_Event__c.Message_Id__c
        ↓
Apply the Event_Type__c rule above
        ↓
Insert/update Salesforce records in bulk
        ↓
Insert Processed_Event__c only for successfully processed events
```

All queries and DML must be bulkified: never run a SOQL query or an `insert`/`update` inside a loop over platform events.
