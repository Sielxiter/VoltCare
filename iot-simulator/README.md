# VoltCare OCPP simulator

This folder has two learning tools:

- `central_system.py` and `charge_point.py`: a minimal OCPP 1.6 WebSocket handshake.
- `simulator.py`: the VoltCare simulator used by the application. It simulates 15 charging points and publishes contract-valid events to MQTT.

## Install

```bash
cd iot-simulator
source .venv/bin/activate
python -m pip install -r requirements.txt
```

## Run

Open two terminals. In both, activate the virtual environment.

Terminal 1:

```bash
cd /home/neogeo/Desktop/Salesforce/iot-simulator
source .venv/bin/activate
python central_system.py
```

Terminal 2:

```bash
cd /home/neogeo/Desktop/Salesforce/iot-simulator
source .venv/bin/activate
python charge_point.py
```

Expected result: the Central System logs the `BootNotification`; the charging point prints that it was accepted. Stop the server with `Ctrl+C`.

## Run the VoltCare MQTT simulator

Start Mosquitto from the repository root:

```bash
docker compose up mosquitto
```

In another terminal, start the simulator:

```bash
cd /home/neogeo/Desktop/Salesforce/iot-simulator
source .venv/bin/activate
python simulator.py
```

It publishes one event per charging point every three seconds. The event topic is `voltcare/bornes/{borne_id}/events`, with QoS 1 and no retained messages.

Use `.env.example` to change the broker address, number of simulated charging points, or event interval. Copy it to `.env` for local overrides; do not commit `.env`.

## Following Salesforce

When the gateway runs with `DRY_RUN=false`, it publishes Salesforce's view of every
charging point on `voltcare/state`. Before each event, the simulator compares the
point with it:

| In Salesforce | What the simulator does |
| --- | --- |
| A customer started a session in the portal | Takes it over: the point charges and sends energy readings for that session. A portal session ends only when the customer presses Stop (or, rarely, on a fault). |
| The customer pressed Stop | Frees the point. |
| A technician closed the Case (point back to Disponible) | Repairs the point. While following Salesforce, a broken point waits for this and does not repair itself. |
| A point was set to Hors service by hand | Breaks the point, ending its session if it had one. |
| An older session is still open (for example after a restart) | Takes it over and ends it normally later. |

A change counts only if Salesforce made it after the simulator's own last change to
that point, because Salesforce may not have processed that change yet. Without the
gateway's state (for example with `DRY_RUN=true`), the simulator works on its own as
before and broken points repair themselves after a while.

`FAULT_CHANCE` sets how often a point breaks down at random (default 0.0005 per event,
about one breakdown every 30 minutes for 12 points every 10 seconds).

## Predictive wear

Every point slowly wears out; the points in `WEARING_POINTS` (default `B004,B009`)
wear out quickly, `WEAR_PER_MINUTE` (default 0.08) for each minute of charging and a
fifth of that while idle. As wear grows, their readings drift: hotter, unstable voltage,
higher current. The AI service sees this, the risk score climbs past 70 after about
8 minutes of charging, and Salesforce opens a preventive Case. Above 75 % wear,
breakdowns become likely.

While a point has an open Case (preventive or breakdown) or is out of service,
Salesforce does not ask the AI service for new scores: the technician already has
the alert, and the chart pauses until the Case is closed.

Closing a Case on the point sets `Last_Maintenance__c`, and the simulator resets its
wear to zero on the next sync; a repair after a breakdown does the same. The Charging
Point record page shows the risk score history (`Risk_Score_History__c`, the last 60
scores) as a chart.

With the default `FAULT_CHANCE`, breakdowns come mostly from wear; at 0.005, 12 points
every 10 seconds break down about once every 3 minutes.

Every event is one Salesforce API call, and the gateway's sync adds 720 an hour.
A Developer Edition org allows 15,000 a day: at the default of 12 points every
10 seconds that lasts about 3 hours (at 3 seconds, under an hour).

Salesforce keeps only the last hour of measurements and duplicate-check records, and
at most the newest 600 of each (`TelemetryRetention`), because a Developer Edition
org has only 5 MB of data storage.

Run the tests with:

```bash
cd iot-simulator
.venv/bin/python -m unittest discover tests
```

## Control Center

The **Control Center** tab of the Voltcare app in Salesforce drives the simulator
through the gateway's snapshot, so it works wherever the simulator runs:

- **Start / Pause**: while paused the simulator sends nothing and no wear builds up.
- **Speed**: one round every 3, 10 or 30 seconds (it overrides
  `SIMULATION_INTERVAL_SECONDS`).
- Per charging point: **Break down** (a fault now), **Wear out** (wear jumps to 65 %
  and the risk score climbs within about a minute, with the AI service running) and
  **Repair** (closes its Cases; the wear resets).
- **Reset demo**: closes every Case on a charging point, ends every active session
  and sets every point available with no risk history.

The simulator and the gateway must be running for the buttons to act: the page
warns when no events arrive. Commands older than a minute are ignored, so a
restart does not replay them. After Start, the simulator resumes within about
15 seconds (the gateway syncs less often while paused).

## Test one known client

To make every new simulated charging session use the Salesforce Contact with external ID
`C001`, set these values in `.env`:

```env
FIXED_TEST_CLIENT=true
TEST_CLIENT_ID=C001
```

After the test, set `FIXED_TEST_CLIENT=false` to restore the normal random selection of
clients from `C001` to `C050`.
