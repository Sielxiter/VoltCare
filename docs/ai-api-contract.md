# VoltCare — AI API Contract

Status: proposed, pending team approval.

## Transport
Salesforce Queueable Apex (Database.AllowsCallouts) calls Python FastAPI using HTTPS and a Named Credential. POST /api/v1/predict; Content-Type: application/json. Authentication mechanism to be agreed; no secrets in source code.

## Request example
```json
{"request_id":"REQ-001","borne_id":"B001","temperature":75,"voltage":210,"current":25,"energy":18.5,"timestamp":"2026-11-28T10:30:00Z"}
```

| Field | Type | Convention |
|---|---|---|
| request_id | string | Unique correlation ID; reuse on retry |
| borne_id | string | Charging point external ID |
| temperature | number | Celsius |
| voltage | number | Volts |
| current | number | Amperes |
| energy | number | Cumulative session kWh; nonnegative |
| timestamp | string | UTC ISO 8601 measurement time |

All fields required for this proposed v1 charging-telemetry request. Do not invent missing measurements. Idle telemetry handling and final model features require agreement.

## Successful response — HTTP 200
```json
{"request_id":"REQ-001","borne_id":"B001","risk_score":85,"model_version":"1.0"}
```
All fields required. IDs must match the request. Risk score is a finite number from 0 to 100 inclusive; model_version is a string. Score is not necessarily a calibrated probability.

## Salesforce processing
Update Borne__c.Risk_Score__c for the matching external ID, provided the prediction is not stale. For risk > 70 create a preventive Case if no relevant open Case exists. Assign technician and notify via the maintenance workflow. A score <= 70 does not automatically close a Case. Keep the measurement timestamp with the prediction (a proposed additional field). Do not overwrite a valid score with zero on failure.

## Errors and reliability
- HTTP 422: invalid input; log, do not retry unchanged payload.
- HTTP 401/403: authentication or authorization failure; log and investigate configuration.
- HTTP 429/5xx or timeout: bounded retries with backoff; respect Retry-After when present.
- Log failures in Integration_Log__c without secrets. Validate response before updating records.
- Batch or throttle prediction jobs to respect Salesforce limits; do not enqueue one job per measurement without reviewing volume.
- Test with Postman and Apex HttpCalloutMock, including threshold 70, duplicates, stale responses and failures.

## Pending decisions
Model features, training data, prediction frequency, timeout, retry limits, authentication, hosting, idle measurements, stale prediction tracking and duplicate Case prevention. Example score is illustrative, not a trained model result.
