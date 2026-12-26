# VoltCare MQTT-to-Salesforce gateway

The gateway subscribes to `voltcare/bornes/+/events`, validates every JSON message against the shared MQTT contract, and publishes valid events to the Salesforce `Borne_Telemetry__e` Platform Event.

## Local test mode

```bash
cd gateway
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
cp .env.example .env
python app.py
```

Leave `DRY_RUN=true` for the first test. The gateway will print the mapped Salesforce event instead of making an HTTP request.

## Connect Salesforce

1. Create a Salesforce External Client App configured for OAuth Client Credentials and set its **Run As** user.
2. Copy `.env.example` to `.env` if you have not already.
3. Set `DRY_RUN=false`, `SF_CLIENT_ID`, and `SF_CLIENT_SECRET` in `.env`.
4. Set `SF_LOGIN_URL` to your org's **My Domain** URL, for example `https://your-domain.my.salesforce.com`. Do not use `https://login.salesforce.com` for this flow.
5. Restart `python app.py`.

The gateway never stores a token in source files. Do not commit `.env`.

## State sent to the simulator

When `DRY_RUN=false`, the gateway also reads every charging point's status and
active session from Salesforce every `SYNC_INTERVAL_SECONDS` (default 5) and
publishes them, retained, on the MQTT topic `voltcare/state`. The simulator uses
this to follow what happens in Salesforce: a session a customer starts or stops
in the portal, or a point a technician repairs. See `iot-simulator/README.md`.

Each sync is one API call (720 an hour at 5 seconds), which counts against the org's daily API limit
together with the published events.
