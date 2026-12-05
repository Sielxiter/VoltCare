# VoltCare local data scripts

## `apex/seed-voltcare.apex`

Creates reusable demo data for the VoltCare application:

- 12 client Contacts (`C001` through `C012`)
- 4 Stations, one in each sector: North, South, East, and West
- 12 Charging Points (`B001` through `B012`)
- 12 completed charging sessions and measurements
- 3 open corrective maintenance Cases

It also assigns the existing active user with email `androabe8@gmail.com` to the
`North` sector, stored in the standard User **Department** field. Change
`technicianEmail` at the top of the script if necessary.

The script does not create Salesforce Users. Creating users needs a valid licence
and profile, so create the technicians manually in Setup, then set each user's
**Department** to their sector name. For sector routing, add at least one active technician for
every sector where you want automatic Case assignment.

Run it manually from the `salesforce` folder:

```bash
sf apex run --file scripts/apex/seed-voltcare.apex --target-org YOUR_ORG_ALIAS
```

The external-ID objects are upserted, so rerunning the script updates them rather
than making duplicate clients, stations, charging points, sessions, or measurements.
The sample Cases are also checked before insertion.

## Retrieve reports and dashboards

The report and dashboard metadata is not included in the Case retrieval. Retrieve
the analytics that you created manually with:

```bash
sf project retrieve start --manifest manifest/analytics.xml --target-org YOUR_ORG_ALIAS
```

This uses `manifest/analytics.xml` and saves the report/dashboard source under
`force-app/main/default`.
