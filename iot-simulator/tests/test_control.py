"""Control Center: pause, speed and one-off commands sent through Salesforce."""

import json
import random
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from simulator import (  # noqa: E402
    DEMO_WEAR,
    INTERVAL_SECONDS,
    STATUS_AVAILABLE,
    STATUS_CHARGING,
    STATUS_OUT_OF_SERVICE,
    SalesforceState,
    SimulatedBorne,
    utc_timestamp,
)

NOW = datetime(2026, 12, 31, 12, 0, tzinfo=timezone.utc)


def command(kind, at):
    return {"status": STATUS_AVAILABLE, "command": {"type": kind, "at": utc_timestamp(at)}}


def state_with(control):
    state = SalesforceState()
    snapshot = {"generated_at": utc_timestamp(), "bornes": {}}
    if control is not ...:
        snapshot["control"] = control
    state.update(json.dumps(snapshot).encode())
    return state


class CommandTest(unittest.TestCase):
    def test_fault_breaks_a_charging_point_and_ends_its_session(self):
        borne = SimulatedBorne("B001", status=STATUS_CHARGING, session_id="S-1", randomizer=random.Random(1))

        event = borne.apply_command(command("FAULT", NOW), now=NOW + timedelta(seconds=4))

        self.assertEqual(event["event_type"], "FAULT")
        self.assertEqual(event["error_code"], "DEMO_FAULT")
        self.assertEqual(borne.status, STATUS_OUT_OF_SERVICE)
        self.assertIsNone(borne.session_id)

    def test_each_command_runs_once(self):
        borne = SimulatedBorne("B001")
        self.assertIsNotNone(borne.apply_command(command("FAULT", NOW), now=NOW))
        borne.status = STATUS_AVAILABLE  # Repaired in the meantime.

        self.assertIsNone(borne.apply_command(command("FAULT", NOW), now=NOW + timedelta(seconds=5)))
        self.assertEqual(borne.status, STATUS_AVAILABLE)

    def test_old_commands_are_ignored(self):
        borne = SimulatedBorne("B001")

        self.assertIsNone(borne.apply_command(command("FAULT", NOW), now=NOW + timedelta(minutes=5)))
        self.assertEqual(borne.status, STATUS_AVAILABLE)

    def test_wear_command_wears_the_point_out(self):
        borne = SimulatedBorne("B001", wear=0.1)

        self.assertIsNone(borne.apply_command(command("WEAR", NOW), now=NOW))
        self.assertEqual(borne.wear, DEMO_WEAR)

    def test_fault_on_a_broken_point_sends_nothing(self):
        borne = SimulatedBorne("B001", status=STATUS_OUT_OF_SERVICE)

        self.assertIsNone(borne.apply_command(command("FAULT", NOW), now=NOW))

    def test_no_command_does_nothing(self):
        borne = SimulatedBorne("B001")
        self.assertIsNone(borne.apply_command({"status": STATUS_AVAILABLE, "command": None}, now=NOW))
        self.assertIsNone(borne.apply_command(None, now=NOW))


class ControlTest(unittest.TestCase):
    def test_pause_and_speed_come_from_the_snapshot(self):
        self.assertEqual(state_with({"running": False, "interval_seconds": 30}).control(), (False, 30))

    def test_speed_stays_within_limits(self):
        self.assertEqual(state_with({"running": True, "interval_seconds": 1}).control(), (True, 3))
        self.assertEqual(state_with({"running": True, "interval_seconds": 600}).control(), (True, 60))

    def test_without_control_the_simulator_runs_as_configured(self):
        self.assertEqual(state_with(None).control(), (True, INTERVAL_SECONDS))
        self.assertEqual(state_with(...).control(), (True, INTERVAL_SECONDS))
        self.assertEqual(SalesforceState().control(), (True, INTERVAL_SECONDS))


if __name__ == "__main__":
    unittest.main()
