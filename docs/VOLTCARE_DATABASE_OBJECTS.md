# VoltCare Database Objects

## Custom VoltCare objects

| Object | What it stores |
|---|---|
| `Station__c` — Stations | Charging-station location and details |
| `Borne__c` — Charging Points | Each physical charging point: `B001`, status, station, power, risk score |
| `Mesure_Borne__c` — Charging Point Measurements | Permanent temperature, voltage, current, energy measurements |
| `Session_Recharge__c` — Charging Sessions | A customer’s charging session: start/end time, energy, status |
| `Processed_Event__c` | Processed event IDs, to prevent duplicate MQTT messages |
| `Integration_Log__c` | Safe integration success/error logs |
| `Notification_Log__c` | Telegram notification tracking later |

## Standard Salesforce objects reused by VoltCare

| Object | Use |
|---|---|
| `Contact` | Customers |
| `Account` | Customer companies/accounts |
| `Case` | Maintenance tickets |
| `User` | Internal team members/technicians |

## Platform Event

```text
Borne_Telemetry__e
```

This is **not** a database object. It is a temporary Platform Event message received from the gateway. The Apex backend converts it into records in the permanent database objects above.

## App navigation

The important objects shown in the Voltcare app navigation are:

- Stations
- Charging Points
- Charging Sessions
- Charging Point Measurements
