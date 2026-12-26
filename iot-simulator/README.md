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

`FAULT_CHANCE` sets how often a point breaks down (default 0.005 per event).

Every event is one Salesforce API call, and the gateway's sync adds 720 an hour.
A Developer Edition org allows 15,000 a day: 12 points every 3 seconds use that up in
under an hour, so for long demos raise `SIMULATION_INTERVAL_SECONDS` (10 seconds gives
about 3 hours).

Salesforce keeps only the last hour of measurements and duplicate-check records, and
at most the newest 600 of each (`TelemetryRetention`), because a Developer Edition
org has only 5 MB of data storage.

Run the tests with:

```bash
cd iot-simulator
.venv/bin/python -m unittest discover tests
```

## Test one known client

To make every new simulated charging session use the Salesforce Contact with external ID
`C001`, set these values in `.env`:

```env
FIXED_TEST_CLIENT=true
TEST_CLIENT_ID=C001
```

After the test, set `FIXED_TEST_CLIENT=false` to restore the normal random selection of
clients from `C001` to `C050`.
