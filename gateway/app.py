"""Subscribe to VoltCare MQTT events and publish valid events to Salesforce."""

import json
import os
import threading
from datetime import datetime, timezone

import paho.mqtt.client as mqtt
from dotenv import load_dotenv

from salesforce import SalesforcePublisher
from validator import ValidationError, validate_event


load_dotenv()

BROKER_HOST = os.getenv("MQTT_HOST", "127.0.0.1")
BROKER_PORT = int(os.getenv("MQTT_PORT", "1883"))
TOPIC = "voltcare/bornes/+/events"
STATE_TOPIC = "voltcare/state"
SYNC_INTERVAL_SECONDS = float(os.getenv("SYNC_INTERVAL_SECONDS", "5"))
PAUSED_SYNC_INTERVAL_SECONDS = 15
publisher = SalesforcePublisher()


def on_connect(client, _userdata, _flags, reason_code, _properties):
    if reason_code != 0:
        raise RuntimeError(f"MQTT connection failed: {reason_code}")
    client.subscribe(TOPIC, qos=1)
    print(f"Subscribed to {TOPIC}")


def on_message(_client, _userdata, message):
    try:
        event = validate_event(message.topic, message.payload)
        publisher.publish(event)
    except ValidationError as exc:
        print(f"Rejected MQTT event on {message.topic}: {exc}")
    except RuntimeError as exc:
        # Do not print payloads: they may contain customer IDs or future sensitive data.
        print(f"Gateway publish error: {exc}")


def sync_state(client: mqtt.Client, stop: threading.Event) -> None:
    """Publish Salesforce's view of every charging point for the simulator.

    A customer can start or stop a session in the portal, and a technician can
    repair a point. The simulator reads this snapshot to follow those changes.
    The message is retained so a simulator started later gets it at once.
    """
    paused = False
    while not stop.is_set():
        try:
            state = publisher.fetch_state()
            snapshot = {
                "generated_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
                **state,
            }
            client.publish(STATE_TOPIC, json.dumps(snapshot), qos=1, retain=True)
            paused = bool(state["control"]) and not state["control"]["running"]
        except (RuntimeError, ValueError, KeyError) as exc:
            # Keep syncing: a missed snapshot only delays the simulator by one interval.
            print(f"State sync error: {exc}")
        # While paused from the Control Center, sync less often to save API calls.
        stop.wait(PAUSED_SYNC_INTERVAL_SECONDS if paused else SYNC_INTERVAL_SECONDS)


def main() -> None:
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="voltcare-gateway")
    client.on_connect = on_connect
    client.on_message = on_message
    client.connect(BROKER_HOST, BROKER_PORT, keepalive=60)
    print(f"Connecting to MQTT broker at {BROKER_HOST}:{BROKER_PORT}")
    stop = threading.Event()
    if not publisher.dry_run:
        threading.Thread(target=sync_state, args=(client, stop), daemon=True).start()
        print(f"Publishing Salesforce state on {STATE_TOPIC} every {SYNC_INTERVAL_SECONDS:g} seconds")
    try:
        client.loop_forever()
    except KeyboardInterrupt:
        print("\nGateway stopped.")
    finally:
        stop.set()
        client.disconnect()


if __name__ == "__main__":
    main()
