# AGENTS.md — VoltCare

## Project mission
VoltCare is a six-person academic PFS project for simulated electric vehicle charging station management and predictive maintenance. Salesforce is the central source of truth. Keep the implementation simple, modular, testable and suitable for a Developer Edition org.

## Read before editing
- `docs/VoltCare_Data_Model_v1.1.md`: current proposed schema, relationships, API names and business rules. Supersedes v1.0.
- `docs/mqtt-contract.md`: MQTT topics, JSON schema, event types and Salesforce field mapping.
- `docs/ai-api-contract.md`: prediction request/response and error handling.
- `docs/telegram-notification-contract.md`: technician notification contract.
- If present, `explained.md` and `Cahier des charges PFS — VoltCare.pdf` provide project background and original requirements. Locate them in the repository if needed.

Read the actual files, not just this summary. The contracts are drafts pending team approval. Some older pending-decision notes are addressed by v1.1 (Client_Id__c, sector and timestamp fields, proposed tracking objects). Do not silently resolve remaining conflicts or change public contracts. Report missing files and ambiguities.

## Architecture and repository
```text
Python/OCPP simulator -> Mosquitto (MQTT) -> Python gateway
  -> Salesforce REST API (OAuth 2.0) -> Borne_Telemetry__e
  -> Apex subscriber -> Salesforce records
Salesforce Queueable Apex -> FastAPI/scikit-learn -> risk score
Case -> assignment Flow -> asynchronous Apex -> Telegram Bot API
Salesforce Reports/Dashboards + LWC/Experience Cloud portal
```
- `salesforce/`: Salesforce DX project, metadata, Apex, Flows, LWC.
- `iot-simulator/`: simulated charging points and MQTT publisher.
- `gateway/`: MQTT subscriber, validation, field mapping and Salesforce publishing.
- `ai-service/`: prediction API and model.
- `infrastructure/`: Docker/Mosquitto and deployment configuration.
- `docs/`: shared contracts and schema.

## Current state and immediate task
The project lead has authenticated Salesforce CLI with alias `VoltCare`, generated the local DX project, retrieved the existing Lightning App (API name `Voltcare`, file `salesforce/force-app/main/default/applications/Voltcare.app-meta.xml`), and pushed a repository. Verify actual files and Git status; do not assume other metadata exists. Do not recreate or rename the app.

Current milestone: implement the shared Salesforce schema as source-controlled XML, not by manually clicking through Setup. Unless the user requests a different task, focus on metadata only; do not implement all services, Apex business logic or Flows yet.

1. Inspect existing metadata and the DX project configuration; preserve existing work.
2. Read v1.1 and all contracts. Present a short plan and flag unresolved choices (field lengths, precision, requiredness, defaults, sharing, retention). Use conservative proposed defaults only with explicit disclosure; ask before consequential schema changes.
3. Create custom object and field metadata in dependency order: Station__c, Borne__c, Session_Recharge__c, Mesure_Borne__c, Integration_Log__c, Processed_Event__c, Notification_Log__c. The last two are proposed technical objects; confirm approval before implementing them.
4. Extend standard Case, Contact and User with the custom fields in v1.1; reuse standard fields and Account, do not recreate them.
5. Define Borne_Telemetry__e and all documented fields including Client_Id__c. Use valid Platform Event field types and appropriate publish behavior; document the choice.
6. Prepare custom tabs and permission sets as needed, with least privilege; add approved tabs to the existing app without removing existing navigation. Do not grant broad access by default.
7. Check metadata and dependencies. From `salesforce/`, propose a dry run: `sf project deploy start --source-dir force-app/main/default --target-org VoltCare --dry-run`. Only deploy to an explicitly confirmed target with user approval. Report actual results and any limitations; do not claim success without verification.
8. Summarize files, assumptions, validation and remaining work. Let the lead review before committing/pushing or deploying to teammates' orgs.

## Shared business rules
- MQTT topic `voltcare/bornes/{borne_id}/events`; subscribe to `voltcare/bornes/+/events`. QoS 1, retain=false, UTF-8 JSON. Gateway maps snake_case fields to Salesforce API names exactly as documented.
- Events: TELEMETRY, SESSION_STARTED, SESSION_ENDED, FAULT, STATUS_CHANGED. Platform Events transport messages; Apex persists records. Do not treat events as permanent database tables.
- Borne statuses: `Disponible`, `En charge`, `Hors service`. Session statuses: `En cours`, `Terminée`, `Interrompue`. Preserve accents and capitalization.
- Use external IDs to resolve records. UUID message IDs survive retries; durable deduplication and business updates must be atomic. Prevent stale status updates and do not clear active faults from ordinary telemetry. Energy is cumulative session kWh; timestamps UTC ISO 8601; omit nonapplicable fields rather than inventing zeros.
- AI endpoint `POST /api/v1/predict`; use Queueable Apex with callouts and Named Credential. Validate IDs, score 0–100 and freshness. Risk strictly greater than 70 creates a preventive Case if no relevant open Case exists; FAULT creates corrective maintenance. Lower risk alone does not close a Case.
- Assign the least busy technician of the station's sector (`TechnicianAssigner`: open Cases count 1, High priority 2; ties go to the longest waiting; technicians On Leave are skipped; with none in the sector, any available technician). Notify only after assignment to an eligible user, not merely a queue. Keep Cases on notification failure. Telegram token injection must be verified securely; use a relay if necessary.
- Track sanitized integration failures, bounded retries and notification attempts. Respect Salesforce governor, event and storage limits; batch and throttle processing.

## Engineering and collaboration rules
- One monorepo; separate component ownership and development orgs where possible. The lead's org is the integration target, not a shared unrestricted workspace.
- Preserve exact API names and JSON contracts. No unnecessary frameworks or unrelated refactors. Keep changes scoped to the requested milestone.
- Apex must be bulkified: avoid SOQL/DML in loops, use collections and asynchronous callouts appropriately. Test with HttpCalloutMock; target at least 75% Apex coverage and meaningful assertions. Test duplicates, stale events, threshold boundaries and failure paths.
- Use synthetic test data. Never commit credentials, OAuth tokens, bot tokens, local CLI authentication files, real customer data or `.env` files. Use environment variables/secure credentials and sanitized logs.
- Do not delete existing metadata, reset Git, force push, modify unrelated branches, or deploy to an org without approval. Inspect Git status before changes; do not overwrite teammate work.
- Report commands actually run, test results, blockers, and decisions made. If CLI/org access is unavailable, prepare local files and commands without claiming deployment.

## Later milestones (not the current task)
Implement event subscriber, simulator/gateway, AI API, Case assignment and notification workflow, dashboards and customer portal in parallel using approved contracts and mocks. Integration acceptance demo: simulated fault -> Borne status update -> Case creation and assignment -> technician notification -> dashboard update. Verify actual requirements and pending decisions before each milestone.
