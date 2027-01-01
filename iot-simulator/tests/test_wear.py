"""Hardware wear: drifting readings, more breakdowns, reset by servicing."""

import random
import statistics
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from simulator import (  # noqa: E402
    CRITICAL_WEAR,
    FAULT_CHANCE,
    STATUS_AVAILABLE,
    STATUS_CHARGING,
    STATUS_OUT_OF_SERVICE,
    SimulatedBorne,
)

START = datetime(2026, 12, 30, 12, 0, tzinfo=timezone.utc)


def charging(wear=0.0, **fields):
    return SimulatedBorne(
        "B004", status=STATUS_CHARGING, session_id="S-1", wear=wear, randomizer=random.Random(5), **fields
    )


def readings(borne, count=300):
    return [borne.telemetry() for _ in range(count)]


class AgingTests(unittest.TestCase):
    def test_charging_point_wears_at_its_rate(self):
        borne = charging(wear_per_minute=0.08, last_aged_at=START)
        borne.age(START + timedelta(minutes=5))
        self.assertAlmostEqual(0.40, borne.wear, places=3)

    def test_idle_point_wears_slower_and_broken_point_not_at_all(self):
        idle = SimulatedBorne("B004", wear_per_minute=0.08, last_aged_at=START)
        idle.age(START + timedelta(minutes=5))
        self.assertAlmostEqual(0.08, idle.wear, places=3)

        broken = SimulatedBorne("B004", status=STATUS_OUT_OF_SERVICE, wear_per_minute=0.08, last_aged_at=START)
        broken.age(START + timedelta(minutes=5))
        self.assertEqual(0.0, broken.wear)

    def test_wear_stops_at_one(self):
        borne = charging(wear=0.95, wear_per_minute=0.08, last_aged_at=START)
        borne.age(START + timedelta(hours=1))
        self.assertEqual(1.0, borne.wear)


class ReadingTests(unittest.TestCase):
    def test_worn_point_runs_hotter_with_unstable_voltage(self):
        healthy, worn = readings(charging(0.0)), readings(charging(0.8))
        self.assertLess(statistics.mean(r["temperature"] for r in healthy), 36)
        self.assertGreater(statistics.mean(r["temperature"] for r in worn), 50)
        self.assertLess(statistics.mean(abs(r["voltage"] - 230) for r in healthy), 4)
        self.assertGreater(statistics.mean(abs(r["voltage"] - 230) for r in worn), 12)

    def test_readings_stay_contract_valid(self):
        for reading in readings(charging(1.0)):
            self.assertGreaterEqual(reading["current"], 0)
            self.assertIn("energy", reading)


class BreakdownTests(unittest.TestCase):
    def test_breakdowns_become_likely_only_past_critical_wear(self):
        self.assertEqual(FAULT_CHANCE, SimulatedBorne("B004", wear=CRITICAL_WEAR).fault_chance())
        self.assertGreater(SimulatedBorne("B004", wear=1.0).fault_chance(), 0.05)


class ServicingTests(unittest.TestCase):
    @staticmethod
    def snapshot(status, maintained_at=None):
        return {
            "status": status,
            "status_at": "2026-12-30T11:00:00.000+0000",
            "session": None,
            "maintained_at": maintained_at,
        }

    def test_closing_a_case_resets_wear(self):
        borne = SimulatedBorne("B004", wear=0.7, changed_at=START)
        borne.reconcile(self.snapshot(STATUS_AVAILABLE, "2026-12-30T10:00:00.000+0000"))
        borne.wear = 0.7
        borne.reconcile(self.snapshot(STATUS_AVAILABLE, "2026-12-30T12:05:00.000+0000"))
        self.assertEqual(0.0, borne.wear)

    def test_same_maintenance_is_applied_once(self):
        borne = SimulatedBorne("B004", changed_at=START)
        borne.reconcile(self.snapshot(STATUS_AVAILABLE, "2026-12-30T12:05:00.000+0000"))
        borne.wear = 0.5
        borne.reconcile(self.snapshot(STATUS_AVAILABLE, "2026-12-30T12:05:00.000+0000"))
        self.assertEqual(0.5, borne.wear)

    def test_repair_after_breakdown_resets_wear(self):
        borne = SimulatedBorne("B004", status=STATUS_OUT_OF_SERVICE, wear=0.9, changed_at=START)
        borne.reconcile({
            "status": STATUS_AVAILABLE,
            "status_at": "2026-12-30T12:10:00.000+0000",
            "session": None,
        })
        self.assertEqual(STATUS_AVAILABLE, borne.status)
        self.assertEqual(0.0, borne.wear)


if __name__ == "__main__":
    unittest.main()
