from __future__ import annotations

from datetime import datetime, timezone
import unittest
from zoneinfo import ZoneInfo

from app.services.pricing import (
    ParkingFeeRule,
    TariffSlot,
    calculate_parking_fee,
    calculate_tou_charging_cost,
    compute_estimated_vehicle_cost,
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


if __name__ == "__main__":
    unittest.main()
