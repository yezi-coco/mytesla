"""Pure stdlib pricing & cost rules aligned with Final PRD v1.1 + TOU charging."""

from __future__ import annotations

import calendar
import math
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from typing import Any, Dict, List, Optional, Sequence, Tuple
from zoneinfo import ZoneInfo


DEFAULT_FREE_PARKING_MIN = 15.0


@dataclass(frozen=True)
class ParkingFeeRule:
    free_minutes: int = 0
    unit_minutes: int = 30
    rate_per_unit: float = 0.0
    fixed_fee: float = 0.0
    cap_fee: float = 0.0
    daily_fee: float = 0.0
    monthly_fee: float = 0.0


@dataclass(frozen=True)
class TariffSlot:
    start_min: int  # 0..1439 (local minutes since midnight)
    end_min: int  # 1..1440 (may be <= start_min if wrapping past midnight)
    energy_price: float
    service_fee: float = 0.0
    label: str = ""

    @property
    def unit_price(self) -> float:
        return max(0.0, float(self.energy_price) + float(self.service_fee))


def find_slot_unit_price(local_minute: int, slots: Sequence[TariffSlot]) -> Optional[float]:
    """Return merged unit price (energy + service fee) for a local minute-of-day (0..1439)."""
    if not slots:
        return None
    m = int(local_minute) % 1440
    for slot in slots:
        s = int(slot.start_min) % 1440
        e = int(slot.end_min)
        if e == 1440 and s <= m < 1440:
            return slot.unit_price
        e_mod = e % 1440
        if s < e_mod:
            if s <= m < e_mod:
                return slot.unit_price
        elif s > e_mod:
            # Wrap-around slot (e.g. 22:00 -> 08:00)
            if m >= s or m < e_mod:
                return slot.unit_price
        else:
            # Full-day slot (e.g. 00:00 -> 24:00)
            return slot.unit_price
    return slots[0].unit_price


def calculate_tou_charging_cost(
    samples: Sequence[Tuple[datetime, float]],
    total_energy_kwh: float,
    slots: Sequence[TariffSlot],
    tz: ZoneInfo,
    start_dt: Optional[datetime] = None,
    end_dt: Optional[datetime] = None,
) -> Optional[float]:
    """Compute time-of-use charging cost by integrating power slices across tariff slots.

    Each consecutive sample interval distributes weight proportional to max(power_kw, 0) * dt,
    normalized to `total_energy_kwh` so total energy matches TeslaMate's session meter exactly.
    Falls back to uniform 1-minute distribution between start_dt and end_dt if < 2 valid slices.
    """
    if not slots or total_energy_kwh <= 0:
        return None

    weighted_slices: List[Tuple[int, float]] = []
    ordered = sorted(samples, key=lambda x: x[0])
    for i in range(1, len(ordered)):
        t0, p0 = ordered[i - 1]
        t1, p1 = ordered[i]
        dt = (t1 - t0).total_seconds()
        if dt <= 0 or dt > 3600:
            continue
        avg_kw = max(0.0, (float(p0) + float(p1)) / 2.0)
        if avg_kw <= 0:
            continue
        mid_local = (t0 + timedelta(seconds=dt / 2.0)).astimezone(tz)
        local_min = mid_local.hour * 60 + mid_local.minute
        weighted_slices.append((local_min, avg_kw * dt))

    total_weight = sum(w for _, w in weighted_slices)
    if total_weight <= 0:
        # Fallback: uniform time distribution across [start_dt, end_dt]
        if start_dt is not None and end_dt is not None and end_dt > start_dt:
            cur = start_dt
            while cur < end_dt:
                nxt = min(end_dt, cur + timedelta(minutes=1))
                dt_min = (nxt - cur).total_seconds() / 60.0
                mid_local = (cur + timedelta(minutes=dt_min / 2.0)).astimezone(tz)
                weighted_slices.append((mid_local.hour * 60 + mid_local.minute, dt_min))
                cur = nxt
            total_weight = sum(w for _, w in weighted_slices)

    if total_weight <= 0:
        unit = find_slot_unit_price(0, slots)
        return round(float(total_energy_kwh) * float(unit), 2) if unit is not None else None

    cost = 0.0
    for local_min, weight in weighted_slices:
        unit = find_slot_unit_price(local_min, slots)
        if unit is None:
            continue
        slice_kwh = float(total_energy_kwh) * (weight / total_weight)
        cost += slice_kwh * unit
    return round(max(0.0, cost), 2)


def resolve_parking_fee_state(
    duration_min: float,
    is_ongoing: bool,
    fee_row: Optional[Dict[str, Any]],
    matched_fence: Optional[Dict[str, Any]],
    free_threshold_min: float = DEFAULT_FREE_PARKING_MIN,
    daily_already_charged: bool = False,
) -> Tuple[str, float, bool, Optional[int], Optional[str], Optional[float]]:
    """Resolve parking fee display status and amount.

    Returns (fee_status, fee_amount, is_manual, geofence_id, geofence_name, monthly_fee).
    fee_status in: 'manual' | 'monthly' | 'daily_charged' | 'daily_included' |
                   'geofence_ongoing' | 'geofence_settled' | 'free_short' | 'pending'.
    """
    fence_id = int(matched_fence["id"]) if matched_fence is not None else (
        int(fee_row["geofence_id"]) if (fee_row and fee_row.get("geofence_id") is not None) else None
    )
    fence_name = str(matched_fence["name"]) if matched_fence is not None else None
    monthly_fee = (
        round(float(matched_fence["monthly_fee"]), 2)
        if (matched_fence is not None and float(matched_fence.get("monthly_fee") or 0) > 0)
        else None
    )

    # 1. Explicit manual override wins
    if fee_row and bool(fee_row.get("is_manual")):
        return (
            "manual",
            round(float(fee_row.get("fee_amount") or 0.0), 2),
            True,
            fence_id,
            fence_name,
            monthly_fee,
        )

    # 2. Monthly-fee geofence (both ongoing and completed show '包月')
    if matched_fence is not None and monthly_fee is not None and monthly_fee > 0:
        amount = round(float(fee_row.get("fee_amount") or 0.0), 2) if fee_row else 0.0
        return ("monthly", amount, False, fence_id, fence_name, monthly_fee)

    # 2.5 Daily flat-fee geofence (natural day deduplication)
    if matched_fence is not None and float(matched_fence.get("daily_fee") or 0.0) > 0:
        daily_fee = round(float(matched_fence.get("daily_fee") or 0.0), 2)
        free_minutes = int(matched_fence.get("free_minutes") or 0)
        if not is_ongoing and duration_min <= free_minutes:
            return ("free_short", 0.0, False, fence_id, fence_name, None)
        if is_ongoing and free_minutes > 0 and duration_min < free_minutes:
            return ("geofence_ongoing", 0.0, False, fence_id, fence_name, None)
        if fee_row is not None:
            settled = round(float(fee_row.get("fee_amount") or 0.0), 2)
            if settled > 0:
                return ("daily_charged", settled, False, fence_id, fence_name, None)
            if daily_already_charged:
                return ("daily_included", 0.0, False, fence_id, fence_name, None)
            return ("free_short", 0.0, False, fence_id, fence_name, None)
        if daily_already_charged:
            return ("daily_included", 0.0, False, fence_id, fence_name, None)
        return ("daily_charged", daily_fee, False, fence_id, fence_name, None)

    # 3. Per-session geofence
    if matched_fence is not None:
        if is_ongoing:
            return ("geofence_ongoing", 0.0, False, fence_id, fence_name, None)
        if fee_row is not None:
            settled = round(float(fee_row.get("fee_amount") or 0.0), 2)
        else:
            rule = ParkingFeeRule(
                free_minutes=int(matched_fence.get("free_minutes") or 0),
                unit_minutes=int(matched_fence.get("unit_minutes") or 30),
                rate_per_unit=float(matched_fence.get("rate_per_unit") or 0.0),
                fixed_fee=float(matched_fence.get("fixed_fee") or 0.0),
                cap_fee=float(matched_fence.get("cap_fee") or 0.0),
                daily_fee=0.0,
                monthly_fee=0.0,
            )
            settled = calculate_parking_fee(duration_min, rule, is_first_in_month=False)
        return ("geofence_settled", settled, False, fence_id, fence_name, None)

    # 4. No geofence & no manual entry -> default 15min free rule
    if duration_min < free_threshold_min:
        return ("free_short", 0.0, False, None, None, None)
    return ("pending", 0.0, False, None, None, None)


def calculate_parking_fee(
    duration_min: float,
    rule: ParkingFeeRule,
    is_first_in_month: bool = True,
    is_first_in_day: bool = True,
) -> float:
    """Calculate parking fee strictly following the geofence rule.

    Priority:
    1. If monthly_fee > 0: charged once on the first parking of each local calendar month.
    2. Else if duration_min <= free_minutes: free (0.00).
    3. Else if daily_fee > 0: charged once on the first valid parking of each local calendar day.
    4. Else: ceil(full_duration_min / unit_minutes) * rate_per_unit + fixed_fee,
       capped at cap_fee if cap_fee > 0.
    """
    if rule.monthly_fee > 0:
        return round(float(rule.monthly_fee), 2) if is_first_in_month else 0.0

    if duration_min <= max(0, rule.free_minutes):
        return 0.0

    if rule.daily_fee > 0:
        return round(float(rule.daily_fee), 2) if is_first_in_day else 0.0

    unit = max(1, int(rule.unit_minutes))
    periods = math.ceil(duration_min / unit)
    fee = float(rule.fixed_fee) + periods * float(rule.rate_per_unit)
    if rule.cap_fee > 0:
        fee = min(fee, float(rule.cap_fee))
    return round(max(0.0, fee), 2)


def compute_prorated_monthly_parking_fee(
    monthly_fees: Sequence[float],
    window_start_utc: Optional[datetime],
    window_end_utc: Optional[datetime],
    first_data_utc: Optional[datetime],
    now_utc: datetime,
    tz: ZoneInfo,
) -> float:
    """Prorate monthly geofence fees over effective covered calendar days.

    Effective range is [max(window_start, first_data_date), min(window_end, today)] in local tz,
    each month prorated by covered_days / days_in_month.
    """
    active_monthly_total = sum(float(f) for f in monthly_fees if f and float(f) > 0)
    if active_monthly_total <= 0 or first_data_utc is None:
        return 0.0
    first_day = first_data_utc.astimezone(tz).date()
    now_day = now_utc.astimezone(tz).date()
    start_day = max(window_start_utc.astimezone(tz).date(), first_day) if window_start_utc is not None else first_day
    end_day = min(window_end_utc.astimezone(tz).date(), now_day) if window_end_utc is not None else now_day
    if end_day < start_day:
        return 0.0

    total = 0.0
    cur_y, cur_m = start_day.year, start_day.month
    while (cur_y, cur_m) <= (end_day.year, end_day.month):
        days_in_month = calendar.monthrange(cur_y, cur_m)[1]
        m_start = max(start_day, date(cur_y, cur_m, 1))
        m_end = min(end_day, date(cur_y, cur_m, days_in_month))
        covered_days = (m_end - m_start).days + 1
        total += active_monthly_total * (covered_days / float(days_in_month))
        if cur_m == 12:
            cur_y += 1
            cur_m = 1
        else:
            cur_m += 1
    return round(total, 2)


def compute_weighted_avg_price(
    total_cost: Optional[float],
    total_energy_used: Optional[float],
) -> Optional[float]:
    """Compute global weighted electricity price (CNY/kWh) from logged charging costs.

    Returns None when no valid charging cost/energy exists (no default price rule).
    """
    if total_cost is None or total_energy_used is None:
        return None
    if total_energy_used <= 0 or total_cost < 0:
        return None
    return round(float(total_cost) / float(total_energy_used), 4)


def compute_estimated_vehicle_cost(
    drive_energy_kwh: float,
    avg_price: Optional[float],
    parking_fee_total: Optional[float],
) -> Optional[float]:
    """Compute estimated total vehicle cost.

    Audit #11 boundary:
    - Include drive energy cost only when avg_price is available.
    - Include parking fee whenever parking_fee_total is recorded (> 0).
    - Return None ONLY when neither component is available/positive.
    """
    has_energy_cost = avg_price is not None and drive_energy_kwh >= 0
    has_parking_cost = parking_fee_total is not None and parking_fee_total > 0

    if not has_energy_cost and not has_parking_cost:
        return None

    total = 0.0
    if has_energy_cost:
        total += float(drive_energy_kwh) * float(avg_price)  # type: ignore[arg-type]
    if has_parking_cost:
        total += float(parking_fee_total)  # type: ignore[arg-type]
    return round(total, 2)


def compute_calibrated_efficiency(
    total_energy_added_kwh: Optional[float],
    total_range_added_km: Optional[float],
    car_efficiency: Optional[float],
    default_efficiency: float,
) -> tuple[float, str]:
    """Return full-precision (kwh_per_km, 'calibrated' | 'default').

    Prefers exact accumulated ratio from completed charging sessions (>=5 kWh, >=20 km)
    over TeslaMate's 2-decimal rounded cars.efficiency (e.g. 0.13833... vs 0.14).
    """
    if (
        total_energy_added_kwh is not None
        and total_range_added_km is not None
        and total_energy_added_kwh >= 5.0
        and total_range_added_km >= 20.0
    ):
        ratio = float(total_energy_added_kwh) / float(total_range_added_km)
        if 0.08 <= ratio <= 0.35:
            return ratio, "calibrated"
    if car_efficiency is not None and float(car_efficiency) > 0:
        return float(car_efficiency), "calibrated"
    return float(default_efficiency), "default"
