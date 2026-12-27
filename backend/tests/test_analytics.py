from __future__ import annotations

import unittest
from datetime import datetime, timedelta, timezone

from app.services.analytics import (
    PositionPoint,
    analyze_drive_positions,
    compute_battery_bar_powers,
    compute_category_breakdown,
    compute_charge_heater_segments,
    compute_elevation_stats,
    compute_slow_charge_reminder,
)


class TestAnalytics(unittest.TestCase):
    def test_regen_speed_bands_and_harsh_brake(self) -> None:
        t0 = datetime(2026, 12, 18, 9, 30, 0, tzinfo=timezone.utc)
        points = [
            PositionPoint(ts=t0, lat=31.23, lon=121.47, speed=10.0, power=5.0, elevation=10.0, battery_level=45),
            PositionPoint(ts=t0 + timedelta(seconds=2), lat=31.231, lon=121.471, speed=30.0, power=40.0, elevation=11.0, battery_level=45),
            PositionPoint(ts=t0 + timedelta(seconds=4), lat=31.232, lon=121.472, speed=60.0, power=80.0, elevation=12.0, battery_level=44),
            # Sharp brake: 60 -> 20 km/h in 2s = -5.56 m/s^2 (should trigger harsh brake #1)
            PositionPoint(ts=t0 + timedelta(seconds=6), lat=31.233, lon=121.473, speed=20.0, power=-36.0, elevation=12.0, battery_level=44),
            # Another sharp drop within 5s debounce -> should NOT double-count
            PositionPoint(ts=t0 + timedelta(seconds=8), lat=31.2335, lon=121.4735, speed=0.0, power=-20.0, elevation=12.0, battery_level=44),
            # Long 120s tunnel gap -> power regen MUST be skipped
            PositionPoint(ts=t0 + timedelta(seconds=128), lat=31.24, lon=121.48, speed=90.0, power=30.0, elevation=18.0, battery_level=43),
            PositionPoint(ts=t0 + timedelta(seconds=138), lat=31.245, lon=121.485, speed=90.0, power=-18.0, elevation=25.0, battery_level=43),
        ]

        res_no_price = analyze_drive_positions(
            points=points,
            distance_km=10.0,
            rated_range_used_km=12.0,
            efficiency_kwh_per_km=0.135,
            avg_price=None,
        )
        self.assertIsNone(res_no_price["drive_cost"])
        self.assertEqual(res_no_price["max_speed_kmh"], 90)
        self.assertEqual(res_no_price["max_power_kw"], 80)
        self.assertEqual(res_no_price["max_regen_kw"], 36)
        self.assertEqual(res_no_price["harsh_brake_count"], 1)
        # Regen counts 2s at 36kW (0.02 kWh); 120s tunnel gap after t=8s (-20kW) MUST be skipped!
        self.assertAlmostEqual(res_no_price["regen_kwh"], 0.02, places=3)

        sd = res_no_price["speed_distribution"]
        self.assertEqual(sd["s0_20"] + sd["s20_40"] + sd["s40_80"] + sd["s80_plus"], 100)

        res_with_price = analyze_drive_positions(
            points=points,
            distance_km=10.0,
            rated_range_used_km=12.0,
            efficiency_kwh_per_km=0.135,
            avg_price=0.60,
        )
        # 12 * 0.135 = 1.62 kWh * 0.60 = 0.972 -> 0.97
        self.assertEqual(res_with_price["energy_consumed_kwh"], 1.62)
        self.assertEqual(res_with_price["drive_cost"], 0.97)

    def test_elevation_smoothing_deadband(self) -> None:
        # +/- 0.5m GPS noise should produce 0 gain & 0 loss
        noisy_flat = [10.0, 10.4, 9.8, 10.3, 9.9, 10.2, 10.0]
        gain, loss, _, _ = compute_elevation_stats(noisy_flat, deadband_m=2.0)
        self.assertEqual(gain, 0)
        self.assertEqual(loss, 0)

        # Real hill up and down (wide enough crest so 5-point moving average preserves peak)
        hill = [10.0, 10.0, 12.0, 20.0, 35.0, 50.0, 50.0, 50.0, 35.0, 20.0, 12.0, 10.0, 10.0]
        gain_h, loss_h, min_h, max_h = compute_elevation_stats(hill, deadband_m=2.0)
        self.assertGreater(gain_h, 25)
        self.assertGreater(loss_h, 25)
        self.assertLessEqual(min_h, 12)
        self.assertGreaterEqual(max_h, 40)

    def test_charge_heater_segments(self) -> None:
        t0 = datetime(2026, 12, 20, 2, 0, 0, tzinfo=timezone.utc)
        t_end = t0 + timedelta(minutes=60)

        # Zero heating
        mins_zero, segs_zero = compute_charge_heater_segments(
            [(t0, False), (t0 + timedelta(minutes=30), False), (t_end, False)],
            t0,
            t_end,
        )
        self.assertEqual(mins_zero, 0.0)
        self.assertEqual(segs_zero, [])

        # Single continuous heated span (0 -> 30 min)
        samples_single = [
            (t0, True),
            (t0 + timedelta(minutes=10), True),
            (t0 + timedelta(minutes=20), True),
            (t0 + timedelta(minutes=30), False),
            (t_end, False),
        ]
        mins_s, segs_s = compute_charge_heater_segments(samples_single, t0, t_end)
        self.assertEqual(len(segs_s), 1)
        self.assertAlmostEqual(mins_s, 30.0, places=1)
        self.assertAlmostEqual(segs_s[0]["start_ratio"], 0.0, places=3)
        self.assertAlmostEqual(segs_s[0]["end_ratio"], 0.5, places=3)

        # Two split spans separated by an off period and a >max_gap_sec gap
        samples_split = [
            (t0, True),
            (t0 + timedelta(minutes=5), True),
            (t0 + timedelta(minutes=10), False),
            (t0 + timedelta(minutes=40), True),
            (t0 + timedelta(minutes=45), True),
            (t0 + timedelta(minutes=59), True),  # 14 min gap > 600s -> splits
        ]
        mins_sp, segs_sp = compute_charge_heater_segments(samples_split, t0, t_end, max_gap_sec=600.0)
        # Isolated trailing True after >600s gap has zero duration and is omitted; 2 real runs remain (10m + 5m)
        self.assertEqual(len(segs_sp), 2)
        self.assertAlmostEqual(mins_sp, 15.0, places=1)

    def test_battery_bar_powers_mapping_and_interpolation(self) -> None:
        # Charge from 10% to 90% with low -> peak -> taper power curve
        samples = [
            (10, 20.0),
            (30, 60.0),
            (50, 100.0),
            (70, 60.0),
            (90, 20.0),
        ]
        bars = compute_battery_bar_powers(samples, start_soc=10, end_soc=90, bar_count=32)
        self.assertEqual(len(bars), 32)
        # Outside charged range -> None
        self.assertIsNone(bars[0])
        self.assertIsNone(bars[1])
        self.assertIsNone(bars[30])
        self.assertIsNone(bars[31])
        # Middle bar (~50%) should be peak ~100 kW
        mid_bar = bars[16]
        self.assertIsNotNone(mid_bar)
        assert mid_bar is not None
        self.assertGreater(mid_bar, 85.0)
        # Interpolated bar between 10% and 30% (~20%, bar index 6) should be ~40 kW
        interp_bar = bars[6]
        self.assertIsNotNone(interp_bar)
        assert interp_bar is not None
        self.assertGreater(interp_bar, 25.0)
        self.assertLess(interp_bar, 55.0)

    def test_category_breakdown_normalization(self) -> None:
        self.assertEqual(compute_category_breakdown([]), [])

        rows = [
            ("travel", 1, 20.0),
            ("business", 2, 60.0),   # legacy key merges into commute
            ("personal", 1, 20.0),
            ("commute", 1, 20.0),
            ("unknown", 3, 50.0),
        ]
        res = compute_category_breakdown(rows)
        self.assertEqual([r["category"] for r in res], ["commute", "personal", "travel"])
        self.assertEqual([r["label"] for r in res], ["通勤", "个人", "旅游"])
        self.assertEqual(res[0]["trips"], 3)
        self.assertAlmostEqual(res[0]["distance_km"], 80.0, places=1)
        self.assertEqual(sum(r["pct"] for r in res), 100)
        self.assertEqual(res[0]["pct"], 67)

    def test_compute_slow_charge_reminder(self) -> None:
        now = datetime(2026, 12, 27, 12, 0, 0, tzinfo=timezone.utc)
        r_recent = compute_slow_charge_reminder(now - timedelta(days=10), now - timedelta(days=60), now, 30)
        self.assertFalse(r_recent["should_remind"])
        self.assertEqual(r_recent["days_since_last_ac"], 10)
        self.assertTrue(r_recent["has_ac_history"])

        r_old = compute_slow_charge_reminder(now - timedelta(days=36), now - timedelta(days=60), now, 30)
        self.assertTrue(r_old["should_remind"])
        self.assertEqual(r_old["days_since_last_ac"], 36)
        self.assertTrue(r_old["has_ac_history"])

        r_new = compute_slow_charge_reminder(None, now - timedelta(days=12), now, 30)
        self.assertFalse(r_new["should_remind"])
        self.assertIsNone(r_new["days_since_last_ac"])
        self.assertFalse(r_new["has_ac_history"])

        r_none = compute_slow_charge_reminder(None, now - timedelta(days=45), now, 30)
        self.assertTrue(r_none["should_remind"])
        self.assertIsNone(r_none["days_since_last_ac"])
        self.assertFalse(r_none["has_ac_history"])


if __name__ == "__main__":
    unittest.main()
