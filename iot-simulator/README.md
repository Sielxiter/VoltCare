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

## Test one known client

To make every new simulated charging session use the Salesforce Contact with external ID
`C001`, set these values in `.env`:

```env
FIXED_TEST_CLIENT=true
TEST_CLIENT_ID=C001
```

After the test, set `FIXED_TEST_CLIENT=false` to restore the normal random selection of
clients from `C001` to `C050`.
