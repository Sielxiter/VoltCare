# Deploy VoltCare to your Salesforce org

This guide installs the VoltCare Salesforce metadata into **your own** Salesforce Developer Edition, sandbox, or scratch org.

## Before you start

You need:

- Salesforce CLI (`sf`) installed.
- Access to a Salesforce org where you can deploy metadata.
- This repository cloned locally.

The deployment creates or updates the VoltCare app, custom objects, custom fields, custom tabs, and the `Borne_Telemetry__e` Platform Event. It does not load business data or credentials.

## 1. Open the Salesforce project

From the repository root, run:

```bash
cd salesforce
```

## 2. Sign in to your org

Choose an alias for your org. The following example uses `my-voltcare-org`:

```bash
sf org login web --alias my-voltcare-org
```

A browser window opens. Sign in to the Salesforce org where you want VoltCare installed.

## 3. Validate first

This checks whether Salesforce accepts the metadata without making changes:

```bash
sf project deploy start \
  --source-dir force-app/main/default \
  --target-org my-voltcare-org \
  --dry-run
```

Only continue when the command finishes with `Status: Succeeded`.

## 4. Deploy

Run:

```bash
sf project deploy start \
  --source-dir force-app/main/default \
  --target-org my-voltcare-org
```

## 5. Verify in Salesforce

Open the org:

```bash
sf org open --target-org my-voltcare-org
```

In App Launcher, open **Voltcare**. You should see the Station, Charging Point, Charging Session, and Charging Point Measurement tabs.

## Updating an existing installation

Pull the latest repository changes, then repeat the validation and deployment commands. Salesforce updates existing metadata with the same API names instead of creating duplicate objects or fields.

## Common problems

- **`No default org found`** — include `--target-org my-voltcare-org` exactly as shown.
- **Deployment fails** — read the component failure table, fix the named metadata file, then run the dry run again.
- **No access to objects or fields after deployment** — ask an org administrator to assign appropriate permissions. Permission sets are not included in this schema-only deployment.

