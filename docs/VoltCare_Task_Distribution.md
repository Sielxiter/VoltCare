# VoltCare --- Team Task Distribution

**Team:** 6 members · **Schedule:** 10 weeks · **Status:** Proposed allocation, subject to team approval.

## 1. Shared references

-   `AGENTS.md` (repository root)
-   `docs/VoltCare_Data_Model_v1.1.md`
-   `docs/mqtt-contract.md`
-   `docs/ai-api-contract.md`
-   `docs/telegram-notification-contract.md`

## 2. Responsibilities and deliverables

### Member 1 --- Team leader: Architecture, DevOps and integration

-   Maintain shared Salesforce metadata and contracts.
-   Configure Salesforce API authentication.
-   Prepare Docker Compose infrastructure.
-   Review pull requests and manage integration.
-   Perform end-to-end testing.

**Deliverable:** Fully integrated VoltCare platform.

### Member 2 --- IoT simulator and gateway

**Stack:** Python, OCPP, MQTT, REST API.

-   Simulate 15 charging points.
-   Generate measurements, sessions and failures.
-   Publish MQTT messages to Mosquitto.
-   Develop the gateway and Salesforce Platform Event publishing.
-   Implement validation and retries.

**Deliverable:** Salesforce successfully receives simulated IoT events.

**Reference:** `mqtt-contract.md`.

### Member 3 --- AI prediction service

**Stack:** Python, Scikit-learn, FastAPI.

-   Prepare the training dataset.
-   Train and evaluate a prediction model.
-   Generate risk scores between 0 and 100.
-   Implement the prediction REST endpoint.
-   Test and containerize the service.

**Deliverable:** Functional prediction API with documented model evaluation.

**Reference:** `ai-api-contract.md`.

### Member 4 --- Salesforce backend

**Stack:** Apex, Platform Events, Queueable Apex.

-   Implement the `Borne_Telemetry__e` subscriber.
-   Process TELEMETRY, SESSION_STARTED, SESSION_ENDED, FAULT and STATUS_CHANGED events.
-   Update Salesforce records.
-   Handle duplicate and outdated events.
-   Integrate the AI API using Queueable Apex.
-   Write Apex unit tests.

**Deliverable:** Functional Salesforce backend processing IoT events and AI predictions.

**References:** `mqtt-contract.md`, `ai-api-contract.md`.

### Member 5 --- Maintenance and automation

**Stack:** Salesforce Flow, Cases, Telegram.

-   Automate maintenance Case creation.
-   Assign technicians according to sectors.
-   Manage the maintenance lifecycle.
-   Restore charging point availability after repair.
-   Implement Telegram notifications.
-   Handle notification failures and retries.

**Deliverable:** Automated maintenance workflow.

**Reference:** `telegram-notification-contract.md`.

### Member 6 --- Frontend and analytics

**Stack:** LWC, Experience Cloud, Reports, Dashboards.

-   Develop the customer portal.
-   Display charging stations on an interactive map.
-   Display charging point availability.
-   Display customer charging history.
-   Create operational reports and dashboards.

**Deliverable:** Customer portal and monitoring dashboard.

## 3. Dependencies and parallel development

All members use the shared configuration prepared by Member 1. Integration dependencies are not development blockers.

  Member   Independent testing approach
  -------- ----------------------------------------------------------
  M1       End-to-end integration tests
  M2       Mosquitto and mock Salesforce responses
  M3       Mock measurement JSON and Postman
  M4       Manually published Platform Events and mock AI responses
  M5       Seeded records and manually created Cases
  M6       Seeded Salesforce records

``` mermaid
flowchart TD
    M1[Shared configuration - M1] --> M2[IoT and gateway - M2]
    M1 --> M3[AI service - M3]
    M1 --> M4[Apex backend - M4]
    M1 --> M5[Maintenance - M5]
    M1 --> M6[Frontend - M6]
    M2 -. Event contract .-> M4
    M3 -. AI API contract .-> M4
    M4 -. Record updates .-> M5
    M4 -. Salesforce records .-> M6
    M5 -. Maintenance records .-> M6
```

**Important coordination rule:** Proposed ownership is for Apex (M4) to process events and update records, and Flow (M5) to create and assign maintenance Cases. Both members must agree on the handoff and duplicate prevention before implementation. Do not implement Case creation independently in both components.

## 4. Git branches

  Branch                       Owner
  ---------------------------- ------------------
  `main`                       Stable version
  `develop`                    Team integration
  `feature/iot-gateway`        M2
  `feature/ai-service`         M3
  `feature/apex-events`        M4
  `feature/maintenance-flow`   M5
  `feature/frontend`           M6

M1 reviews pull requests and coordinates integration. Salesforce developers use their own development orgs; the leader's org serves as the integration environment.

## 5. Proposed 10-week schedule

  Workstream             Start week   End week
  -------------------- ------------ ----------
  M1 --- Integration              1         10
  M2 --- IoT                      1          5
  M3 --- AI                       1          5
  M4 --- Apex                     1          6
  M5 --- Automation               1          6
  M6 --- Frontend                 1          7
  Integration tests               6          9
  Final demo                     10         10

## 6. Development rules

-   Work on your own feature branch.
-   Respect `AGENTS.md` and the shared contracts.
-   Document installation and testing in your README.
-   Never commit credentials or tokens.
-   Submit pull requests for review.
-   Request approval before modifying the shared data model or API contracts.

The allocation and schedule are proposals and can be adjusted to team members' skills. Individual task specifications may be added later under `docs/tasks/`.
