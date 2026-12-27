from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional

from fastapi import APIRouter, Depends, HTTPException, Request

from app.auth import verify_bearer_token
from app.db import db
from app.schemas import (
    ChargeCostUpdateRequest,
    ChargeParkingFeeUpdateRequest,
    GenericOkResponse,
)
from app.services.analytics import (
    compute_battery_bar_powers,
    compute_charge_heater_segments,
    downsample_indices,
)
from app.services.geo import CityIndex, shorten_cn_address
from app.services.geocoder import AddressResolver
from app.services.repository import (
    detect_home_city,
    load_active_charging_station_rules,
    match_charging_station_rule,
    to_utc_aware,
)

router = APIRouter(tags=["charges"], dependencies=[Depends(verify_bearer_token)])

_OPTIONAL_CHARGE_COLS: Optional[Dict[str, bool]] = None


async def _get_optional_charge_columns() -> Dict[str, bool]:
    """Introspect optional TeslaMate columns once per process for version safety."""
    global _OPTIONAL_CHARGE_COLS
    if _OPTIONAL_CHARGE_COLS is not None:
        return _OPTIONAL_CHARGE_COLS
    rows = await db.pool.fetch(
        """
        SELECT table_name, column_name
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND (
              (table_name = 'charging_processes' AND column_name = 'outside_temp_avg')
              OR (table_name = 'charges' AND column_name IN ('battery_heater_on', 'battery_heater', 'outside_temp'))
          )
        """
    )
    found = {(r["table_name"], r["column_name"]) for r in rows}
    _OPTIONAL_CHARGE_COLS = {
        "cp_outside_temp_avg": ("charging_processes", "outside_temp_avg") in found,
        "c_battery_heater_on": ("charges", "battery_heater_on") in found,
        "c_battery_heater": ("charges", "battery_heater") in found,
        "c_outside_temp": ("charges", "outside_temp") in found,
    }
    return _OPTIONAL_CHARGE_COLS


@router.get("/charges/{charge_id}")
async def get_charge_detail(charge_id: int, request: Request) -> Dict[str, Any]:
    cols = await _get_optional_charge_columns()
    cp_temp_expr = "c.outside_temp_avg" if cols["cp_outside_temp_avg"] else "NULL::double precision AS outside_temp_avg"

    row = await db.pool.fetchrow(
        f"""
        SELECT
            c.id, c.car_id, c.start_date, c.end_date, c.duration_min,
            c.charge_energy_added, c.charge_energy_used, c.cost,
            c.start_battery_level, c.end_battery_level,
            c.start_rated_range_km, c.end_rated_range_km,
            c.start_ideal_range_km, c.end_ideal_range_km,
            {cp_temp_expr},
            p.latitude AS lat, p.longitude AS lon,
            a.display_name AS address,
            COALESCE(ce.parking_fee, 0.00) AS parking_fee,
            COALESCE(ce.is_manual_cost, FALSE) AS is_manual_cost,
            ce.station_rule_id
        FROM charging_processes c
        LEFT JOIN positions p ON p.id = c.position_id
        LEFT JOIN addresses a ON a.id = c.address_id
        LEFT JOIN app_charge_extras ce ON ce.charge_id = c.id
        WHERE c.id = $1
        """,
        charge_id,
    )
    if not row:
        raise HTTPException(status_code=404, detail="Charge session not found")

    heater_on_expr = "battery_heater_on" if cols["c_battery_heater_on"] else "NULL::boolean AS battery_heater_on"
    heater_expr = "battery_heater" if cols["c_battery_heater"] else "NULL::boolean AS battery_heater"
    c_temp_expr = "outside_temp" if cols["c_outside_temp"] else "NULL::double precision AS outside_temp"

    charge_rows = await db.pool.fetch(
        f"""
        SELECT
            date, battery_level, charger_power, charger_voltage,
            charger_actual_current, charger_phases, fast_charger_present,
            {heater_on_expr}, {heater_expr}, {c_temp_expr}
        FROM charges
        WHERE charging_process_id = $1
        ORDER BY date ASC
        """,
        charge_id,
    )

    powers = [float(r["charger_power"]) for r in charge_rows if r["charger_power"] is not None]
    voltages = [float(r["charger_voltage"]) for r in charge_rows if r["charger_voltage"] is not None]
    currents = [float(r["charger_actual_current"]) for r in charge_rows if r["charger_actual_current"] is not None]
    is_dc = any(bool(r["fast_charger_present"]) for r in charge_rows)

    energy_added = float(row["charge_energy_added"] or 0.0)
    energy_used = float(row["charge_energy_used"] or 0.0)
    cost = float(row["cost"]) if row["cost"] is not None else None
    efficiency_pct = round(energy_added / energy_used * 100.0, 1) if (energy_used > 0 and energy_added > 0) else None
    avg_price = round(cost / energy_used, 2) if (cost is not None and energy_used > 0) else None

    s_range = row["start_rated_range_km"] if row["start_rated_range_km"] is not None else row["start_ideal_range_km"]
    e_range = row["end_rated_range_km"] if row["end_rated_range_km"] is not None else row["end_ideal_range_km"]
    range_added = round(max(0.0, float(e_range) - float(s_range)), 0) if (s_range is not None and e_range is not None) else None
    start_soc = int(row["start_battery_level"]) if row["start_battery_level"] is not None else None
    end_soc = int(row["end_battery_level"]) if row["end_battery_level"] is not None else None
    soc_delta = (end_soc - start_soc) if (start_soc is not None and end_soc is not None) else None

    # Outside temp: prefer charging_processes.outside_temp_avg, else average of charges.outside_temp
    outside_temp_avg: Optional[float] = None
    if row["outside_temp_avg"] is not None:
        outside_temp_avg = round(float(row["outside_temp_avg"]), 1)
    else:
        c_temps = [float(r["outside_temp"]) for r in charge_rows if r["outside_temp"] is not None]
        if c_temps:
            outside_temp_avg = round(sum(c_temps) / len(c_temps), 1)

    start_dt: datetime = row["start_date"]
    end_dt: datetime = row["end_date"] or (
        charge_rows[-1]["date"]
        if charge_rows
        else start_dt + timedelta(minutes=float(row["duration_min"] or 0.0))
    )
    if end_dt <= start_dt and charge_rows:
        end_dt = max(end_dt, charge_rows[-1]["date"])
    if end_dt.tzinfo is None:
        end_dt = end_dt.replace(tzinfo=timezone.utc)
    norm_start = start_dt if start_dt.tzinfo is not None else start_dt.replace(tzinfo=timezone.utc)

    # Battery heater segments & duration
    heater_samples = [
        (
            r["date"] if r["date"].tzinfo is not None else r["date"].replace(tzinfo=timezone.utc),
            bool(r["battery_heater_on"] or r["battery_heater"]),
        )
        for r in charge_rows
    ]
    battery_heater_min, heater_segments = compute_charge_heater_segments(heater_samples, norm_start, end_dt)

    # 32-segment battery bar power shading
    bar_samples = [
        (
            int(r["battery_level"]) if r["battery_level"] is not None else None,
            float(r["charger_power"]) if r["charger_power"] is not None else None,
        )
        for r in charge_rows
    ]
    battery_bar_powers = compute_battery_bar_powers(bar_samples, start_soc, end_soc, bar_count=32)

    # Series downsampling with integer time offset `t` (seconds from session start)
    idxs = downsample_indices(len(charge_rows), 120)
    power_series = [
        {
            "t": max(0, int((to_utc_aware(charge_rows[i]["date"]) - norm_start).total_seconds())),  # type: ignore[operator]
            "ts": to_utc_aware(charge_rows[i]["date"]).isoformat(),  # type: ignore[union-attr]
            "v": round(float(charge_rows[i]["charger_power"]), 1),
        }
        for i in idxs
        if charge_rows[i]["charger_power"] is not None
    ]
    battery_series = [
        {
            "t": max(0, int((to_utc_aware(charge_rows[i]["date"]) - norm_start).total_seconds())),  # type: ignore[operator]
            "ts": to_utc_aware(charge_rows[i]["date"]).isoformat(),  # type: ignore[union-attr]
            "v": int(charge_rows[i]["battery_level"]),
        }
        for i in idxs
        if charge_rows[i]["battery_level"] is not None
    ]

    resolver = AddressResolver(db.pool)
    lat = float(row["lat"]) if row["lat"] is not None else None
    lon = float(row["lon"]) if row["lon"] is not None else None
    addr, full_addr, need_geo = await resolver.resolve(lat, lon, row["address"])

    # Match active charging station rule (saved link or nearest radius lookup)
    saved_rule_id: Optional[int] = int(row["station_rule_id"]) if row["station_rule_id"] is not None else None
    station_rules = await load_active_charging_station_rules(db.pool)
    matched_rule = None
    if saved_rule_id is not None:
        matched_rule = next((r for r in station_rules if int(r["id"]) == saved_rule_id), None)
    if matched_rule is None and lat is not None and lon is not None:
        matched_rule = match_charging_station_rule(lat, lon, station_rules)

    matched_station_rule_id: Optional[int] = int(matched_rule["id"]) if matched_rule is not None else saved_rule_id
    if matched_rule is not None:
        addr = str(matched_rule["name"])
        need_geo = False
    else:
        city_index: Optional[CityIndex] = getattr(request.app.state, "city_index", None)
        home_city = await detect_home_city(db.pool, int(row["car_id"]), city_index)
        matched_city = (
            city_index.match_city(lat, lon)
            if (city_index is not None and lat is not None and lon is not None)
            else None
        )
        addr = shorten_cn_address(addr, city=matched_city, home_city=home_city)

    return {
        "charge_id": int(row["id"]),
        "start_date": to_utc_aware(row["start_date"]).isoformat(),  # type: ignore[union-attr]
        "end_date": to_utc_aware(row["end_date"]).isoformat() if row["end_date"] else None,  # type: ignore[union-attr]
        "is_ongoing": row["end_date"] is None,
        "duration_min": round(float(row["duration_min"] or 0.0), 1),
        "charge_type": "超充 DC" if is_dc else "家充 AC",
        "address": addr,
        "full_address": full_addr,
        "lat": lat,
        "lon": lon,
        "needs_geocode": need_geo,
        "outside_temp_avg": outside_temp_avg,
        "start_battery_level": start_soc,
        "end_battery_level": end_soc,
        "soc_delta": soc_delta,
        "start_range_km": round(float(s_range), 0) if s_range is not None else None,
        "end_range_km": round(float(e_range), 0) if e_range is not None else None,
        "range_added_km": int(range_added) if range_added is not None else None,
        "energy_added_kwh": round(energy_added, 2),
        "energy_used_kwh": round(energy_used, 1) if energy_used > 0 else None,
        "efficiency_pct": efficiency_pct,
        "cost": round(cost, 2) if cost is not None else None,
        "parking_fee": round(float(row["parking_fee"] or 0.0), 2),
        "is_manual_cost": bool(row["is_manual_cost"]),
        "station_rule_id": int(row["station_rule_id"]) if row["station_rule_id"] is not None else None,
        "matched_station_rule_id": matched_station_rule_id,
        "avg_price": avg_price,
        "avg_power_kw": round(sum(powers) / len(powers), 1) if powers else None,
        "max_power_kw": round(max(powers), 1) if powers else None,
        "avg_voltage_v": int(round(sum(voltages) / len(voltages))) if voltages else None,
        "avg_current_a": int(round(sum(currents) / len(currents))) if currents else None,
        "battery_heater_min": battery_heater_min,
        "heater_segments": heater_segments,
        "battery_bar_powers": battery_bar_powers,
        "series": {
            "power": power_series,
            "battery": battery_series,
        },
    }


@router.put("/charges/{charge_id}/cost", response_model=GenericOkResponse)
async def update_charge_cost(charge_id: int, payload: ChargeCostUpdateRequest) -> GenericOkResponse:
    exists = await db.pool.fetchval("SELECT id FROM charging_processes WHERE id = $1", charge_id)
    if not exists:
        raise HTTPException(status_code=404, detail="Charge session not found")
    rounded = round(payload.cost, 2)
    async with db.pool.acquire() as conn:
        async with conn.transaction():
            await conn.execute(
                "UPDATE charging_processes SET cost = $1 WHERE id = $2",
                rounded,
                charge_id,
            )
            await conn.execute(
                """
                INSERT INTO app_charge_extras (charge_id, parking_fee, is_manual_cost, updated_at)
                VALUES ($1, 0.00, TRUE, NOW())
                ON CONFLICT (charge_id) DO UPDATE SET
                    is_manual_cost = TRUE,
                    updated_at = NOW()
                """,
                charge_id,
            )
    return GenericOkResponse(
        message="charge cost updated",
        data={"charge_id": charge_id, "cost": rounded},
    )


@router.put("/charges/{charge_id}/parking_fee", response_model=GenericOkResponse)
async def update_charge_parking_fee(charge_id: int, payload: ChargeParkingFeeUpdateRequest) -> GenericOkResponse:
    exists = await db.pool.fetchval("SELECT id FROM charging_processes WHERE id = $1", charge_id)
    if not exists:
        raise HTTPException(status_code=404, detail="Charge session not found")
    rounded = round(payload.parking_fee, 2)
    await db.pool.execute(
        """
        INSERT INTO app_charge_extras (charge_id, parking_fee, updated_at)
        VALUES ($1, $2, NOW())
        ON CONFLICT (charge_id) DO UPDATE SET
            parking_fee = EXCLUDED.parking_fee,
            updated_at = NOW()
        """,
        charge_id,
        rounded,
    )
    return GenericOkResponse(
        message="charge parking fee updated",
        data={"charge_id": charge_id, "parking_fee": rounded},
    )
