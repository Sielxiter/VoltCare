"""Publish contract-valid VoltCare charging-point events to MQTT."""

import json
import os
import random
import threading
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone

import paho.mqtt.client as mqtt
from dotenv import load_dotenv


load_dotenv()

BROKER_HOST = os.getenv("MQTT_HOST", "127.0.0.1")
BROKER_PORT = int(os.getenv("MQTT_PORT", "1883"))
CHARGER_COUNT = int(os.getenv("CHARGER_COUNT", "15"))
CLIENT_COUNT = int(os.getenv("CLIENT_COUNT", "12"))
INTERVAL_SECONDS = float(os.getenv("SIMULATION_INTERVAL_SECONDS", "10"))
FIXED_TEST_CLIENT = os.getenv("FIXED_TEST_CLIENT", "false").strip().lower() in {
    "1",
    "true",
    "yes",
    "on",
}
TEST_CLIENT_ID = os.getenv("TEST_CLIENT_ID", "C001").strip()
# Chance per event that a healthy charging point breaks down.
FAULT_CHANCE = float(os.getenv("FAULT_CHANCE", "0.0005"))
# Points that wear out quickly, so the AI risk score rises during a demo.
WEARING_POINTS = {
    point.strip() for point in os.getenv("WEARING_POINTS", "B004,B009").split(",") if point.strip()
}
# Wear gained per minute of charging by a wearing point (0 = new, 1 = worn out).
# At 0.08, the AI risk score passes 70 after about 10 minutes.
WEAR_PER_MINUTE = float(os.getenv("WEAR_PER_MINUTE", "0.08"))
# Every other point ages very slowly.
BASE_WEAR_PER_MINUTE = 0.002
# Above this wear the point is likely to break down if nobody services it.
CRITICAL_WEAR = 0.75

STATUS_AVAILABLE = "Disponible"
STATUS_CHARGING = "En charge"
STATUS_OUT_OF_SERVICE = "Hors service"

# Published by the gateway: Salesforce's view of every charging point.
STATE_TOPIC = "voltcare/state"
# A snapshot older than this is ignored (for example a retained one from yesterday).
MAX_STATE_AGE = timedelta(seconds=30)
# Control Center commands older than this are not run (for example after a restart).
MAX_COMMAND_AGE = timedelta(seconds=60)
# A worn-out command sets the wear here: readings drift and the risk score passes 70.
DEMO_WEAR = 0.65
# Speeds accepted from the Control Center, in seconds between rounds.
MIN_INTERVAL_SECONDS, MAX_INTERVAL_SECONDS = 3, 60
# Sessions started in the customer portal have this external ID prefix.
PORTAL_SESSION_PREFIX = "PORTAL-"
# A customer's session ends when they press Stop; it is rarely cut by a fault.
PORTAL_FAULT_CHANCE = FAULT_CHANCE / 5


def utc_timestamp(moment: datetime | None = None) -> str:
    # Milliseconds, like Salesforce, so timestamps compare exactly once stored.
    moment = moment or datetime.now(timezone.utc)
    return moment.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def parse_timestamp(value: str | None) -> datetime | None:
    """Parse an ISO 8601 time from Salesforce ("...+0000") or from this simulator ("...Z")."""
    if not value:
        return None
    value = value.replace("Z", "+00:00")
    if len(value) > 5 and value[-5] in "+-" and value[-3] != ":":
        value = f"{value[:-2]}:{value[-2:]}"
    return datetime.fromisoformat(value)


@dataclass
class SimulatedBorne:
    """A small state machine representing one VoltCare charging point."""

    borne_id: str
    status: str = STATUS_AVAILABLE
    session_id: str | None = None
    client_id: str | None = None
    energy: float = 0.0
    randomizer: random.Random = field(default_factory=random.Random)
    # When this simulator last changed the status; Salesforce changes made after it win.
    changed_at: datetime | None = None
    # True while charging a session that a customer started in the portal.
    portal_session: bool = False
    # Sessions this point started or took over, so a late snapshot cannot bring one back.
    known_sessions: set[str] = field(default_factory=set)
    # True while the gateway sends Salesforce state. A broken point then waits for
    # a technician to repair it in Salesforce instead of repairing itself.
    follows_salesforce: bool = False
    # Hardware wear, 0 (new) to 1 (worn out). It makes readings drift, which the AI
    # service detects, and makes breakdowns more likely. Servicing resets it.
    wear: float = 0.0
    wear_per_minute: float = BASE_WEAR_PER_MINUTE
    last_aged_at: datetime | None = None
    # Last maintenance seen in Salesforce (a Case on this point was closed).
    maintained_at: datetime | None = None
    # Time of the last Control Center command seen, so each one runs once.
    command_at: datetime | None = None

    def event(self, event_type: str, **optional_fields: object) -> dict[str, object]:
        """Create the normalized payload consumed by the MQTT gateway."""
        now = datetime.now(timezone.utc)
        if event_type != "TELEMETRY":
            self.changed_at = now
        return {
            "message_id": str(uuid.uuid4()),
            "borne_id": self.borne_id,
            "event_type": event_type,
            "status": self.status,
            "timestamp": utc_timestamp(now),
            **optional_fields,
        }

    def clear_session(self) -> None:
        self.session_id = None
        self.client_id = None
        self.energy = 0.0
        self.portal_session = False

    def service(self) -> None:
        """A technician serviced or repaired the point: it is as good as new."""
        self.wear = 0.0

    def age(self, now: datetime | None = None) -> None:
        """Add wear for the time since the last event: most while charging, none while broken."""
        now = now or datetime.now(timezone.utc)
        if self.last_aged_at is not None and self.status != STATUS_OUT_OF_SERVICE:
            minutes = (now - self.last_aged_at).total_seconds() / 60
            factor = 1.0 if self.status == STATUS_CHARGING else 0.2
            before = self.wear
            self.wear = min(1.0, self.wear + self.wear_per_minute * minutes * factor)
            if int(self.wear * 10) > int(before * 10):
                print(f"{self.borne_id}: wear {self.wear:.0%}")
        self.last_aged_at = now

    def fault_chance(self) -> float:
        """Breakdowns become likely once wear passes CRITICAL_WEAR."""
        base = PORTAL_FAULT_CHANCE if self.portal_session else FAULT_CHANCE
        if self.wear <= CRITICAL_WEAR:
            return base
        return base + 0.05 * (self.wear - CRITICAL_WEAR) / (1 - CRITICAL_WEAR)

    def remember(self, session_id: str) -> None:
        if len(self.known_sessions) > 200:
            self.known_sessions.clear()
        self.known_sessions.add(session_id)

    def reconcile(self, salesforce: dict[str, object] | None) -> dict[str, object] | None:
        """Follow changes made in Salesforce. Return an event to send, or None.

        Salesforce is the reference for what happened outside the charger: a
        customer starting or stopping a session in the portal, a technician
        repairing the point, or someone changing its status by hand. Changes
        older than this simulator's own last change are ignored, because
        Salesforce may not have processed that change yet.
        """
        self.follows_salesforce = bool(salesforce)
        if not salesforce:
            return None
        maintained_at = parse_timestamp(salesforce.get("maintained_at"))
        if maintained_at and (self.maintained_at is None or maintained_at > self.maintained_at):
            if self.maintained_at is not None and self.wear >= 0.01:
                print(f"{self.borne_id}: serviced in Salesforce, wear reset from {self.wear:.0%}")
            self.maintained_at = maintained_at
            self.service()
        sf_status = salesforce.get("status")
        sf_at = parse_timestamp(salesforce.get("status_at"))
        sf_session = salesforce.get("session")
        newer = sf_at is not None and (self.changed_at is None or sf_at > self.changed_at)

        # 1. An active session that this simulator did not start: take it over.
        if (
            sf_session
            and sf_session["id"] != self.session_id
            and sf_session["id"] not in self.known_sessions
        ):
            if self.status == STATUS_OUT_OF_SERVICE and not newer:
                return None  # Our fault is more recent; Salesforce will interrupt that session.
            if sf_status == STATUS_OUT_OF_SERVICE:
                # A session left open on a broken point: close it, the point stays broken.
                self.remember(sf_session["id"])
                self.status = STATUS_OUT_OF_SERVICE
                self.clear_session()
                print(f"{self.borne_id}: closed session {sf_session['id']} left open on a broken point")
                return self.event(
                    "SESSION_ENDED",
                    session_id=sf_session["id"],
                    energy=float(sf_session.get("energy") or 0.0),
                )
            self.status = STATUS_CHARGING
            self.session_id = sf_session["id"]
            self.client_id = sf_session.get("client_id")
            self.energy = float(sf_session.get("energy") or 0.0)
            self.portal_session = self.session_id.startswith(PORTAL_SESSION_PREFIX)
            self.remember(self.session_id)
            self.changed_at = max(filter(None, [sf_at, self.changed_at]), default=None)
            print(f"{self.borne_id}: took over session {self.session_id} from Salesforce")
            if sf_status != STATUS_CHARGING:
                return self.event("STATUS_CHANGED")
            return None

        if not newer:
            return None

        if self.session_id:
            # 2. Our session was closed in Salesforce (the customer pressed Stop).
            if not sf_session or sf_session["id"] != self.session_id:
                print(f"{self.borne_id}: session {self.session_id} was closed in Salesforce")
                self.clear_session()
                self.changed_at = sf_at
                if sf_status == STATUS_CHARGING:
                    self.status = STATUS_AVAILABLE
                    return self.event("STATUS_CHANGED")
                self.status = sf_status
                return None
            # 3. The point was set out of service while charging: end the session.
            if sf_status == STATUS_OUT_OF_SERVICE:
                ended_session, ended_energy = self.session_id, self.energy
                self.status = STATUS_OUT_OF_SERVICE
                self.clear_session()
                return self.event("SESSION_ENDED", session_id=ended_session, energy=ended_energy)
            return None

        # 4. Status changed in Salesforce: repaired, or set out of service by hand.
        if sf_status != self.status and sf_status in (STATUS_AVAILABLE, STATUS_OUT_OF_SERVICE):
            print(f"{self.borne_id}: status set to {sf_status} in Salesforce")
            if self.status == STATUS_OUT_OF_SERVICE:
                self.service()  # Repaired by a technician.
            self.status = sf_status
            self.changed_at = sf_at
        return None

    def apply_command(self, salesforce: dict[str, object] | None, now: datetime | None = None) -> dict[str, object] | None:
        """Run a button pressed in the Control Center once. Return an event to send, or None.

        FAULT breaks the point now. WEAR wears it out, so its readings drift and the
        AI risk score climbs within about a minute.
        """
        command = (salesforce or {}).get("command") or {}
        at = parse_timestamp(command.get("at"))
        if at is None or (self.command_at is not None and at <= self.command_at):
            return None
        self.command_at = at
        now = now or datetime.now(timezone.utc)
        if now - at > MAX_COMMAND_AGE:
            return None  # Pressed long ago, before this simulator was running.
        if command.get("type") == "WEAR":
            self.wear = max(self.wear, DEMO_WEAR)
            print(f"{self.borne_id}: worn out from the Control Center (wear {self.wear:.0%})")
            return None
        if command.get("type") == "FAULT" and self.status != STATUS_OUT_OF_SERVICE:
            print(f"{self.borne_id}: broken down from the Control Center")
            self.status = STATUS_OUT_OF_SERVICE
            self.clear_session()  # Salesforce interrupts the active session.
            return self.event("FAULT", error_code="DEMO_FAULT")
        return None

    def next_event(self) -> dict[str, object]:
        """Advance the charger state and return exactly one valid event."""
        self.age()
        chance = self.randomizer.random()

        if self.status == STATUS_AVAILABLE:
            if chance < self.fault_chance():
                self.status = STATUS_OUT_OF_SERVICE
                return self.event("FAULT", error_code="SIMULATED_CONNECTOR_ERROR")
            if chance < 0.30:
                self.status = STATUS_CHARGING
                self.session_id = f"S-{uuid.uuid4()}"
                self.portal_session = False
                self.remember(self.session_id)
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
            if chance < self.fault_chance():
                self.status = STATUS_OUT_OF_SERVICE
                return self.event("FAULT", error_code="SIMULATED_OVER_TEMPERATURE")
            # A portal session ends only when the customer presses Stop.
            if not self.portal_session and chance < 0.22:
                completed_energy = self.energy
                completed_session = self.session_id
                self.status = STATUS_AVAILABLE
                self.clear_session()
                return self.event(
                    "SESSION_ENDED",
                    session_id=completed_session,
                    energy=completed_energy,
                )
            return self.telemetry()

        # Out of service. When following Salesforce, the point stays broken until a
        # technician closes the Case (reconcile then sees it Disponible again).
        # Without Salesforce state it recovers by itself after a while.
        if not self.follows_salesforce and chance < 0.20:
            self.status = STATUS_AVAILABLE
            self.clear_session()
            return self.event("STATUS_CHANGED")
        return self.telemetry()

    def telemetry(self) -> dict[str, object]:
        """Return a measurement. Session data is omitted when the charger is idle.

        A worn point runs hotter, its voltage drifts away from 230 V and it draws a
        high current: the pattern the AI risk model was trained to recognise.
        """
        r, wear = self.randomizer, self.wear
        temperature = r.uniform(20, 45) * (1 - wear) + wear * r.gauss(62, 6)
        voltage = r.gauss(230, 3) + r.choice([-1, 1]) * wear * r.gauss(20, 4)
        values: dict[str, object] = {
            "temperature": round(temperature, 2),
            "voltage": round(voltage, 2),
            "current": round(max(0.0, r.uniform(6, 32) * (1 - wear) + wear * r.gauss(30, 4)), 2)
            if self.status == STATUS_CHARGING
            else 0.0,
        }
        if self.status == STATUS_CHARGING:
            values["session_id"] = self.session_id
            values["energy"] = self.energy
        return self.event("TELEMETRY", **values)


class SalesforceState:
    """The latest snapshot from the gateway, shared with the MQTT network thread."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._snapshot: dict[str, object] | None = None

    def update(self, payload: bytes) -> None:
        try:
            snapshot = json.loads(payload.decode("utf-8"))
            parse_timestamp(snapshot["generated_at"])
            if not isinstance(snapshot["bornes"], dict):
                raise ValueError
        except (UnicodeDecodeError, ValueError, KeyError, TypeError):
            print("Ignored an invalid Salesforce state message.")
            return
        with self._lock:
            self._snapshot = snapshot

    def _current(self) -> dict[str, object] | None:
        with self._lock:
            snapshot = self._snapshot
        if not snapshot:
            return None
        age = datetime.now(timezone.utc) - parse_timestamp(snapshot["generated_at"])
        return snapshot if age <= MAX_STATE_AGE else None

    def bornes(self) -> dict[str, dict[str, object]]:
        """Charging points by external ID, or nothing if the snapshot is missing or old."""
        snapshot = self._current()
        return snapshot["bornes"] if snapshot else {}

    def control(self) -> tuple[bool, float]:
        """Whether to run and the seconds between rounds, as set in the Control Center.

        Without a recent snapshot or a control record, the simulator runs at its
        configured interval, as before.
        """
        snapshot = self._current()
        control = (snapshot or {}).get("control")
        if not isinstance(control, dict):
            return True, INTERVAL_SECONDS
        try:
            interval = float(control.get("interval_seconds") or INTERVAL_SECONDS)
        except (TypeError, ValueError):
            interval = INTERVAL_SECONDS
        interval = min(MAX_INTERVAL_SECONDS, max(MIN_INTERVAL_SECONDS, interval))
        return control.get("running") is not False, interval


salesforce_state = SalesforceState()


def on_connect(client, _userdata, _flags, reason_code, _properties):
    if reason_code != 0:
        raise RuntimeError(f"MQTT connection failed: {reason_code}")
    client.subscribe(STATE_TOPIC, qos=1)
    print(f"Connected to MQTT broker at {BROKER_HOST}:{BROKER_PORT}")


def on_message(_client, _userdata, message):
    if message.topic == STATE_TOPIC:
        salesforce_state.update(message.payload)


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
    client.on_message = on_message
    client.connect(BROKER_HOST, BROKER_PORT, keepalive=60)
    client.loop_start()

    bornes = [SimulatedBorne(f"B{number:03d}") for number in range(1, CHARGER_COUNT + 1)]
    for borne in bornes:
        if borne.borne_id in WEARING_POINTS:
            borne.wear_per_minute = WEAR_PER_MINUTE
    client_mode = (
        f"fixed test client {TEST_CLIENT_ID}"
        if FIXED_TEST_CLIENT
        else f"random clients C001-C{CLIENT_COUNT:03d}"
    )
    print(
        f"Simulating {len(bornes)} charging points every {INTERVAL_SECONDS} seconds "
        f"using {client_mode}."
    )
    if WEARING_POINTS:
        print(f"Wearing out quickly: {', '.join(sorted(WEARING_POINTS))} ({WEAR_PER_MINUTE:g} per minute of charging).")
    paused = False
    interval = INTERVAL_SECONDS
    try:
        while True:
            running, new_interval = salesforce_state.control()
            if not running:
                if not paused:
                    print("Paused from the Control Center.")
                    paused = True
                for borne in bornes:
                    borne.last_aged_at = None  # No wear while paused.
                time.sleep(1)
                continue
            if paused:
                print("Resumed from the Control Center.")
                paused = False
            if new_interval != interval:
                print(f"Speed set to one round every {new_interval:g} seconds.")
                interval = new_interval
            state = salesforce_state.bornes()
            for borne in bornes:
                salesforce = state.get(borne.borne_id)
                event = (
                    borne.apply_command(salesforce)
                    or borne.reconcile(salesforce)
                    or borne.next_event()
                )
                publish_event(client, event)
            time.sleep(interval)
    except KeyboardInterrupt:
        print("\nSimulator stopped.")
    finally:
        client.loop_stop()
        client.disconnect()


if __name__ == "__main__":
    main()
