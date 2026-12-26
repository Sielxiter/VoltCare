# VoltCare local data scripts

## `apex/seed-voltcare.apex`

Creates reusable demo data for the VoltCare application:

- 12 customer Accounts and 12 customer Contacts (`C001` through `C012`)
- 1 VoltCare Field Operations Account and 1 Test Technician Contact (`T001`, North sector)
- 4 Stations, one in each sector: North, South, East, and West
- 12 Charging Points (`B001` through `B012`)
- 12 completed charging sessions and measurements
- 3 open corrective maintenance Cases

The script assigns the seeded Cases to the Test Technician Contact and makes the
**Maintenance Queue** their owner. It does not create Experience Cloud login users:
creating those requires an external licence and portal configuration.

Run it manually from the `salesforce` folder:

```bash
sf apex run --file scripts/apex/seed-voltcare.apex --target-org YOUR_ORG_ALIAS
```

The external-ID objects are upserted, so rerunning the script updates them rather
than making duplicate clients, stations, charging points, sessions, or measurements.
The sample Cases are also checked and updated on reruns, so they retain the
Maintenance Queue owner and Test Technician assignment.

## `apex/send-technician-portal-reset.apex`

Sends the normal Salesforce password-reset email for the external user linked
to the seeded `T001` Test Technician Contact. Run it only after the Experience
Cloud site is active and the external user has been created.

```bash
sf apex run --file scripts/apex/send-technician-portal-reset.apex --target-org YOUR_ORG_ALIAS
```

## Retrieve reports and dashboards

The report and dashboard metadata is not included in the Case retrieval. Retrieve
the analytics that you created manually with:

```bash
sf project retrieve start --manifest manifest/analytics.xml --target-org YOUR_ORG_ALIAS
```

This uses `manifest/analytics.xml` and saves the report/dashboard source under
`force-app/main/default`.
