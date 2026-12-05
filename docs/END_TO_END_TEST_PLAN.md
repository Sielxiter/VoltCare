# VoltCare end-to-end test plan

Run these checks after deploying the metadata and running the seed script. Use only
synthetic demo data such as `C001` through `C012`.

## Preparation

1. Run `scripts/apex/seed-voltcare.apex`.
2. Set the simulator to `CHARGER_COUNT=1` and `FIXED_TEST_CLIENT=true` while
   checking the North technician flow.
3. Confirm `B001` belongs to a Station with `Routing Sector = North` and the Test Technician has
   `Department = North`.

## Event pipeline

| Scenario | Action | Expected result |
| --- | --- | --- |
| Telemetry | Let the simulator publish a `TELEMETRY` event. | A `Mesure_Borne__c` is created and `Last Communication` is updated. |
| Session start/end | Wait for `SESSION_STARTED`, then `SESSION_ENDED`. | One session is created for `C001`, its status becomes `Terminée`, and it contains energy/end time. |
| Fault | Wait for `FAULT` on `B001`. | `B001` becomes `Hors service`; any active session becomes `Interrompue`; one new Corrective Case is created. |
| Duplicate delivery | Publish the same message ID twice. | Only one measurement/session update is recorded. |
| Older status event | Send an event with a timestamp older than `Last Status Timestamp`. | Charging Point status does not move backwards. |

## Case assignment and repair

| Scenario | Action | Expected result |
| --- | --- | --- |
| Sector assignment | Trigger a fault on `B001`. | The Case owner is an active North-sector technician. |
| Close one Case | Close the only open Corrective Case for a Charging Point. | The Charging Point becomes `Disponible`. |
| Keep unresolved fault | Create two open Corrective Cases linked to the same Charging Point, then close one. | The Charging Point remains `Hors service`. |
| Non-corrective Case | Close a Preventive Case. | The Charging Point status is unchanged. |

## Full simulated demo

After creating active technicians for all sectors, set:

```env
CHARGER_COUNT=12
FIXED_TEST_CLIENT=false
CLIENT_COUNT=12
```

Restart the simulator and verify Cases, sessions, measurements, the report, and
the maintenance dashboard update with records for multiple Charging Points and
clients.
