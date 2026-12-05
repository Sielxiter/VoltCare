"""Subscribe to VoltCare MQTT events and publish valid events to Salesforce."""

import os

import paho.mqtt.client as mqtt
from dotenv import load_dotenv

from salesforce import SalesforcePublisher
from validator import ValidationError, validate_event


load_dotenv()

BROKER_HOST = os.getenv("MQTT_HOST", "127.0.0.1")
BROKER_PORT = int(os.getenv("MQTT_PORT", "1883"))
TOPIC = "voltcare/bornes/+/events"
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


def main() -> None:
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="voltcare-gateway")
    client.on_connect = on_connect
    client.on_message = on_message
    client.connect(BROKER_HOST, BROKER_PORT, keepalive=60)
    print(f"Connecting to MQTT broker at {BROKER_HOST}:{BROKER_PORT}")
    try:
        client.loop_forever()
    except KeyboardInterrupt:
        print("\nGateway stopped.")
    finally:
        client.disconnect()


if __name__ == "__main__":
    main()
