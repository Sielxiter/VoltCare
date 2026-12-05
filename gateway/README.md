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
