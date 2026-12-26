# VoltCare — Salesforce Data Model

**Version:** 1.1 — aligned with MQTT, AI API and Telegram contracts.

**Status:** Proposed shared schema, pending team validation.

Salesforce is the central source of truth. Standard objects are reused; custom objects use `__c`, and the custom Platform Event uses `__e`. All persistent objects have a Salesforce-generated `Id`.

## 1. Station__c — Charging station

| API name | Type | Purpose |
|---|---|---|
| Name | Text | Station name |
| External_Id__c | Text, Unique, External ID | External station identifier |
| City__c | Text | City |
| Routing_Sector__c | Text | Technician-routing sector, matched with Contact.Sector__c. |
| Address__c | Text | Physical address |
| Location__c | Geolocation | Latitude and longitude |

## 2. Borne__c — Charging point

| API name | Type | Purpose |
|---|---|---|
| Name | Text | Charging point name |
| External_Id__c | Text, Unique, External ID | Simulator identifier |
| Station__c | Required Lookup (Station__c) | Parent station |
| Status__c | Picklist | Current status |
| Power__c | Number | Maximum power (kW) |
| Risk_Score__c | Number | AI risk score (0–100) |
| Last_Communication__c | Date/Time | Latest received event timestamp |
| Last_Status_Timestamp__c | Date/Time | Proposed timestamp of last accepted status change |
| Risk_Score_Timestamp__c | Date/Time | Measurement timestamp used for latest accepted AI prediction |

Status values: `Disponible`, `En charge`, `Hors service`.

## 3. Session_Recharge__c — Charging session

| API name | Type | Purpose |
|---|---|---|
| Name | Auto Number | Session reference |
| External_Id__c | Text, Unique, External ID | Simulator session identifier |
| Borne__c | Lookup (Borne__c) | Charging point |
| Client__c | Lookup (Contact) | Customer |
| Start_Time__c | Date/Time | Session start |
| End_Time__c | Date/Time | Session end |
| Energy__c | Number | Cumulative session energy (kWh) |
| Duration__c | Formula (Number) | Duration in minutes |
| Status__c | Picklist | Session status |

Status values: `En cours`, `Terminée`, `Interrompue`.

## 4. Mesure_Borne__c — IoT measurement

| API name | Type | Purpose |
|---|---|---|
| Name | Auto Number | Measurement reference |
| External_Id__c | Text, Unique, External ID | Message identifier |
| Borne__c | Lookup (Borne__c) | Charging point |
| Temperature__c | Number | Temperature (°C) |
| Voltage__c | Number | Voltage (V) |
| Current__c | Number | Current (A) |
| Energy__c | Number | Cumulative session energy (kWh); optional when idle |
| Error_Code__c | Text | Error code |
| Timestamp__c | Date/Time | Measurement time |

Control measurement frequency and retention to respect Developer Edition limits.

## 5. Case — Maintenance ticket (standard)

| API name | Type | Kind |
|---|---|---|
| CaseNumber | Auto Number | Standard |
| Subject | Text | Standard |
| Description | Long Text | Standard |
| Status | Picklist | Standard |
| Priority | Picklist | Standard |
| Origin | Picklist | Standard |
| OwnerId | User / Queue | Standard; Maintenance Queue for fault Cases |
| ContactId | Lookup (Contact) | Standard |
| Assigned_Technician__c | Lookup (Contact) | Custom |
| CreatedDate | Date/Time | Standard |
| ClosedDate | Date/Time | Standard |
| Borne__c | Lookup (Borne__c) | Custom |
| Maintenance_Type__c | Picklist | Custom |
| Risk_Score__c | Number | Custom |

Maintenance types: `Preventive`, `Corrective`. `ContactId` identifies the customer and `Assigned_Technician__c` identifies the technician. `OwnerId` remains an internal user or queue. Create a ticket on failure or risk score greater than 70; prevent duplicate open tickets.

## 6. Contact — Customer or technician (standard)

| API name | Type |
|---|---|
| FirstName | Text |
| LastName | Text |
| Email | Email |
| Phone | Phone |
| AccountId | Lookup (Account) |
| External_Id__c | Text, Unique, External ID (custom) |
| Contact_Type__c | Picklist (Customer, Technician) (custom) |
| Sector__c | Picklist (North, South, East, West) (custom; technicians only) |

Every person is stored as a Contact. A Contact with `Contact_Type__c = Customer` is a customer; one with `Contact_Type__c = Technician` is a technician. A Contact does not log in by itself. In the later Experience Cloud phase, an external User login is linked to the Contact.

## 7. Account — Company or team grouping (standard)

| API name | Type |
|---|---|
| Name | Text |
| External_Id__c | Text, Unique, External ID (custom) |
| Type | Picklist |
| Phone | Phone |
| BillingCity | Text |
| BillingStreet | Text |

Accounts group Contacts. For example, a customer company owns customer Contacts, while `VoltCare Field Operations` or a contractor company owns technician Contacts. Experience Cloud external users require the linked Contact to belong to an Account.

## 8. User — Internal access (standard)

| API name | Type |
|---|---|
| FirstName | Text |
| LastName | Text |
| Email | Email |
| Username | Text |
| ProfileId | Reference |
| IsActive | Checkbox |
| Department | Text (standard; not used for portal technician routing) |
| Telegram_Chat_Id__c | Text (custom; restricted access) |

Use Profiles and Permission Sets for access. Admins and dispatchers are internal Users. After this migration is deployed, the fault Flow matches `Station__c.Routing_Sector__c` with `Contact.Sector__c`, assigns `Case.Assigned_Technician__c`, and makes the `Maintenance Queue` the Case owner. A future technician portal login is an external User linked to the Technician Contact. The `VoltCare Technician Portal Access` permission set grants Case read/edit and read-only Charging Point and Station access; it never grants View All or Modify All. A Sharing Set maps `User.Contact` to `Case.Assigned_Technician__c`, granting Read/Write access only to assigned Cases. Telegram recipients must start the bot and consent to notifications.

## 9. Integration_Log__c — Integration log

| API name | Type |
|---|---|
| Name | Auto Number |
| Source__c | Picklist |
| Status__c | Picklist |
| Message__c | Long Text Area |
| Payload__c | Long Text Area |
| Timestamp__c | Date/Time |
| Borne__c | Optional Lookup (Borne__c) |

Source values: `IoT Gateway`, `AI Service`, `Telegram`. Status values: `Success`, `Error`. Never log credentials or sensitive payloads.

## 10. Processed_Event__c — Durable event deduplication (proposed)

| API name | Type | Purpose |
|---|---|---|
| Name | Auto Number | Processing reference |
| Message_Id__c | Text, Unique, External ID | Original event UUID |
| Borne__c | Lookup (Borne__c) | Charging point |
| Event_Type__c | Text | Event type |
| Processed_At__c | Date/Time | Successful processing time |

Insert the unique marker and apply business changes atomically in the same transaction. Roll back the marker if processing fails. Preserve the UUID across retries. Retention must cover the agreed replay/retry window.

## 11. Notification_Log__c — Notification tracking (proposed)

| API name | Type | Purpose |
|---|---|---|
| Name | Auto Number | Notification reference |
| Dedup_Key__c | Text, Unique, External ID | Case ID + assignment identifier + notification type |
| Case__c | Lookup (Case) | Maintenance ticket |
| Technician__c | Lookup (User) | Assigned recipient |
| Status__c | Picklist | Pending, Sent, Failed |
| Attempt_Count__c | Number | Number of attempts |
| Last_Attempt__c | Date/Time | Last attempt time |
| Telegram_Message_Id__c | Text | Returned message identifier |

Use Integration_Log__c for sanitized errors. A Telegram timeout can still result in duplicate delivery; the unique key prevents duplicate jobs, not guaranteed exactly-once delivery. Reassignment policy and retry limits remain pending.

## 12. Entity relationship diagram

```mermaid
erDiagram
    Station__c ||--o{ Borne__c : contains
    Borne__c ||--o{ Session_Recharge__c : hosts
    Borne__c ||--o{ Mesure_Borne__c : generates
    Borne__c o|--o{ Case : concerns
    Borne__c o|--o{ Integration_Log__c : concerns
    Account o|--o{ Contact : groups
    Contact o|--o{ Session_Recharge__c : starts
    Contact o|--o{ Case : reports
    Contact o|--o{ Case : assigned-to
    User o|--o{ Case : owns
    Borne__c ||--o{ Processed_Event__c : processes
    Case ||--o{ Notification_Log__c : notifies
    User ||--o{ Notification_Log__c : receives
```

The diagram represents proposed business relationships. Case ownership may also be a Queue. Requiredness other than the Station lookup is subject to validation. Use Lookup relationships for independent record lifecycles.

## 13. Platform Event — Borne_Telemetry__e

This is an asynchronous message contract, not a persistent business table. The gateway publishes events through Salesforce REST API; an Apex subscriber processes them and updates records.

| API name | Type |
|---|---|
| Message_Id__c | Text |
| Borne_Id__c | Text |
| Session_Id__c | Text |
| Client_Id__c | Text |
| Event_Type__c | Text |
| Status__c | Text |
| Temperature__c | Number |
| Voltage__c | Number |
| Current__c | Number |
| Energy__c | Number |
| Error_Code__c | Text |
| Timestamp__c | Date/Time |

Example event:

```json
{
  "Message_Id__c": "550e8400-e29b-41d4-a716-446655440000",
  "Borne_Id__c": "B001",
  "Event_Type__c": "TELEMETRY",
  "Status__c": "En charge",
  "Session_Id__c": "S001",
  "Temperature__c": 45,
  "Voltage__c": 230,
  "Current__c": 16,
  "Energy__c": 12.5,
  "Timestamp__c": "2026-11-28T10:30:00Z"
}
```

Example endpoint: `POST /services/data/v66.0/sobjects/Borne_Telemetry__e/` (use an API version supported by the org and OAuth authentication).

```mermaid
flowchart TD
    A[Python simulator] --> B[MQTT broker]
    B --> C[Gateway]
    C -->|REST API| D[Borne_Telemetry__e]
    D --> E[Apex subscriber]
    E --> F[Borne__c]
    E --> G[Mesure_Borne__c]
    E --> H[Session_Recharge__c]
    E --> I[Case]
    E --> J[Processed_Event__c]
```

## 14. Event processing rules

| Event type | Additional required fields (besides message ID, borne ID, event type, status, timestamp) | Action |
|---|---|---|
| TELEMETRY | Temperature, voltage, current; session ID and energy if charging | Store measurement and update communication time |
| SESSION_STARTED | Session ID, client ID | Create session and mark En charge |
| SESSION_ENDED | Session ID, energy | Close session and store total energy; normally Disponible |
| FAULT | Error code | Mark Hors service, create corrective Case, interrupt active session if applicable |
| STATUS_CHANGED | None | Update status subject to maintenance rules |

Client_Id__c refers to Contact.External_Id__c. Omit nonapplicable optional fields. Timestamps use UTC ISO 8601. Do not substitute zero for missing measurements. Do not clear active faults merely because telemetry reports Disponible.

AI: accept only valid, non-stale predictions (0–100); create preventive Case for risk > 70 if no relevant open Case exists. A lower score does not automatically close a Case.

Telegram: notify after assignment to an eligible technician; queue ownership alone is insufficient. Keep the Case if notification fails. Never store bot tokens in records or source code.

## 15. Decisions before implementation

- Validate exact API names, field lengths, numeric precision, required fields and defaults.
- Approve event types, session/customer identification, energy semantics and timestamps defined in mqtt-contract.md.
- Approve the proposed technical objects, atomic deduplication, out-of-order handling, retry behavior and storage retention.
- Confirm AI model features, prediction frequency, hosting and authentication.
- Verify secure Telegram token injection, notification reassignment policy and recipient onboarding.
- Approve sector values, technician selection and fallback rules.
- Agree on test records, permissions and metadata deployment workflow.

## References

- Cahier des charges PFS — VoltCare, sections 4–6.
- explained.md, project components and technologies.
- mqtt-contract.md — MQTT and Platform Event conventions.
- ai-api-contract.md — AI request/response and risk handling.
- telegram-notification-contract.md — technician notifications.
- Detailed fields and relationships are proposed design choices, not all explicitly required by the specifications.
