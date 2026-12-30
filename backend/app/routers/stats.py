from __future__ import annotations

from datetime import datetime, timezone
from typing import Any, Dict, List, Literal, Optional

from fastapi import APIRouter, Depends, Query

from app.auth import verify_bearer_token
from app.config import settings
from app.db import db
from app.services.analytics import compute_category_breakdown
from app.services.parking import derive_parking_windows
from app.services.pricing import (
    compute_estimated_vehicle_cost,
    compute_prorated_monthly_parking_fee,
    compute_weighted_avg_price,
)
from app.services.repository import (
    get_car_efficiency,
    get_global_avg_price_raw,
    load_activity_windows,
    local_tz,
    parse_period_bounds,
    resolve_car_id,
    sync_untagged_drives,
    to_utc_aware,
    to_utc_naive,
)

router = APIRouter(tags=["stats"], dependencies=[Depends(verify_bearer_token)])


@router.get("/stats/summary")
async def get_stats_summary(
    car_id: Optional[int] = Query(default=None),
    period: str = Query(default="30d"),
    start_date: Optional[str] = Query(default=None),
    end_date: Optional[str] = Query(default=None),
) -> Dict[str, Any]:
    cid = await resolve_car_id(db.pool, car_id)
    eff, _ = await get_car_efficiency(db.pool, cid)
    s_dt, e_dt = parse_period_bounds(period, start_date, end_date)
    raw_global_avg_price = await get_global_avg_price_raw(db.pool, cid)

    d_params: List[Any] = [cid]
    d_where = ["d.car_id = $1", "d.end_date IS NOT NULL"]
    if s_dt is not None:
        d_params.append(to_utc_naive(s_dt))
        d_where.append(f"d.start_date >= ${len(d_params)}")
    if e_dt is not None:
        d_params.append(to_utc_naive(e_dt))
        d_where.append(f"d.start_date <= ${len(d_params)}")

    d_row = await db.pool.fetchrow(
        f"""
        SELECT
            COUNT(*) AS trip_count,
            COALESCE(SUM(d.distance), 0) AS total_distance_km,
            COALESCE(SUM(d.duration_min), 0) AS total_duration_min,
            COALESCE(SUM(GREATEST(0, COALESCE(d.start_rated_range_km, d.start_ideal_range_km) - COALESCE(d.end_rated_range_km, d.end_ideal_range_km))), 0) AS total_range_used_km,
            MAX(d.speed_max) AS max_speed_kmh
        FROM drives d
        WHERE {' AND '.join(d_where)}
        """,
        *d_params,
    )

    trip_count = int(d_row["trip_count"] or 0)
    total_dist = float(d_row["total_distance_km"] or 0.0)
    total_dur_min = float(d_row["total_duration_min"] or 0.0)
    total_range_used = float(d_row["total_range_used_km"] or 0.0)
    total_energy_kwh = total_range_used * eff

    avg_eff_wh_km = int(round(total_energy_kwh * 1000.0 / total_dist)) if (total_dist > 0 and total_energy_kwh > 0) else None
    avg_eff_kwh_100km = round(total_energy_kwh * 100.0 / total_dist, 1) if (total_dist > 0 and total_energy_kwh > 0) else None
    range_achievement_pct = int(round(total_dist / total_range_used * 100.0)) if total_range_used > 0 else None
    avg_speed_kmh = round(total_dist / (total_dur_min / 60.0), 1) if total_dur_min > 0 else None
    max_speed_kmh = int(round(float(d_row["max_speed_kmh"]))) if d_row["max_speed_kmh"] is not None else None
    avg_trip_distance_km = round(total_dist / trip_count, 1) if trip_count > 0 else None

    # Compute total regenerative energy via a single PostgreSQL window-function query (replaces N+1 loop)
    regen_total_kwh = float(
        await db.pool.fetchval(
            f"""
            WITH pts AS (
                SELECT
                    p.drive_id,
                    p.power,
                    EXTRACT(EPOCH FROM (LEAD(p.date) OVER (PARTITION BY p.drive_id ORDER BY p.date) - p.date)) AS dt
                FROM positions p
                JOIN drives d ON d.id = p.drive_id
                WHERE {' AND '.join(d_where)}
            )
            SELECT COALESCE(SUM(ABS(power) * dt / 3600.0), 0) AS regen_kwh
            FROM pts
            WHERE power < 0 AND dt > 0 AND dt <= 60
            """,
            *d_params,
        )
        or 0.0
    )
    regen_per_100 = round(regen_total_kwh / total_dist * 100.0, 1) if total_dist > 0 else 0.0

    # Tagged trip category breakdown (commute / personal / travel)
    await sync_untagged_drives(db.pool)
    cat_rows = await db.pool.fetch(
        f"""
        SELECT
            t.category,
            COUNT(*) AS trips,
            COALESCE(SUM(d.distance), 0) AS distance_km
        FROM drives d
        JOIN app_drive_tags t ON t.drive_id = d.id
        WHERE {' AND '.join(d_where)} AND t.category IS NOT NULL
        GROUP BY t.category
        """,
        *d_params,
    )
    category_breakdown = compute_category_breakdown(
        [(str(r["category"]), int(r["trips"] or 0), float(r["distance_km"] or 0.0)) for r in cat_rows]
    )

    # Parking loss & fees in period
    now = datetime.now(timezone.utc)
    activities = await load_activity_windows(db.pool, cid, s_dt, e_dt)
    parkings = derive_parking_windows(
        car_id=cid,
        activities=activities,
        now=now,
        min_duration_min=settings.min_parking_minutes,
        include_ongoing=False,
    )
    if s_dt is not None:
        parkings = [p for p in parkings if p.start_date >= s_dt]
    if e_dt is not None:
        parkings = [p for p in parkings if p.start_date <= e_dt]

    park_loss_km = 0.0
    park_total_hours = 0.0
    for p in parkings:
        park_total_hours += p.duration_min / 60.0
        if p.start_rated_range_km is not None and p.end_rated_range_km is not None:
            park_loss_km += max(0.0, p.start_rated_range_km - p.end_rated_range_km)
    daily_park_loss_km = round(park_loss_km / (park_total_hours / 24.0), 1) if park_total_hours >= 12.0 else None

    # First data timestamp for prorating monthly parking fees accurately (prevents day-1 spikes)
    first_drive_dt = to_utc_aware(
        await db.pool.fetchval("SELECT MIN(start_date) FROM drives WHERE car_id = $1", cid)
    )
    first_charge_dt = to_utc_aware(
        await db.pool.fetchval("SELECT MIN(start_date) FROM charging_processes WHERE car_id = $1", cid)
    )
    first_data_candidates = [dt for dt in (first_drive_dt, first_charge_dt) if dt is not None]
    first_data_dt = min(first_data_candidates) if first_data_candidates else None

    monthly_rows = await db.pool.fetch(
        "SELECT monthly_fee FROM app_parking_geofences WHERE monthly_fee > 0"
    )
    prorated_monthly_fee = compute_prorated_monthly_parking_fee(
        [float(r["monthly_fee"]) for r in monthly_rows],
        window_start_utc=s_dt,
        window_end_utc=e_dt,
        first_data_utc=first_data_dt,
        now_utc=now,
        tz=local_tz(),
    )

    pf_params: List[Any] = [cid]
    pf_where = ["pr.car_id = $1"]
    if s_dt is not None:
        pf_params.append(to_utc_aware(s_dt))
        pf_where.append(f"pr.start_date >= ${len(pf_params)}")
    if e_dt is not None:
        pf_params.append(to_utc_aware(e_dt))
        pf_where.append(f"pr.start_date <= ${len(pf_params)}")
    non_monthly_park_fee_sum = await db.pool.fetchval(
        f"""
        SELECT SUM(pr.fee_amount)
        FROM app_parking_records pr
        LEFT JOIN app_parking_geofences g ON g.id = pr.geofence_id
        WHERE {' AND '.join(pf_where)}
          AND (pr.is_manual = TRUE OR g.id IS NULL OR COALESCE(g.monthly_fee, 0) <= 0)
        """,
        *pf_params,
    )
    cpf_params: List[Any] = [cid]
    cpf_where = ["c.car_id = $1"]
    if s_dt is not None:
        cpf_params.append(to_utc_naive(s_dt))
        cpf_where.append(f"c.start_date >= ${len(cpf_params)}")
    if e_dt is not None:
        cpf_params.append(to_utc_naive(e_dt))
        cpf_where.append(f"c.start_date <= ${len(cpf_params)}")
    charge_park_fee_sum = await db.pool.fetchval(
        f"""
        SELECT SUM(ce.parking_fee)
        FROM app_charge_extras ce
        JOIN charging_processes c ON c.id = ce.charge_id
        WHERE {' AND '.join(cpf_where)}
        """,
        *cpf_params,
    )
    combined_park_fee = (
        prorated_monthly_fee
        + float(non_monthly_park_fee_sum or 0.0)
        + float(charge_park_fee_sum or 0.0)
    )
    parking_fee_total = round(combined_park_fee, 2) if combined_park_fee > 0 else None

    # Charging stats in period
    c_params: List[Any] = [cid]
    c_where = ["cp.car_id = $1"]
    if s_dt is not None:
        c_params.append(to_utc_naive(s_dt))
        c_where.append(f"cp.start_date >= ${len(c_params)}")
    if e_dt is not None:
        c_params.append(to_utc_naive(e_dt))
        c_where.append(f"cp.start_date <= ${len(c_params)}")
    c_row = await db.pool.fetchrow(
        f"""
        SELECT
            COUNT(*) AS charge_count,
            SUM(cp.charge_energy_added) AS energy_added,
            SUM(cp.cost) FILTER (WHERE cp.cost IS NOT NULL AND cp.cost >= 0) AS costed_total_cost,
            SUM(COALESCE(cp.charge_energy_used, cp.charge_energy_added)) FILTER (
                WHERE cp.cost IS NOT NULL AND cp.cost >= 0
                  AND COALESCE(cp.charge_energy_used, cp.charge_energy_added) > 0
            ) AS costed_energy_used,
            SUM(cp.cost) AS total_cost,
            COALESCE(SUM(cp.duration_min), 0) AS total_charge_duration_min,
            COUNT(*) FILTER (
                WHERE EXISTS (
                    SELECT 1 FROM charges ch
                    WHERE ch.charging_process_id = cp.id AND ch.fast_charger_present = TRUE
                )
            ) AS dc_charge_count,
            COUNT(*) FILTER (
                WHERE NOT EXISTS (
                    SELECT 1 FROM charges ch
                    WHERE ch.charging_process_id = cp.id AND ch.fast_charger_present = TRUE
                )
            ) AS ac_charge_count
        FROM charging_processes cp
        WHERE {' AND '.join(c_where)}
        """,
        *c_params,
    )
    charge_count = int(c_row["charge_count"] or 0)
    charge_energy_added = round(float(c_row["energy_added"]), 1) if c_row["energy_added"] is not None else None
    costed_total_cost = float(c_row["costed_total_cost"]) if c_row["costed_total_cost"] is not None else None
    costed_energy_used = float(c_row["costed_energy_used"]) if c_row["costed_energy_used"] is not None else None
    charge_cost = round(float(c_row["total_cost"]), 2) if c_row["total_cost"] is not None else None
    charge_duration_min = round(float(c_row["total_charge_duration_min"] or 0.0), 1) if charge_count > 0 else None
    dc_charge_count = int(c_row["dc_charge_count"] or 0)
    ac_charge_count = int(c_row["ac_charge_count"] or 0)
    dc_charge_pct = int(round(dc_charge_count * 100.0 / charge_count)) if charge_count > 0 else None
    raw_period_avg_price = (
        costed_total_cost / costed_energy_used
        if (costed_total_cost is not None and costed_energy_used is not None and costed_energy_used > 0 and costed_total_cost >= 0)
        else None
    )
    raw_effective_avg_price = raw_period_avg_price if raw_period_avg_price is not None else raw_global_avg_price
    period_avg_price = round(raw_effective_avg_price, 4) if raw_effective_avg_price is not None else None

    # Accrual-basis estimated cost & cost-per-km (Option 2A + 3A, full-precision intermediates):
    park_energy_loss_kwh = park_loss_km * eff
    consumed_energy_kwh = total_energy_kwh + park_energy_loss_kwh
    has_energy_cost = raw_effective_avg_price is not None and consumed_energy_kwh >= 0
    has_parking_cost = combined_park_fee > 0
    raw_estimated_cost: Optional[float] = None
    if has_energy_cost or has_parking_cost:
        raw_estimated_cost = (
            (consumed_energy_kwh * raw_effective_avg_price if has_energy_cost and raw_effective_avg_price is not None else 0.0)
            + (combined_park_fee if has_parking_cost else 0.0)
        )

    estimated_cost = round(raw_estimated_cost, 2) if raw_estimated_cost is not None else None
    cost_per_100km = round(raw_estimated_cost / total_dist * 100.0, 2) if (raw_estimated_cost is not None and total_dist > 0) else None
    cost_per_km = round(raw_estimated_cost / total_dist, 2) if (raw_estimated_cost is not None and total_dist > 0) else None

    return {
        "period": period,
        "overview": {
            "distance_km": round(total_dist, 1),
            "efficiency_wh_km": avg_eff_wh_km,
            "efficiency_kwh_100km": avg_eff_kwh_100km,
            "trip_count": trip_count,
            "duration_hours": round(total_dur_min / 60.0, 1),
            "estimated_cost": estimated_cost,
            "category_breakdown": category_breakdown,
        },
        "usage_and_efficiency": {
            "range_achievement_pct": range_achievement_pct,
            "avg_speed_kmh": avg_speed_kmh,
            "total_energy_kwh": round(total_energy_kwh, 1),
            "max_speed_kmh": max_speed_kmh,
            "avg_trip_distance_km": avg_trip_distance_km,
            "elevation_climb_m": 0,
            "outside_temp_avg": None,
            "regen_kwh_per_100km": regen_per_100,
            "harsh_brake_per_100km": 0.0,
            "parking_range_loss_km": round(park_loss_km, 1),
            "daily_parking_loss_km": daily_park_loss_km,
        },
        "cost_and_charging": {
            "charging_cost": charge_cost,
            "avg_price": period_avg_price,
            "charge_count": charge_count if charge_count > 0 else None,
            "charge_energy_kwh": charge_energy_added if charge_count > 0 else None,
            "charge_duration_min": charge_duration_min,
            "dc_charge_count": dc_charge_count if charge_count > 0 else None,
            "ac_charge_count": ac_charge_count if charge_count > 0 else None,
            "dc_charge_pct": dc_charge_pct,
            "parking_fee": parking_fee_total,
            "cost_per_100km": cost_per_100km,
            "cost_per_km": cost_per_km,
        },
    }


@router.get("/stats/calendar")
async def get_stats_calendar(
    mode: Literal["month", "year"] = Query(default="month"),
    year: int = Query(...),
    month: Optional[int] = Query(default=None, ge=1, le=12),
    car_id: Optional[int] = Query(default=None),
) -> Dict[str, Any]:
    cid = await resolve_car_id(db.pool, car_id)
    eff, _ = await get_car_efficiency(db.pool, cid)
    tz = local_tz()

    if mode == "month":
        m = month or datetime.now(tz).month
        start_local = datetime(year, m, 1, tzinfo=tz)
        end_local = datetime(year + (1 if m == 12 else 0), 1 if m == 12 else m + 1, 1, tzinfo=tz)
        rows = await db.pool.fetch(
            """
            SELECT
                (d.start_date AT TIME ZONE 'UTC' AT TIME ZONE $4)::date AS local_day,
                SUM(d.distance) AS dist,
                COUNT(*) AS trips,
                SUM(GREATEST(0, COALESCE(d.start_rated_range_km, d.start_ideal_range_km) - COALESCE(d.end_rated_range_km, d.end_ideal_range_km))) AS range_used
            FROM drives d
            WHERE d.car_id = $1 AND d.end_date IS NOT NULL
              AND d.start_date >= $2 AND d.start_date < $3
            GROUP BY local_day
            ORDER BY local_day ASC
            """,
            cid,
            to_utc_naive(start_local),
            to_utc_naive(end_local),
            settings.tz,
        )
        days = []
        total_dist = 0.0
        total_trips = 0
        total_range = 0.0
        for r in rows:
            dist = float(r["dist"] or 0.0)
            trips = int(r["trips"] or 0)
            total_dist += dist
            total_trips += trips
            total_range += float(r["range_used"] or 0.0)
            days.append({"date": r["local_day"].isoformat(), "distance_km": round(dist, 1), "trips": trips})
        active_days = len(days)
        avg_daily = round(total_dist / active_days, 1) if active_days > 0 else 0.0
        avg_eff = int(round(total_range * eff * 1000.0 / total_dist)) if (total_dist > 0 and total_range > 0) else None
        avg_eff_100 = round(total_range * eff * 100.0 / total_dist, 1) if (total_dist > 0 and total_range > 0) else None
        return {
            "mode": "month",
            "year": year,
            "month": m,
            "total_distance_km": round(total_dist, 1),
            "avg_daily_distance_km": avg_daily,
            "efficiency_wh_km": avg_eff,
            "efficiency_kwh_100km": avg_eff_100,
            "trip_count": total_trips,
            "days": days,
        }

    # mode == "year"
    start_local = datetime(year, 1, 1, tzinfo=tz)
    end_local = datetime(year + 1, 1, 1, tzinfo=tz)
    rows = await db.pool.fetch(
        """
        SELECT
            EXTRACT(MONTH FROM (d.start_date AT TIME ZONE 'UTC' AT TIME ZONE $4))::int AS month_num,
            SUM(d.distance) AS dist,
            COUNT(*) AS trips,
            SUM(GREATEST(0, COALESCE(d.start_rated_range_km, d.start_ideal_range_km) - COALESCE(d.end_rated_range_km, d.end_ideal_range_km))) AS range_used
        FROM drives d
        WHERE d.car_id = $1 AND d.end_date IS NOT NULL
          AND d.start_date >= $2 AND d.start_date < $3
        GROUP BY month_num
        ORDER BY month_num ASC
        """,
        cid,
        to_utc_naive(start_local),
        to_utc_naive(end_local),
        settings.tz,
    )
    by_month = {int(r["month_num"]): r for r in rows}
    months = []
    total_dist = 0.0
    total_trips = 0
    total_range = 0.0
    for m_num in range(1, 13):
        r = by_month.get(m_num)
        dist = float(r["dist"] or 0.0) if r else 0.0
        trips = int(r["trips"] or 0) if r else 0
        total_dist += dist
        total_trips += trips
        total_range += float(r["range_used"] or 0.0) if r else 0.0
        months.append({"month": m_num, "distance_km": round(dist, 1), "trips": trips})
    avg_eff = int(round(total_range * eff * 1000.0 / total_dist)) if (total_dist > 0 and total_range > 0) else None
    avg_eff_100 = round(total_range * eff * 100.0 / total_dist, 1) if (total_dist > 0 and total_range > 0) else None
    return {
        "mode": "year",
        "year": year,
        "total_distance_km": round(total_dist, 1),
        "efficiency_wh_km": avg_eff,
        "efficiency_kwh_100km": avg_eff_100,
        "trip_count": total_trips,
        "months": months,
    }
