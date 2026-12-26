"""How a simulated charging point follows changes made in Salesforce.

Run from iot-simulator/:  python -m unittest discover tests
"""

import random
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from simulator import (  # noqa: E402
    STATUS_AVAILABLE,
    STATUS_CHARGING,
    STATUS_OUT_OF_SERVICE,
    SimulatedBorne,
    utc_timestamp,
)


def at(seconds: float) -> datetime:
    return datetime(2026, 12, 26, 12, 0, tzinfo=timezone.utc) + timedelta(seconds=seconds)


def salesforce(status, seconds, session=None):
    return {
        "status": status,
        "status_at": at(seconds).strftime("%Y-%m-%dT%H:%M:%S.000+0000"),
        "session": session,
    }


PORTAL = {"id": "PORTAL-005-123", "client_id": "C001", "energy": 0.0}


class PortalSessionTests(unittest.TestCase):
    def setUp(self):
        self.borne = SimulatedBorne("B001", changed_at=at(0))

    def test_takes_over_a_session_started_in_the_portal(self):
        event = self.borne.reconcile(salesforce(STATUS_CHARGING, 10, PORTAL))
        self.assertIsNone(event)  # Salesforce already shows the point as charging
        self.assertEqual(STATUS_CHARGING, self.borne.status)
        self.assertEqual("PORTAL-005-123", self.borne.session_id)
        self.assertTrue(self.borne.portal_session)

        telemetry = self.borne.next_event()
        self.assertIn(telemetry["event_type"], {"TELEMETRY", "FAULT"})
        if telemetry["event_type"] == "TELEMETRY":
            self.assertEqual("PORTAL-005-123", telemetry["session_id"])
            self.assertGreater(telemetry["energy"], 0)

    def test_portal_session_never_ends_by_itself(self):
        self.borne.reconcile(salesforce(STATUS_CHARGING, 10, PORTAL))
        self.borne.randomizer = random.Random(1)
        events = {self.borne.next_event()["event_type"] for _ in range(200)}
        self.assertNotIn("SESSION_ENDED", events)

    def test_releases_the_point_when_the_customer_stops(self):
        self.borne.reconcile(salesforce(STATUS_CHARGING, 10, PORTAL))
        event = self.borne.reconcile(salesforce(STATUS_AVAILABLE, 60))
        self.assertIsNone(event)
        self.assertEqual(STATUS_AVAILABLE, self.borne.status)
        self.assertIsNone(self.borne.session_id)
        self.assertFalse(self.borne.portal_session)

    def test_stopped_session_is_not_taken_over_again_from_a_late_snapshot(self):
        self.borne.reconcile(salesforce(STATUS_CHARGING, 10, PORTAL))
        self.borne.reconcile(salesforce(STATUS_AVAILABLE, 60))
        self.borne.reconcile(salesforce(STATUS_CHARGING, 10, PORTAL))
        self.assertIsNone(self.borne.session_id)

    def test_sets_charging_status_when_salesforce_did_not(self):
        event = self.borne.reconcile(salesforce(STATUS_AVAILABLE, 10, PORTAL))
        self.assertEqual("STATUS_CHANGED", event["event_type"])
        self.assertEqual(STATUS_CHARGING, event["status"])

    def test_portal_session_replaces_a_session_salesforce_rejected(self):
        # Both started at once: Salesforce kept the portal session.
        self.borne.status = STATUS_CHARGING
        self.borne.session_id = "S-local"
        self.borne.remember("S-local")
        self.borne.changed_at = at(20)
        self.borne.reconcile(salesforce(STATUS_CHARGING, 10, PORTAL))
        self.assertEqual("PORTAL-005-123", self.borne.session_id)


class OwnChangesTests(unittest.TestCase):
    def test_own_newer_fault_is_kept_over_an_older_snapshot(self):
        borne = SimulatedBorne("B001", status=STATUS_OUT_OF_SERVICE, changed_at=at(30))
        self.assertIsNone(borne.reconcile(salesforce(STATUS_AVAILABLE, 10)))
        self.assertEqual(STATUS_OUT_OF_SERVICE, borne.status)

    def test_own_session_not_yet_in_salesforce_is_kept(self):
        borne = SimulatedBorne("B001", status=STATUS_CHARGING, session_id="S-1", changed_at=at(30))
        borne.remember("S-1")
        borne.reconcile(salesforce(STATUS_AVAILABLE, 10))
        self.assertEqual("S-1", borne.session_id)

    def test_event_timestamp_matches_the_change_time(self):
        borne = SimulatedBorne("B001")
        event = borne.event("STATUS_CHANGED")
        self.assertEqual(event["timestamp"], utc_timestamp(borne.changed_at))


class SalesforceStatusTests(unittest.TestCase):
    def test_follows_a_repair(self):
        borne = SimulatedBorne("B001", status=STATUS_OUT_OF_SERVICE, changed_at=at(0))
        borne.reconcile(salesforce(STATUS_AVAILABLE, 100))
        self.assertEqual(STATUS_AVAILABLE, borne.status)

    def test_follows_a_point_set_out_of_service_by_hand(self):
        borne = SimulatedBorne("B001", changed_at=at(0))
        borne.reconcile(salesforce(STATUS_OUT_OF_SERVICE, 100))
        self.assertEqual(STATUS_OUT_OF_SERVICE, borne.status)

    def test_ends_its_session_when_set_out_of_service_while_charging(self):
        borne = SimulatedBorne("B001", status=STATUS_CHARGING, session_id="S-1", energy=4.2, changed_at=at(0))
        event = borne.reconcile(salesforce(STATUS_OUT_OF_SERVICE, 100, {"id": "S-1", "energy": 4.2}))
        self.assertEqual("SESSION_ENDED", event["event_type"])
        self.assertEqual("S-1", event["session_id"])
        self.assertEqual(STATUS_OUT_OF_SERVICE, borne.status)

    def test_broken_point_waits_for_repair_when_following_salesforce(self):
        borne = SimulatedBorne("B001", status=STATUS_OUT_OF_SERVICE, changed_at=at(0), randomizer=random.Random(3))
        for _ in range(100):
            self.assertIsNone(borne.reconcile(salesforce(STATUS_OUT_OF_SERVICE, 0)))
            self.assertEqual("TELEMETRY", borne.next_event()["event_type"])
        self.assertEqual(STATUS_OUT_OF_SERVICE, borne.status)

    def test_broken_point_repairs_itself_without_salesforce(self):
        borne = SimulatedBorne("B001", status=STATUS_OUT_OF_SERVICE, randomizer=random.Random(3))
        events = []
        for _ in range(100):
            borne.reconcile(None)
            events.append(borne.next_event()["event_type"])
        self.assertIn("STATUS_CHANGED", events)

    def test_closes_a_session_left_open_on_a_broken_point(self):
        borne = SimulatedBorne("B001", changed_at=at(0))
        event = borne.reconcile(salesforce(STATUS_OUT_OF_SERVICE, 100, {"id": "S-old", "energy": 2.0}))
        self.assertEqual("SESSION_ENDED", event["event_type"])
        self.assertEqual("S-old", event["session_id"])
        self.assertEqual(STATUS_OUT_OF_SERVICE, borne.status)
        self.assertIsNone(borne.session_id)

    def test_no_snapshot_changes_nothing(self):
        borne = SimulatedBorne("B001")
        self.assertIsNone(borne.reconcile(None))
        self.assertEqual(STATUS_AVAILABLE, borne.status)


if __name__ == "__main__":
    unittest.main()
