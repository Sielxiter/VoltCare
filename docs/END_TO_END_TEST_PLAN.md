# VoltCare end-to-end test plan

Run these checks after deploying the metadata and running the seed script. Use only
synthetic demo data such as `C001` through `C012`.

## Preparation

1. Run `scripts/apex/seed-voltcare.apex`.
2. Set the simulator to `CHARGER_COUNT=1` and `FIXED_TEST_CLIENT=true` while
   checking the North technician flow.
3. Confirm `B001` belongs to a Station with `Routing Sector = North` and the Test Technician Contact has
   `Contact Type = Technician` and `Sector = North`.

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
| Sector assignment | Trigger a fault on `B001`. | The Case owner is the Maintenance Queue and Assigned Technician is the North-sector Test Technician Contact. |
| Close one Case | Close the only open Corrective Case for a Charging Point. | The Charging Point becomes `Disponible`. |
| Keep unresolved fault | Create two open Corrective Cases linked to the same Charging Point, then close one. | The Charging Point remains `Hors service`. |
| Non-corrective Case | Close a Preventive Case. | The Charging Point status is unchanged. |

## Technician portal access

Before this test, activate the Experience Cloud site and enable **Digital
Experiences → Settings → Allow using standard external profiles for
self-registration, user creation, and login**. The Account owner for the
technician Contact must also have a Salesforce role.

| Scenario | Action | Expected result |
| --- | --- | --- |
| Assigned Case visibility | Sign in as the external user linked to the Test Technician Contact. | The technician can see only Cases where `Assigned_Technician__c` is that Contact. |
| Case update | Change the Status of an assigned Case. | The update succeeds; the technician cannot change the owner or assigned technician. |
| Related infrastructure | Open an assigned Case. | Charging Point and Station details are read-only. |

The Experience Builder home page uses the **Technician Case Board** Lightning Web
Component. Its Apex controller gets the signed-in `User.ContactId` itself, then
queries only Cases matching that Contact. The browser never sends a technician
Contact Id, and the controller runs `with sharing`; the Sharing Set remains the
record-level access rule.
The Sharing Set is source-controlled at
`salesforce/force-app/main/default/sharingSets/Technician_Assigned_Case_Access.sharingSet-meta.xml`.
It maps `User.Contact` to `Case.Assigned_Technician__c` with Edit access for
the `Customer Community Login User` profile. Verify the setup with
`UserRecordAccess` for a test Case before assuming the Apex query is broken:
without this Sharing Set, the user has no Case record access and the board
correctly returns zero rows even when the lookup is populated.

The page definition is source-controlled at
`salesforce/force-app/main/default/digitalExperiences/site/VoltCare_Technician_Portal1/sfdc_cms__view/home/content.json`.
After a site publication email arrives, sign in through the portal URL and
confirm that the board shows the technician's assigned Cases and can save a
new Status. The technician workspace has three views: **Overview** (assigned,
open, high-priority, and closed counts plus recent open assignments), **My
cases** (search and status/priority filters with the existing status-update
action), and **Insights** (status and open-case priority breakdowns). These
counts and charts are calculated in the browser from only the Cases returned
to the signed-in technician; they are not organization-wide analytics.
The status-save controller updates a sparse Case containing only `Id` and
`Status`. Do not send the queried Case back to `Database.update(...,
AccessLevel.USER_MODE)`: the queried `IsClosed` field is read-only for the
technician and causes a fields-inaccessible error. Run
`sf apex run test --tests TechnicianCaseControllerIntegrationTest --target-org VoltCare`
to verify that the seeded `T001` portal user can close an assigned Case. The
test transaction rolls back the status change.
After deploying a change to the LWC, publish the Experience Cloud site again
with `sf community publish --name 'VoltCare Technician Portal' --target-org VoltCare`.
The deployment alone does not update the already-published site. Builder preview
as an internal administrator may show a missing-technician-Contact message;
validate the live page while signed in as the test technician.
The dashboard LWC spans the browser viewport rather than using the default
inset Experience Builder content width. The Home section has zero padding,
and the `scopedHeaderAndFooter` theme layout has no header content and hides
its empty footer. These settings remove the white strips above and below the
dashboard; the workspace has a `100dvh` minimum height. The site bundle's
root `.digitalExperience-meta.xml` descriptor is required to deploy those
layout settings. Check desktop and narrow screens after each publish for
horizontal overflow and unwanted page scrolling.

The test portal user is linked to the `T001` Technician Contact, uses the
`Customer Community Login User` profile, and has the
`VoltCare Technician Portal Access` permission set.

The customer station-explorer foundation is deployed in
`CustomerStationController` and the `customerStationExplorer` LWC. It reads
Stations and their Charging Points, shows availability (`Disponible`, `En
charge`, or `Hors service`), and deliberately leaves session start disabled
until the customer-sharing and transaction-safe session step is implemented.
The customer foundation permission set is
`VoltCare_Customer_Portal_Access`; assign it only to the customer external
profile after the customer Sharing Sets are deployed.
`Customer_Own_Case_Access` is now deployed for the `Customer Community Login
User` profile. It grants read access only when `Case.ContactId` matches the
logged-in external user's Contact.
The published site also contains a protected `/technicians/customer-stations`
route for this explorer; logged-out visitors are sent to the site login page
with that route preserved as the post-login destination.
Self-registration is public at `/technicians/SelfRegister` (Salesforce keeps
this fixed path for the standard self-registration route).
The site-level self-registration setting is enabled and new registrants use
the `Customer Community Login User` profile. Assign
`VoltCare_Customer_Portal_Access` to each newly created customer user before
testing station data access.

Test customer user created for this org: `client1.portal@voltcare-demo.example`
linked to Demo Client 1 (`client1@voltcare.demo`). Set its password through
the portal's **Forgot your password?** flow before logging in.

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
