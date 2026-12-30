"""Shared PostgreSQL query helpers against TeslaMate native schema + app_* tables."""

from __future__ import annotations

import json
import time
from collections import Counter
from datetime import datetime, timedelta, timezone
from typing import TYPE_CHECKING, Any, Dict, List, Optional, Tuple
from zoneinfo import ZoneInfo

if TYPE_CHECKING:
    import asyncpg

from app.config import settings
from app.services.geo import (
    CityIndex,
    classify_drive_default,
    geo_cache_key,
    haversine_meters,
    match_charging_station_rule,
    match_saved_place,
)
from app.services.parking import ActivityWindow, compute_period_bounds, to_utc_aware, to_utc_naive
from app.services.pricing import (
    TariffSlot,
    calculate_tou_charging_cost,
    compute_calibrated_efficiency,
    compute_weighted_avg_price,
)


def local_tz() -> ZoneInfo:
    return ZoneInfo(settings.tz)


async def resolve_car_id(pool: asyncpg.Pool, car_id: Optional[int] = None) -> int:
    if car_id is not None:
        return int(car_id)
    found = await pool.fetchval("SELECT id FROM cars ORDER BY id ASC LIMIT 1")
    if found is None:
        raise ValueError("No vehicle found in TeslaMate database")
    return int(found)


_EFF_CACHE: Dict[int, Tuple[float, float, str]] = {}
_EFF_CACHE_TTL_SEC = 60.0


async def get_car_efficiency(pool: asyncpg.Pool, car_id: int) -> Tuple[float, str]:
    """Return full-precision (kwh_per_km, 'calibrated' | 'default')."""
    now_mono = time.monotonic()
    cached = _EFF_CACHE.get(car_id)
    if cached is not None and (now_mono - cached[0]) < _EFF_CACHE_TTL_SEC:
        return cached[1], cached[2]

    charge_row = await pool.fetchrow(
        """
        SELECT
            SUM(charge_energy_added) AS total_energy,
            SUM(
                COALESCE(end_rated_range_km, end_ideal_range_km)
                - COALESCE(start_rated_range_km, start_ideal_range_km)
            ) AS total_range
        FROM charging_processes
        WHERE car_id = $1
          AND end_date IS NOT NULL
          AND COALESCE(charge_energy_added, 0) >= 5.0
          AND COALESCE(end_rated_range_km, end_ideal_range_km) IS NOT NULL
          AND COALESCE(start_rated_range_km, start_ideal_range_km) IS NOT NULL
          AND (COALESCE(end_rated_range_km, end_ideal_range_km) - COALESCE(start_rated_range_km, start_ideal_range_km)) >= 20.0
        """,
        car_id,
    )
    car_eff = await pool.fetchval("SELECT efficiency FROM cars WHERE id = $1", car_id)
    val, source = compute_calibrated_efficiency(
        float(charge_row["total_energy"]) if (charge_row and charge_row["total_energy"] is not None) else None,
        float(charge_row["total_range"]) if (charge_row and charge_row["total_range"] is not None) else None,
        float(car_eff) if car_eff is not None else None,
        float(settings.default_efficiency_kwh_per_km),
    )
    _EFF_CACHE[car_id] = (now_mono, val, source)
    return val, source


async def get_global_avg_price_raw(pool: asyncpg.Pool, car_id: int) -> Optional[float]:
    """Return full-precision global weighted electricity price (CNY/kWh) for intermediate math."""
    row = await pool.fetchrow(
        """
        SELECT
            SUM(cost) AS total_cost,
            SUM(COALESCE(charge_energy_used, charge_energy_added)) AS total_energy
        FROM charging_processes
        WHERE car_id = $1 AND cost IS NOT NULL AND cost >= 0
          AND COALESCE(charge_energy_used, charge_energy_added) IS NOT NULL
          AND COALESCE(charge_energy_used, charge_energy_added) > 0
        """,
        car_id,
    )
    if not row or row["total_cost"] is None or row["total_energy"] is None:
        return None
    total_energy = float(row["total_energy"])
    total_cost = float(row["total_cost"])
    if total_energy <= 0 or total_cost < 0:
        return None
    return total_cost / total_energy


async def get_global_avg_price(pool: asyncpg.Pool, car_id: int) -> Optional[float]:
    """Calculate weighted average electricity price across all costed charging sessions."""
    raw = await get_global_avg_price_raw(pool, car_id)
    if raw is None:
        return None
    return round(raw, 4)


async def load_activity_windows(
    pool: asyncpg.Pool,
    car_id: int,
    start_dt: Optional[datetime],
    end_dt: Optional[datetime],
) -> List[ActivityWindow]:
    """Load merged drives + charging_processes for parking gap derivation."""
    drive_params: List[Any] = [car_id]
    drive_where = ["d.car_id = $1"]
    if start_dt is not None:
        drive_params.append(to_utc_naive(start_dt - timedelta(days=2)))
        drive_where.append(f"d.start_date >= ${len(drive_params)}")
    if end_dt is not None:
        drive_params.append(to_utc_naive(end_dt + timedelta(days=1)))
        drive_where.append(f"d.start_date <= ${len(drive_params)}")

    drive_rows = await pool.fetch(
        f"""
        SELECT
            d.id, d.start_date, d.end_date,
            sp.latitude AS start_lat, sp.longitude AS start_lon,
            ep.latitude AS end_lat, ep.longitude AS end_lon,
            sp.battery_level AS start_soc, ep.battery_level AS end_soc,
            COALESCE(d.start_rated_range_km, d.start_ideal_range_km, sp.rated_battery_range_km, sp.ideal_battery_range_km) AS start_range,
            COALESCE(d.end_rated_range_km, d.end_ideal_range_km, ep.rated_battery_range_km, ep.ideal_battery_range_km) AS end_range,
            sp.outside_temp AS start_temp, ep.outside_temp AS end_temp,
            ea.display_name AS end_address
        FROM drives d
        LEFT JOIN positions sp ON sp.id = d.start_position_id
        LEFT JOIN positions ep ON ep.id = d.end_position_id
        LEFT JOIN addresses ea ON ea.id = d.end_address_id
        WHERE {' AND '.join(drive_where)}
        ORDER BY d.start_date ASC
        """,
        *drive_params,
    )

    charge_params: List[Any] = [car_id]
    charge_where = ["c.car_id = $1"]
    if start_dt is not None:
        charge_params.append(to_utc_naive(start_dt - timedelta(days=2)))
        charge_where.append(f"c.start_date >= ${len(charge_params)}")
    if end_dt is not None:
        charge_params.append(to_utc_naive(end_dt + timedelta(days=1)))
        charge_where.append(f"c.start_date <= ${len(charge_params)}")

    charge_rows = await pool.fetch(
        f"""
        SELECT
            c.id, c.start_date, c.end_date,
            p.latitude AS lat, p.longitude AS lon,
            c.start_battery_level AS start_soc, c.end_battery_level AS end_soc,
            COALESCE(c.start_rated_range_km, c.start_ideal_range_km) AS start_range,
            COALESCE(c.end_rated_range_km, c.end_ideal_range_km) AS end_range,
            c.outside_temp_avg AS temp,
            a.display_name AS address
        FROM charging_processes c
        LEFT JOIN positions p ON p.id = c.position_id
        LEFT JOIN addresses a ON a.id = c.address_id
        WHERE {' AND '.join(charge_where)}
        ORDER BY c.start_date ASC
        """,
        *charge_params,
    )

    activities: List[ActivityWindow] = []
    for r in drive_rows:
        activities.append(
            ActivityWindow(
                kind="drive",
                activity_id=int(r["id"]),
                start_date=to_utc_aware(r["start_date"]),  # type: ignore[arg-type]
                end_date=to_utc_aware(r["end_date"]),
                start_lat=float(r["start_lat"]) if r["start_lat"] is not None else None,
                start_lon=float(r["start_lon"]) if r["start_lon"] is not None else None,
                end_lat=float(r["end_lat"]) if r["end_lat"] is not None else None,
                end_lon=float(r["end_lon"]) if r["end_lon"] is not None else None,
                end_address=r["end_address"],
                start_battery_level=int(r["start_soc"]) if r["start_soc"] is not None else None,
                end_battery_level=int(r["end_soc"]) if r["end_soc"] is not None else None,
                start_rated_range_km=float(r["start_range"]) if r["start_range"] is not None else None,
                end_rated_range_km=float(r["end_range"]) if r["end_range"] is not None else None,
                start_outside_temp=float(r["start_temp"]) if r["start_temp"] is not None else None,
                end_outside_temp=float(r["end_temp"]) if r["end_temp"] is not None else None,
            )
        )
    for r in charge_rows:
        activities.append(
            ActivityWindow(
                kind="charge",
                activity_id=int(r["id"]),
                start_date=to_utc_aware(r["start_date"]),  # type: ignore[arg-type]
                end_date=to_utc_aware(r["end_date"]),
                start_lat=float(r["lat"]) if r["lat"] is not None else None,
                start_lon=float(r["lon"]) if r["lon"] is not None else None,
                end_lat=float(r["lat"]) if r["lat"] is not None else None,
                end_lon=float(r["lon"]) if r["lon"] is not None else None,
                end_address=r["address"],
                start_battery_level=int(r["start_soc"]) if r["start_soc"] is not None else None,
                end_battery_level=int(r["end_soc"]) if r["end_soc"] is not None else None,
                start_rated_range_km=float(r["start_range"]) if r["start_range"] is not None else None,
                end_rated_range_km=float(r["end_range"]) if r["end_range"] is not None else None,
                start_outside_temp=float(r["temp"]) if r["temp"] is not None else None,
                end_outside_temp=float(r["temp"]) if r["temp"] is not None else None,
            )
        )
    return sorted(activities, key=lambda a: a.start_date)


async def load_parking_geofences(pool: asyncpg.Pool) -> List[Dict[str, Any]]:
    rows = await pool.fetch("SELECT * FROM app_parking_geofences ORDER BY id ASC")
    return [dict(r) for r in rows]


async def load_saved_places(pool: asyncpg.Pool) -> List[Dict[str, Any]]:
    rows = await pool.fetch(
        "SELECT place_key, name, address, latitude, longitude, radius_m, updated_at "
        "FROM app_saved_places ORDER BY place_key ASC"
    )
    return [dict(r) for r in rows]


async def load_active_charging_station_rules(pool: asyncpg.Pool) -> List[Dict[str, Any]]:
    rows = await pool.fetch(
        "SELECT id, name, latitude, longitude, radius_m "
        "FROM app_charging_station_rules WHERE is_dismissed = FALSE ORDER BY id ASC"
    )
    return [dict(r) for r in rows]


async def auto_classify_drives(
    pool: asyncpg.Pool,
    since_utc: Optional[datetime] = None,
    only_untagged: bool = False,
) -> int:
    """Auto-classify completed drives as 'commute' (home <-> work) or 'personal' (default).

    Preserves all non-null manual tags (is_manual = TRUE AND category IS NOT NULL).
    Legacy manually cleared rows (category IS NULL) are backfilled per new default rule.
    """
    params: List[Any] = []
    where = ["d.end_date IS NOT NULL"]
    if only_untagged:
        where.append("(t.drive_id IS NULL OR t.category IS NULL)")
    elif since_utc is not None:
        params.append(to_utc_naive(since_utc))
        where.append(f"d.start_date >= ${len(params)}")

    rows = await pool.fetch(
        f"""
        SELECT
            d.id,
            sp.latitude AS start_lat, sp.longitude AS start_lon,
            ep.latitude AS end_lat, ep.longitude AS end_lon,
            t.drive_id AS tag_drive_id,
            t.category AS tag_category,
            t.is_manual AS tag_is_manual
        FROM drives d
        LEFT JOIN positions sp ON sp.id = d.start_position_id
        LEFT JOIN positions ep ON ep.id = d.end_position_id
        LEFT JOIN app_drive_tags t ON t.drive_id = d.id
        WHERE {' AND '.join(where)}
        """,
        *params,
    )
    if not rows:
        return 0

    places = await load_saved_places(pool)
    to_upsert: List[Tuple[int, str]] = []
    for r in rows:
        if r["tag_drive_id"] is not None and bool(r["tag_is_manual"]) and r["tag_category"] is not None:
            continue
        slat = float(r["start_lat"]) if r["start_lat"] is not None else None
        slon = float(r["start_lon"]) if r["start_lon"] is not None else None
        elat = float(r["end_lat"]) if r["end_lat"] is not None else None
        elon = float(r["end_lon"]) if r["end_lon"] is not None else None
        desired = classify_drive_default(slat, slon, elat, elon, places)
        if (
            r["tag_drive_id"] is None
            or r["tag_category"] != desired
            or (r["tag_category"] is None and bool(r["tag_is_manual"]))
        ):
            to_upsert.append((int(r["id"]), desired))

    if to_upsert:
        await pool.executemany(
            """
            INSERT INTO app_drive_tags (drive_id, category, is_manual, updated_at)
            VALUES ($1, $2, FALSE, NOW())
            ON CONFLICT (drive_id) DO UPDATE SET
                category = EXCLUDED.category,
                is_manual = FALSE,
                updated_at = NOW()
            WHERE app_drive_tags.is_manual = FALSE OR app_drive_tags.category IS NULL
            """,
            to_upsert,
        )
    return len(to_upsert)


async def sync_untagged_drives(pool: asyncpg.Pool) -> int:
    """Fast check that auto-classifies any newly completed or NULL-tagged drives."""
    return await auto_classify_drives(pool, only_untagged=True)


def match_parking_geofence(
    lat: Optional[float],
    lon: Optional[float],
    fences: List[Dict[str, Any]],
) -> Optional[Dict[str, Any]]:
    """Return nearest parking geofence containing (lat, lon) in WGS-84."""
    if lat is None or lon is None or not fences:
        return None
    best = None
    best_dist = float("inf")
    for fence in fences:
        dist = haversine_meters(lat, lon, float(fence["latitude"]), float(fence["longitude"]))
        if dist <= float(fence["radius_m"]) and dist < best_dist:
            best_dist = dist
            best = fence
    return best


def parse_tariff_slots(slots_raw: Any) -> List[TariffSlot]:
    if isinstance(slots_raw, str):
        try:
            slots_raw = json.loads(slots_raw)
        except json.JSONDecodeError:
            return []
    if not isinstance(slots_raw, list):
        return []
    out: List[TariffSlot] = []
    for item in slots_raw:
        if not isinstance(item, dict):
            continue
        out.append(
            TariffSlot(
                start_min=int(item.get("start_min", 0)),
                end_min=int(item.get("end_min", 1440)),
                energy_price=float(item.get("energy_price", 0.0)),
                service_fee=float(item.get("service_fee", 0.0)),
                label=str(item.get("label", "")),
            )
        )
    return out


async def compute_and_store_charge_tou_cost(
    pool: asyncpg.Pool,
    charge_row: Any,
    rule_id: int,
    slots: List[TariffSlot],
) -> Optional[float]:
    charge_id = int(charge_row["id"])
    energy_used = float(charge_row["charge_energy_used"] or 0.0)
    energy_added = float(charge_row["charge_energy_added"] or 0.0)
    # Prefer energy drawn from meter (charge_energy_used); fall back to energy_added if absent
    energy_kwh = energy_used if energy_used > 0 else energy_added
    if energy_kwh <= 0 or not slots:
        return None

    sample_rows = await pool.fetch(
        "SELECT date, charger_power FROM charges WHERE charging_process_id = $1 AND charger_power IS NOT NULL ORDER BY date ASC",
        charge_id,
    )
    samples = [(to_utc_aware(r["date"]), float(r["charger_power"])) for r in sample_rows]
    cost = calculate_tou_charging_cost(
        samples=samples,  # type: ignore[arg-type]
        total_energy_kwh=energy_kwh,
        slots=slots,
        tz=local_tz(),
        start_dt=to_utc_aware(charge_row["start_date"]),
        end_dt=to_utc_aware(charge_row["end_date"]),
    )
    if cost is None:
        return None

    async with pool.acquire() as conn:
        async with conn.transaction():
            await conn.execute(
                "UPDATE charging_processes SET cost = $1 WHERE id = $2",
                cost,
                charge_id,
            )
            await conn.execute(
                """
                INSERT INTO app_charge_extras (charge_id, parking_fee, is_manual_cost, station_rule_id, updated_at)
                VALUES ($1, 0.00, FALSE, $2, NOW())
                ON CONFLICT (charge_id) DO UPDATE SET
                    is_manual_cost = FALSE,
                    station_rule_id = EXCLUDED.station_rule_id,
                    updated_at = NOW()
                WHERE app_charge_extras.is_manual_cost = FALSE
                """,
                charge_id,
                rule_id,
            )
    return cost


async def recalculate_station_rule_charges(pool: asyncpg.Pool, rule_id: int) -> int:
    """Recalculate TOU cost for all completed, non-manual charges within this station rule's radius."""
    rule = await pool.fetchrow(
        "SELECT * FROM app_charging_station_rules WHERE id = $1 AND is_dismissed = FALSE",
        rule_id,
    )
    if not rule:
        return 0
    slots = parse_tariff_slots(rule["slots_json"])
    if not slots:
        return 0

    rows = await pool.fetch(
        """
        SELECT
            c.id, c.start_date, c.end_date,
            c.charge_energy_used, c.charge_energy_added,
            p.latitude AS lat, p.longitude AS lon,
            COALESCE(ce.is_manual_cost, FALSE) AS is_manual_cost
        FROM charging_processes c
        LEFT JOIN positions p ON p.id = c.position_id
        LEFT JOIN app_charge_extras ce ON ce.charge_id = c.id
        WHERE c.end_date IS NOT NULL
          AND COALESCE(ce.is_manual_cost, FALSE) = FALSE
          AND p.latitude IS NOT NULL AND p.longitude IS NOT NULL
        """
    )
    updated = 0
    rlat, rlon, rad = float(rule["latitude"]), float(rule["longitude"]), float(rule["radius_m"])
    for r in rows:
        dist = haversine_meters(float(r["lat"]), float(r["lon"]), rlat, rlon)
        if dist <= rad:
            cost = await compute_and_store_charge_tou_cost(pool, r, int(rule["id"]), slots)
            if cost is not None:
                updated += 1
    return updated


async def load_address_cache_map(
    pool: asyncpg.Pool,
    coords: List[Tuple[Optional[float], Optional[float]]],
) -> Dict[str, Tuple[str, str]]:
    keys = list({geo_cache_key(lat, lon) for lat, lon in coords if lat is not None and lon is not None})
    if not keys:
        return {}
    rows = await pool.fetch(
        "SELECT geo_key, short_name, full_address FROM app_address_cache WHERE geo_key = ANY($1::text[])",
        keys,
    )
    return {r["geo_key"]: (r["short_name"], r["full_address"]) for r in rows}


def parse_period_bounds(
    period: Optional[str],
    start_date: Optional[str],
    end_date: Optional[str],
) -> Tuple[Optional[datetime], Optional[datetime]]:
    """Parse period shortcuts ('today','7d','30d','week'/'this_week','month'/'this_month','year'/'this_year','all') into UTC bounds."""
    return compute_period_bounds(period, start_date, end_date, local_tz())


_HOME_CITY_CACHE: Dict[int, Tuple[float, Optional[str]]] = {}
_HOME_CITY_TTL_SEC = 600.0


async def detect_home_city(
    pool: asyncpg.Pool,
    car_id: int,
    city_index: Optional[CityIndex],
) -> Optional[str]:
    """Auto-detect the user's home city from saved 'home' place or recent drive frequency."""
    if city_index is None or city_index.city_count == 0:
        return None
    now_mono = time.monotonic()
    cached = _HOME_CITY_CACHE.get(car_id)
    if cached is not None and (now_mono - cached[0]) < _HOME_CITY_TTL_SEC:
        return cached[1]

    home_city: Optional[str] = None
    home_row = await pool.fetchrow(
        "SELECT latitude, longitude FROM app_saved_places WHERE place_key = 'home' LIMIT 1"
    )
    if home_row and home_row["latitude"] is not None and home_row["longitude"] is not None:
        home_city = city_index.match_city(float(home_row["latitude"]), float(home_row["longitude"]))

    if not home_city:
        rows = await pool.fetch(
            """
            SELECT ep.latitude AS lat, ep.longitude AS lon
            FROM drives d
            JOIN positions ep ON ep.id = d.end_position_id
            WHERE d.car_id = $1 AND d.end_date IS NOT NULL
              AND ep.latitude IS NOT NULL AND ep.longitude IS NOT NULL
            ORDER BY d.start_date DESC
            LIMIT 200
            """,
            car_id,
        )
        counts: Counter[str] = Counter()
        for r in rows:
            city = city_index.match_city(float(r["lat"]), float(r["lon"]))
            if city:
                counts[city] += 1
        if counts:
            home_city = counts.most_common(1)[0][0]

    _HOME_CITY_CACHE[car_id] = (now_mono, home_city)
    return home_city
