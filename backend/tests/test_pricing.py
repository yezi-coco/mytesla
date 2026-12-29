from __future__ import annotations

from datetime import datetime, timezone
import unittest
from zoneinfo import ZoneInfo

from app.services.pricing import (
    ParkingFeeRule,
    TariffSlot,
    calculate_parking_fee,
    calculate_tou_charging_cost,
    compute_calibrated_efficiency,
    compute_estimated_vehicle_cost,
    compute_prorated_monthly_parking_fee,
    compute_weighted_avg_price,
    resolve_parking_fee_state,
)


class TestPricing(unittest.TestCase):
    def test_free_duration_boundary(self) -> None:
        rule = ParkingFeeRule(free_minutes=15, unit_minutes=30, rate_per_unit=2.5)
        self.assertEqual(calculate_parking_fee(0, rule), 0.0)
        self.assertEqual(calculate_parking_fee(15, rule), 0.0)
        # 16 min exceeds 15 min free window -> full duration ceil(16/30)=1 period
        self.assertEqual(calculate_parking_fee(16, rule), 2.5)

    def test_ceiling_rounding_2h15m(self) -> None:
        rule = ParkingFeeRule(free_minutes=15, unit_minutes=30, rate_per_unit=2.5, cap_fee=30.0)
        # 135 / 30 = 4.5 -> ceil = 5 * 2.5 = 12.50
        self.assertEqual(calculate_parking_fee(135, rule), 12.50)

    def test_fixed_fee_and_cap(self) -> None:
        capped = ParkingFeeRule(free_minutes=0, unit_minutes=30, rate_per_unit=5.0, fixed_fee=5.0, cap_fee=30.0)
        self.assertEqual(calculate_parking_fee(300, capped), 30.0)

        uncapped = ParkingFeeRule(free_minutes=0, unit_minutes=30, rate_per_unit=5.0, fixed_fee=5.0, cap_fee=0.0)
        # 10 * 5 + 5 = 55
        self.assertEqual(calculate_parking_fee(300, uncapped), 55.0)

    def test_monthly_fee_first_stop_only(self) -> None:
        rule = ParkingFeeRule(monthly_fee=300.0, rate_per_unit=5.0)
        self.assertEqual(calculate_parking_fee(480, rule, is_first_in_month=True), 300.0)
        self.assertEqual(calculate_parking_fee(480, rule, is_first_in_month=False), 0.0)

    def test_weighted_avg_price(self) -> None:
        self.assertIsNone(compute_weighted_avg_price(None, 40.0))
        self.assertIsNone(compute_weighted_avg_price(20.0, 0.0))
        self.assertIsNone(compute_weighted_avg_price(20.0, None))
        self.assertEqual(compute_weighted_avg_price(25.56, 45.2), 0.5655)

    def test_estimated_vehicle_cost_boundary(self) -> None:
        # Both empty -> None
        self.assertIsNone(compute_estimated_vehicle_cost(5.1, None, None))
        self.assertIsNone(compute_estimated_vehicle_cost(5.1, None, 0.0))
        # Parking fee only (no charging record yet) -> returns parking fee
        self.assertEqual(compute_estimated_vehicle_cost(5.1, None, 30.0), 30.0)
        # Both present -> sum
        self.assertEqual(compute_estimated_vehicle_cost(10.0, 0.60, 15.0), 21.0)

    def test_tou_charging_cost_cross_slot(self) -> None:
        tz = ZoneInfo("Asia/Shanghai")
        slots = [
            TariffSlot(start_min=0, end_min=480, energy_price=0.30, service_fee=0.10, label="谷"),  # 0.40
            TariffSlot(start_min=480, end_min=1320, energy_price=0.80, service_fee=0.20, label="峰"),  # 1.00
            TariffSlot(start_min=1320, end_min=1440, energy_price=0.30, service_fee=0.10, label="谷"),  # 0.40
        ]
        # Charge from 07:30 to 08:30 local (07:30-08:00 valley @0.40, 08:00-08:30 peak @1.00) at constant 10 kW
        t0 = datetime(2026, 12, 20, 7, 30, tzinfo=tz).astimezone(timezone.utc)
        t1 = datetime(2026, 12, 20, 8, 0, tzinfo=tz).astimezone(timezone.utc)
        t2 = datetime(2026, 12, 20, 8, 30, tzinfo=tz).astimezone(timezone.utc)
        cost = calculate_tou_charging_cost(
            samples=[(t0, 10.0), (t1, 10.0), (t2, 10.0)],
            total_energy_kwh=10.0,
            slots=slots,
            tz=tz,
            start_dt=t0,
            end_dt=t2,
        )
        # 5 kWh * 0.40 + 5 kWh * 1.00 = 7.00
        self.assertEqual(cost, 7.00)

    def test_tou_charging_cost_uniform_fallback(self) -> None:
        tz = ZoneInfo("Asia/Shanghai")
        slots = [
            TariffSlot(start_min=0, end_min=480, energy_price=0.30, service_fee=0.0, label="谷"),
            TariffSlot(start_min=480, end_min=1440, energy_price=0.90, service_fee=0.0, label="峰"),
        ]
        t0 = datetime(2026, 12, 20, 7, 30, tzinfo=tz).astimezone(timezone.utc)
        t1 = datetime(2026, 12, 20, 8, 30, tzinfo=tz).astimezone(timezone.utc)
        cost = calculate_tou_charging_cost([], 20.0, slots, tz, start_dt=t0, end_dt=t1)
        # 10 kWh * 0.30 + 10 kWh * 0.90 = 12.00
        self.assertEqual(cost, 12.00)

    def test_resolve_parking_fee_states(self) -> None:
        monthly_fence = {"id": 1, "name": "家", "monthly_fee": 300.0}
        hourly_fence = {"id": 2, "name": "公司", "monthly_fee": 0.0, "free_minutes": 15, "unit_minutes": 60, "rate_per_unit": 5.0}

        # Manual override wins over everything
        self.assertEqual(resolve_parking_fee_state(120, False, {"is_manual": True, "fee_amount": 8.0}, monthly_fence)[0], "manual")
        # Monthly ongoing & completed both return 'monthly'
        self.assertEqual(resolve_parking_fee_state(120, True, None, monthly_fence)[0], "monthly")
        self.assertEqual(resolve_parking_fee_state(120, False, {"is_manual": False, "fee_amount": 0.0}, monthly_fence)[0], "monthly")
        # Non-monthly geofence
        self.assertEqual(resolve_parking_fee_state(30, True, None, hourly_fence)[0], "geofence_ongoing")
        st, amt, *_ = resolve_parking_fee_state(65, False, None, hourly_fence)
        self.assertEqual((st, amt), ("geofence_settled", 10.0))
        # No geofence -> 15 min threshold
        self.assertEqual(resolve_parking_fee_state(10, False, None, None)[0], "free_short")
        self.assertEqual(resolve_parking_fee_state(15, False, None, None)[0], "pending")
        self.assertEqual(resolve_parking_fee_state(120, True, None, None)[0], "pending")

    def test_daily_fee_first_stop_and_free_minutes(self) -> None:
        rule = ParkingFeeRule(free_minutes=15, daily_fee=15.0)
        # Short stop within free minutes does not trigger daily fee
        self.assertEqual(calculate_parking_fee(10, rule, is_first_in_day=True), 0.0)
        # First valid stop of the day charges 15.00
        self.assertEqual(calculate_parking_fee(20, rule, is_first_in_day=True), 15.0)
        # Subsequent stops on the same natural day charge 0.00
        self.assertEqual(calculate_parking_fee(180, rule, is_first_in_day=False), 0.0)

        strict_rule = ParkingFeeRule(free_minutes=0, daily_fee=15.0)
        self.assertEqual(calculate_parking_fee(1, strict_rule, is_first_in_day=True), 15.0)

    def test_resolve_parking_fee_daily_states(self) -> None:
        work_fence = {"id": 2, "name": "公司", "monthly_fee": 0.0, "daily_fee": 15.0, "free_minutes": 15}
        self.assertEqual(resolve_parking_fee_state(10, False, None, work_fence)[0], "free_short")
        self.assertEqual(resolve_parking_fee_state(5, True, None, work_fence)[0], "geofence_ongoing")
        st1, amt1, *_ = resolve_parking_fee_state(60, False, None, work_fence, daily_already_charged=False)
        self.assertEqual((st1, amt1), ("daily_charged", 15.0))
        st2, amt2, *_ = resolve_parking_fee_state(60, False, None, work_fence, daily_already_charged=True)
        self.assertEqual((st2, amt2), ("daily_included", 0.0))
        st3, amt3, *_ = resolve_parking_fee_state(
            60, False, {"is_manual": False, "fee_amount": 0.0}, work_fence, daily_already_charged=True
        )
        self.assertEqual((st3, amt3), ("daily_included", 0.0))

    def test_prorated_monthly_parking_fee(self) -> None:
        tz = ZoneInfo("Asia/Shanghai")
        first_data = datetime(2026, 12, 20, 10, 0, tzinfo=tz).astimezone(timezone.utc)
        now = datetime(2026, 12, 27, 10, 0, tzinfo=tz).astimezone(timezone.utc)
        win_start = datetime(2026, 11, 28, 0, 0, tzinfo=tz).astimezone(timezone.utc)
        # 8 covered days out of 31 in Dec 2026 (Dec 20..27)
        self.assertEqual(
            compute_prorated_monthly_parking_fee([200.0], win_start, now, first_data, now, tz),
            round(200.0 * 8 / 31.0, 2),
        )
        # Single day (today)
        today_start = datetime(2026, 12, 27, 0, 0, tzinfo=tz).astimezone(timezone.utc)
        self.assertEqual(
            compute_prorated_monthly_parking_fee([200.0], today_start, now, first_data, now, tz),
            round(200.0 / 31.0, 2),
        )
        # Cross-month (Dec 20..Jan 5 -> 12/31 + 5/31)
        jan_now = datetime(2027, 1, 5, 10, 0, tzinfo=tz).astimezone(timezone.utc)
        self.assertEqual(
            compute_prorated_monthly_parking_fee([310.0], first_data, jan_now, first_data, jan_now, tz),
            170.0,
        )
        # Window ends before first data
        early_end = datetime(2026, 12, 19, 23, 59, tzinfo=tz).astimezone(timezone.utc)
        self.assertEqual(
            compute_prorated_monthly_parking_fee([200.0], win_start, early_end, first_data, now, tz),
            0.0,
        )

    def test_calibrated_efficiency_exact_precision(self) -> None:
        # Exact ratio preferred over TeslaMate's rounded 0.14
        val, src = compute_calibrated_efficiency(113.50, 820.50, 0.14, 0.135)
        self.assertEqual(src, "calibrated")
        self.assertAlmostEqual(val, 113.50 / 820.50, places=8)
        self.assertNotAlmostEqual(val, 0.14, places=3)

        # Insufficient charging sample falls back to cars.efficiency
        val2, src2 = compute_calibrated_efficiency(3.0, 22.0, 0.14, 0.135)
        self.assertEqual((val2, src2), (0.14, "calibrated"))

        # Out-of-bounds ratio falls back to default when car_efficiency missing
        val3, src3 = compute_calibrated_efficiency(50.0, 50.0, None, 0.135)
        self.assertEqual((val3, src3), (0.135, "default"))


if __name__ == "__main__":
    unittest.main()
