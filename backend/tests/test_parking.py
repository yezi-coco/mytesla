from __future__ import annotations

import unittest
from datetime import datetime, timedelta, timezone

from app.services.analytics import PositionPoint
from app.services.parking import (
    ActivityWindow,
    StateSlice,
    build_sleep_gantt,
    compute_climate_minutes,
    derive_parking_windows,
    make_parking_key,
)
from app.services.repository import to_utc_aware, to_utc_naive


class TestParking(unittest.TestCase):
    def test_derive_parking_windows_and_ongoing(self) -> None:
        t0 = datetime(2026, 12, 18, 0, 0, 0, tzinfo=timezone.utc)
        activities = [
            ActivityWindow(
                kind="drive",
                activity_id=1,
                start_date=t0,
                end_date=t0 + timedelta(minutes=60),
                end_lat=31.23,
                end_lon=121.47,
                end_battery_level=50,
                end_rated_range_km=200.0,
            ),
            # 1-minute micro gap -> should be ignored
            ActivityWindow(
                kind="charge",
                activity_id=2,
                start_date=t0 + timedelta(minutes=61),
                end_date=t0 + timedelta(minutes=120),
                end_lat=31.23,
                end_lon=121.47,
                end_battery_level=90,
                end_rated_range_km=380.0,
            ),
            # 3-hour parking gap -> should be derived
            ActivityWindow(
                kind="drive",
                activity_id=3,
                start_date=t0 + timedelta(minutes=300),
                end_date=t0 + timedelta(minutes=350),
                start_battery_level=89,
                start_rated_range_km=376.0,
                end_battery_level=80,
                end_rated_range_km=340.0,
            ),
        ]
        now = t0 + timedelta(minutes=470)  # 2h ongoing parking after drive 3
        windows = derive_parking_windows(car_id=1, activities=activities, now=now, min_duration_min=3)
        self.assertEqual(len(windows), 2)
        self.assertFalse(windows[0].is_ongoing)
        self.assertEqual(windows[0].duration_min, 180.0)
        self.assertEqual(windows[0].start_battery_level, 90)
        self.assertEqual(windows[0].end_battery_level, 89)
        self.assertTrue(windows[1].is_ongoing)
        self.assertEqual(windows[1].duration_min, 120.0)

    def test_sleep_gantt_metrics(self) -> None:
        start = datetime(2026, 12, 18, 0, 42, 0, tzinfo=timezone.utc)
        end = start + timedelta(minutes=528)  # 8h48m
        states = [
            StateSlice("online", start, start + timedelta(minutes=8)),
            StateSlice("offline", start + timedelta(minutes=8), start + timedelta(minutes=248)),
            StateSlice("online", start + timedelta(minutes=248), start + timedelta(minutes=258)),
            StateSlice("offline", start + timedelta(minutes=258), start + timedelta(minutes=403)),
            StateSlice("online", start + timedelta(minutes=403), start + timedelta(minutes=413)),
            StateSlice("asleep", start + timedelta(minutes=413), end - timedelta(minutes=14)),
            StateSlice("online", end - timedelta(minutes=14), end),
        ]
        gantt = build_sleep_gantt(start, end, states)
        self.assertEqual(gantt["time_to_sleep_min"], 8)
        self.assertEqual(gantt["wake_count"], 3)
        self.assertEqual(gantt["wake_pattern"], "周期性")
        self.assertGreaterEqual(gantt["sleep_rate_pct"], 90)
        self.assertGreaterEqual(gantt["offline_rate_pct"], 70)
        self.assertGreater(len(gantt["segments"]), 0)

    def test_compute_climate_minutes(self) -> None:
        t0 = datetime(2026, 12, 18, 8, 0, 0, tzinfo=timezone.utc)
        positions = [
            PositionPoint(ts=t0, is_climate_on=True),
            PositionPoint(ts=t0 + timedelta(minutes=5), is_climate_on=True),
            PositionPoint(ts=t0 + timedelta(minutes=10), is_climate_on=True),
            PositionPoint(ts=t0 + timedelta(minutes=15), is_climate_on=False),
            # 10-minute gap (> 300s) capped / ignored
            PositionPoint(ts=t0 + timedelta(minutes=25), is_climate_on=True),
            PositionPoint(ts=t0 + timedelta(minutes=28), is_climate_on=False),
        ]
        self.assertEqual(compute_climate_minutes(positions), 18)

    def test_utc_timestamp_normalization_and_parking_key(self) -> None:
        naive_utc = datetime(2026, 12, 20, 4, 7, 12)
        aware_utc = datetime(2026, 12, 20, 4, 7, 12, tzinfo=timezone.utc)
        self.assertEqual(to_utc_aware(naive_utc), aware_utc)
        self.assertEqual(to_utc_naive(aware_utc), naive_utc)
        self.assertIsNone(to_utc_aware(None))
        self.assertIsNone(to_utc_naive(None))
        self.assertEqual(make_parking_key(1, naive_utc), make_parking_key(1, aware_utc))


if __name__ == "__main__":
    unittest.main()
