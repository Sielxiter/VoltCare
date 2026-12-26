# VoltCare AI service

FastAPI service that returns a charging-point failure risk score from 0 to 100,
following `docs/ai-api-contract.md`.

## Model

`train.py` trains a Random Forest and compares it with a logistic-regression
baseline. Results are written to `model/metrics.json`.

| Model | Recall above 70 | F1 above 70 | PR-AUC |
|---|---|---|---|
| Logistic regression (baseline) | 0.53 | 0.68 | 0.81 |
| Random Forest (used) | 0.75 | 0.84 | 0.82 |

**The training data is synthetic.** The Mendeley dataset labels battery faults,
not charger hardware failures (`docs/VoltCare_Mendeley_Dataset.md`), so the model
learns from a generated charger-wear dataset: healthy chargers stay in the
simulator's normal ranges, worn chargers run hot with unstable voltage and high
current, and 5% of labels are flipped. Treat the scores as a working pipeline,
not a validated failure prediction.

Features: `temperature`, `voltage`, `current`, `energy`. The score is the
predicted probability of the worn class multiplied by 100.

## Run locally

```bash
cd ai-service
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python train.py
.venv/bin/uvicorn app.main:app --port 8000
.venv/bin/python -m pytest -q
```

Or with Docker, from the repository root: `docker compose up --build ai-service`.
The image trains the model while it builds.

## API

`POST /api/v1/predict`

```json
{"request_id":"REQ-001","borne_id":"B001","temperature":78,"voltage":206,"current":36,"energy":12,"timestamp":"2026-12-21T10:00:00Z"}
```

Returns `{"request_id":"REQ-001","borne_id":"B001","risk_score":88.4,"model_version":"1.0"}`.
Invalid input returns HTTP 422. `GET /health` reports the model version.

When the `AI_API_KEY` environment variable is set, calls must send it in the
`X-API-Key` header, otherwise they get HTTP 401. Never commit the key.

## Connect Salesforce

Salesforce runs in the cloud, so it cannot call `localhost`. Expose the service
with a tunnel such as `ngrok http 8000`, or deploy the image to a host such as
Render, then create a **legacy** Named Credential in Setup:

| Field | Value |
|---|---|
| Label and Name | `VoltCare_AI` |
| URL | the public HTTPS address, without a trailing slash |
| Identity Type | Named Principal |
| Authentication Protocol | Password Authentication |
| Username | `voltcare` |
| Password | the same value as `AI_API_KEY` |
| Generate Authorization Header | unchecked |
| Allow Merge Fields in HTTP Header | checked |

`RiskPredictionJob` sends the password as the `X-API-Key` header. Salesforce
scores only charging telemetry (the contract requires energy), at most once
every 5 minutes per charging point. A score above 70 triggers the
**Create Preventive Case on High Risk** Flow, which opens one preventive Case if
the charging point has no open Case, assigns the sector technician, and so sends
the Telegram alert. Errors are logged in `Integration_Log__c` with source
`AI Service`.

## Demo deployment on AWS EC2 (free tier)

The demo runs on one `t3.micro` instance in `eu-west-3`, named `voltcare-ai`:

- Docker runs the service with `AI_API_KEY` set; the key is kept outside the
  repository, in `~/.voltcare-ai-key` on the deploying machine.
- Salesforce Named Credentials accept only `https://` addresses, so a Caddy
  container serves the API at `https://<ip-with-dashes>.sslip.io` with a free
  Let's Encrypt certificate. sslip.io maps that name to the IP; no domain is bought.
- The security group opens 80 and 443 to everyone, port 22 only to the deploying
  machine's IP, and keeps port 8000 closed to the outside.

An Elastic IP keeps the address fixed, so the instance can be stopped and
started without changing Caddy or the Named Credential. AWS bills an Elastic IP
while the instance is stopped. When the project ends, terminate the instance and
release the Elastic IP, then delete the security group and key pair.

If you change the Named Credential's URL, delete and recreate it: updating it in
place lost its saved password and the callouts failed.
