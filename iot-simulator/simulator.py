"""Publish contract-valid VoltCare charging-point events to MQTT."""

import json
import os
import random
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone

import paho.mqtt.client as mqtt
from dotenv import load_dotenv


load_dotenv()

BROKER_HOST = os.getenv("MQTT_HOST", "127.0.0.1")
BROKER_PORT = int(os.getenv("MQTT_PORT", "1883"))
CHARGER_COUNT = int(os.getenv("CHARGER_COUNT", "15"))
CLIENT_COUNT = int(os.getenv("CLIENT_COUNT", "12"))
INTERVAL_SECONDS = float(os.getenv("SIMULATION_INTERVAL_SECONDS", "3"))
FIXED_TEST_CLIENT = os.getenv("FIXED_TEST_CLIENT", "false").strip().lower() in {
    "1",
    "true",
    "yes",
    "on",
}
TEST_CLIENT_ID = os.getenv("TEST_CLIENT_ID", "C001").strip()

STATUS_AVAILABLE = "Disponible"
STATUS_CHARGING = "En charge"
STATUS_OUT_OF_SERVICE = "Hors service"


def utc_timestamp() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


@dataclass
class SimulatedBorne:
    """A small state machine representing one VoltCare charging point."""

    borne_id: str
    status: str = STATUS_AVAILABLE
    session_id: str | None = None
    client_id: str | None = None
    energy: float = 0.0
    randomizer: random.Random = field(default_factory=random.Random)

    def event(self, event_type: str, **optional_fields: object) -> dict[str, object]:
        """Create the normalized payload consumed by the MQTT gateway."""
        return {
            "message_id": str(uuid.uuid4()),
            "borne_id": self.borne_id,
            "event_type": event_type,
            "status": self.status,
            "timestamp": utc_timestamp(),
            **optional_fields,
        }

    def next_event(self) -> dict[str, object]:
        """Advance the charger state and return exactly one valid event."""
        chance = self.randomizer.random()

        if self.status == STATUS_AVAILABLE:
            if chance < 0.02:
                self.status = STATUS_OUT_OF_SERVICE
                return self.event("FAULT", error_code="SIMULATED_CONNECTOR_ERROR")
            if chance < 0.30:
                self.status = STATUS_CHARGING
                self.session_id = f"S-{uuid.uuid4()}"
                self.client_id = (
                    TEST_CLIENT_ID
                    if FIXED_TEST_CLIENT
                    else f"C{self.randomizer.randint(1, CLIENT_COUNT):03d}"
                )
                self.energy = 0.0
                return self.event(
                    "SESSION_STARTED",
                    session_id=self.session_id,
                    client_id=self.client_id,
                )
            return self.telemetry()

        if self.status == STATUS_CHARGING:
            self.energy = round(self.energy + self.randomizer.uniform(0.2, 1.5), 2)
            if chance < 0.03:
                self.status = STATUS_OUT_OF_SERVICE
                return self.event("FAULT", error_code="SIMULATED_OVER_TEMPERATURE")
            if chance < 0.22:
                completed_energy = self.energy
                completed_session = self.session_id
                self.status = STATUS_AVAILABLE
                self.session_id = None
                self.client_id = None
                self.energy = 0.0
                return self.event(
                    "SESSION_ENDED",
                    session_id=completed_session,
                    energy=completed_energy,
                )
            return self.telemetry()

        # A fault remains visible until an explicit status-change recovery event.
        if chance < 0.20:
            self.status = STATUS_AVAILABLE
            self.session_id = None
            self.client_id = None
            self.energy = 0.0
            return self.event("STATUS_CHANGED")
        return self.telemetry()

    def telemetry(self) -> dict[str, object]:
        """Return a measurement. Session data is omitted when the charger is idle."""
        values: dict[str, object] = {
            "temperature": round(self.randomizer.uniform(20, 45), 2),
            "voltage": round(self.randomizer.uniform(220, 240), 2),
            "current": round(self.randomizer.uniform(6, 32), 2)
            if self.status == STATUS_CHARGING
            else 0.0,
        }
        if self.status == STATUS_CHARGING:
            values["session_id"] = self.session_id
            values["energy"] = self.energy
        return self.event("TELEMETRY", **values)


def on_connect(client, _userdata, _flags, reason_code, _properties):
    if reason_code != 0:
        raise RuntimeError(f"MQTT connection failed: {reason_code}")
    print(f"Connected to MQTT broker at {BROKER_HOST}:{BROKER_PORT}")


def publish_event(client: mqtt.Client, event: dict[str, object]) -> None:
    topic = f"voltcare/bornes/{event['borne_id']}/events"
    result = client.publish(topic, json.dumps(event), qos=1, retain=False)
    result.wait_for_publish()
    if result.rc != mqtt.MQTT_ERR_SUCCESS:
        raise RuntimeError(f"Could not publish event {event['message_id']}: {result.rc}")
    print(f"{topic}: {event['event_type']} ({event['status']})")


def main() -> None:
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="voltcare-simulator")
    client.on_connect = on_connect
    client.connect(BROKER_HOST, BROKER_PORT, keepalive=60)
    client.loop_start()

    bornes = [SimulatedBorne(f"B{number:03d}") for number in range(1, CHARGER_COUNT + 1)]
    client_mode = (
        f"fixed test client {TEST_CLIENT_ID}"
        if FIXED_TEST_CLIENT
        else f"random clients C001-C{CLIENT_COUNT:03d}"
    )
    print(
        f"Simulating {len(bornes)} charging points every {INTERVAL_SECONDS} seconds "
        f"using {client_mode}."
    )
    try:
        while True:
            for borne in bornes:
                publish_event(client, borne.next_event())
            time.sleep(INTERVAL_SECONDS)
    except KeyboardInterrupt:
        print("\nSimulator stopped.")
    finally:
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()
