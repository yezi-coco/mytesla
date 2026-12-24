from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Literal, Optional

from fastapi import APIRouter, Depends, HTTPException, Query

from app.auth import verify_bearer_token
from app.config import settings
from app.db import db
from app.services.analytics import downsample_indices
from app.services.geo import geo_cache_key, haversine_meters
from app.services.parking import derive_parking_windows
from app.services.pricing import resolve_parking_fee_state
from app.services.repository import (
    get_car_efficiency,
    load_activity_windows,
    load_address_cache_map,
    load_parking_geofences,
    local_tz,
    match_parking_geofence,
    parse_period_bounds,
    resolve_car_id,
    to_utc_aware,
    to_utc_naive,
)

router = APIRouter(tags=["records"], dependencies=[Depends(verify_bearer_token)])


def _addr_lookup(
    cache_map: Dict[str, tuple[str, str]],
    lat: Optional[float],
    lon: Optional[float],
    fallback: Optional[str],
) -> tuple[str, bool]:
    if lat is not None and lon is not None:
        hit = cache_map.get(geo_cache_key(lat, lon))
        if hit:
            return hit[0], False
        return (fallback or "未知地点"), True
    return (fallback or "未知地点"), False


def _addr_lookup_with_geofence(
    cache_map: Dict[str, tuple[str, str]],
    fences: List[Dict[str, Any]],
    lat: Optional[float],
    lon: Optional[float],
    fallback: Optional[str],
) -> tuple[str, bool, Optional[Dict[str, Any]]]:
    matched = match_parking_geofence(lat, lon, fences)
    if matched is not None:
        return str(matched["name"]), False, matched
    addr, need_geo = _addr_lookup(cache_map, lat, lon, fallback)
    return addr, need_geo, None


async def _fetch_drive_items(
    car_id: int,
    start_dt: Optional[datetime],
    end_dt: Optional[datetime],
    category: Optional[str],
    eff: float,
    fences: Optional[List[Dict[str, Any]]] = None,
) -> List[Dict[str, Any]]:
    params: List[Any] = [car_id]
    where = ["d.car_id = $1", "d.end_date IS NOT NULL"]
    if start_dt is not None:
        params.append(to_utc_naive(start_dt))
        where.append(f"d.start_date >= ${len(params)}")
    if end_dt is not None:
        params.append(to_utc_naive(end_dt))
        where.append(f"d.start_date <= ${len(params)}")
    if category in ("commute", "personal", "travel"):
        params.append(category)
        where.append(f"t.category = ${len(params)}")

    rows = await db.pool.fetch(
        f"""
        SELECT
            d.id, d.start_date, d.end_date, d.distance, d.duration_min,
            d.start_rated_range_km, d.end_rated_range_km,
            d.start_ideal_range_km, d.end_ideal_range_km,
            sp.latitude AS start_lat, sp.longitude AS start_lon,
            ep.latitude AS end_lat, ep.longitude AS end_lon,
            sp.battery_level AS start_soc, ep.battery_level AS end_soc,
            sa.display_name AS start_address, ea.display_name AS end_address,
            t.category
        FROM drives d
        LEFT JOIN positions sp ON sp.id = d.start_position_id
        LEFT JOIN positions ep ON ep.id = d.end_position_id
        LEFT JOIN addresses sa ON sa.id = d.start_address_id
        LEFT JOIN addresses ea ON ea.id = d.end_address_id
        LEFT JOIN app_drive_tags t ON t.drive_id = d.id
        WHERE {' AND '.join(where)}
        ORDER BY d.start_date DESC
        """,
        *params,
    )

    coords = []
    for r in rows:
        coords.append((float(r["start_lat"]) if r["start_lat"] is not None else None, float(r["start_lon"]) if r["start_lon"] is not None else None))
        coords.append((float(r["end_lat"]) if r["end_lat"] is not None else None, float(r["end_lon"]) if r["end_lon"] is not None else None))
    cache_map = await load_address_cache_map(db.pool, coords)
    if fences is None:
        fences = await load_parking_geofences(db.pool)

    items: List[Dict[str, Any]] = []
    for r in rows:
        slat = float(r["start_lat"]) if r["start_lat"] is not None else None
        slon = float(r["start_lon"]) if r["start_lon"] is not None else None
        elat = float(r["end_lat"]) if r["end_lat"] is not None else None
        elon = float(r["end_lon"]) if r["end_lon"] is not None else None
        s_addr, s_need, _ = _addr_lookup_with_geofence(cache_map, fences, slat, slon, r["start_address"])
        e_addr, e_need, _ = _addr_lookup_with_geofence(cache_map, fences, elat, elon, r["end_address"])

        dist = float(r["distance"] or 0.0)
        s_range = r["start_rated_range_km"] if r["start_rated_range_km"] is not None else r["start_ideal_range_km"]
        e_range = r["end_rated_range_km"] if r["end_rated_range_km"] is not None else r["end_ideal_range_km"]
        range_used = max(0.0, float(s_range) - float(e_range)) if (s_range is not None and e_range is not None) else 0.0
        energy = range_used * eff
        wh_per_km = int(round(energy * 1000.0 / dist)) if (dist > 0 and energy > 0) else None
        kwh_per_100km = round(energy * 100.0 / dist, 1) if (dist > 0 and energy > 0) else None
        soc_delta = (int(r["end_soc"]) - int(r["start_soc"])) if (r["start_soc"] is not None and r["end_soc"] is not None) else None

        items.append(
            {
                "type": "drive",
                "id": f"drive_{r['id']}",
                "drive_id": int(r["id"]),
                "start_date": to_utc_aware(r["start_date"]).isoformat(),  # type: ignore[union-attr]
                "end_date": to_utc_aware(r["end_date"]).isoformat(),  # type: ignore[union-attr]
                "duration_min": round(float(r["duration_min"] or 0.0), 1),
                "distance_km": round(dist, 1),
                "efficiency_wh_km": wh_per_km,
                "efficiency_kwh_100km": kwh_per_100km,
                "soc_delta": soc_delta,
                "start_address": s_addr,
                "end_address": e_addr,
                "start_lat": slat,
                "start_lon": slon,
                "end_lat": elat,
                "end_lon": elon,
                "needs_geocode": s_need or e_need,
                "category": r["category"],
            }
        )
    return items


async def _fetch_charge_items(
    car_id: int,
    start_dt: Optional[datetime],
    end_dt: Optional[datetime],
) -> List[Dict[str, Any]]:
    params: List[Any] = [car_id]
    where = ["c.car_id = $1"]
    if start_dt is not None:
        params.append(to_utc_naive(start_dt))
        where.append(f"c.start_date >= ${len(params)}")
    if end_dt is not None:
        params.append(to_utc_naive(end_dt))
        where.append(f"c.start_date <= ${len(params)}")

    rows = await db.pool.fetch(
        f"""
        SELECT
            c.id, c.start_date, c.end_date, c.duration_min,
            c.charge_energy_added, c.charge_energy_used, c.cost,
            c.start_battery_level, c.end_battery_level,
            c.start_rated_range_km, c.end_rated_range_km,
            c.start_ideal_range_km, c.end_ideal_range_km,
            p.latitude AS lat, p.longitude AS lon,
            a.display_name AS address,
            COALESCE(ce.parking_fee, 0.00) AS parking_fee,
            COALESCE(ce.is_manual_cost, FALSE) AS is_manual_cost,
            ce.station_rule_id
        FROM charging_processes c
        LEFT JOIN positions p ON p.id = c.position_id
        LEFT JOIN addresses a ON a.id = c.address_id
        LEFT JOIN app_charge_extras ce ON ce.charge_id = c.id
        WHERE {' AND '.join(where)}
        ORDER BY c.start_date DESC
        """,
        *params,
    )

    coords = [(float(r["lat"]) if r["lat"] is not None else None, float(r["lon"]) if r["lon"] is not None else None) for r in rows]
    cache_map = await load_address_cache_map(db.pool, coords)

    items: List[Dict[str, Any]] = []
    for r in rows:
        lat = float(r["lat"]) if r["lat"] is not None else None
        lon = float(r["lon"]) if r["lon"] is not None else None
        addr, need_geo = _addr_lookup(cache_map, lat, lon, r["address"])

        s_range = r["start_rated_range_km"] if r["start_rated_range_km"] is not None else r["start_ideal_range_km"]
        e_range = r["end_rated_range_km"] if r["end_rated_range_km"] is not None else r["end_ideal_range_km"]
        range_added = round(max(0.0, float(e_range) - float(s_range)), 0) if (s_range is not None and e_range is not None) else None
        soc_added = (int(r["end_battery_level"]) - int(r["start_battery_level"])) if (r["start_battery_level"] is not None and r["end_battery_level"] is not None) else None

        items.append(
            {
                "type": "charge",
                "id": f"charge_{r['id']}",
                "charge_id": int(r["id"]),
                "start_date": to_utc_aware(r["start_date"]).isoformat(),  # type: ignore[union-attr]
                "end_date": to_utc_aware(r["end_date"]).isoformat() if r["end_date"] else None,  # type: ignore[union-attr]
                "is_ongoing": r["end_date"] is None,
                "duration_min": round(float(r["duration_min"] or 0.0), 1),
                "energy_added_kwh": round(float(r["charge_energy_added"] or 0.0), 1),
                "range_added_km": int(range_added) if range_added is not None else None,
                "soc_delta": soc_added,
                "cost": round(float(r["cost"]), 2) if r["cost"] is not None else None,
                "parking_fee": round(float(r["parking_fee"] or 0.0), 2),
                "is_manual_cost": bool(r["is_manual_cost"]),
                "station_rule_id": int(r["station_rule_id"]) if r["station_rule_id"] is not None else None,
                "address": addr,
                "lat": lat,
                "lon": lon,
                "needs_geocode": need_geo,
            }
        )
    return items


async def _fetch_parking_items(
    car_id: int,
    start_dt: Optional[datetime],
    end_dt: Optional[datetime],
    eff: float,
    fences: Optional[List[Dict[str, Any]]] = None,
) -> List[Dict[str, Any]]:
    now = datetime.now(timezone.utc)
    activities = await load_activity_windows(db.pool, car_id, start_dt, end_dt)
    windows = derive_parking_windows(
        car_id=car_id,
        activities=activities,
        now=now,
        min_duration_min=settings.min_parking_minutes,
        include_ongoing=(end_dt is None or end_dt >= now - timedelta(minutes=5)),
    )
    if start_dt is not None:
        windows = [w for w in windows if w.start_date >= start_dt]
    if end_dt is not None:
        windows = [w for w in windows if w.start_date <= end_dt]

    keys = [w.parking_key for w in windows]
    fee_map: Dict[str, Dict[str, Any]] = {}
    if keys:
        fee_rows = await db.pool.fetch(
            "SELECT parking_key, fee_amount, is_manual, geofence_id FROM app_parking_records WHERE parking_key = ANY($1::text[])",
            keys,
        )
        fee_map = {r["parking_key"]: dict(r) for r in fee_rows}

    cache_map = await load_address_cache_map(db.pool, [(w.latitude, w.longitude) for w in windows])
    if fences is None:
        fences = await load_parking_geofences(db.pool)

    items: List[Dict[str, Any]] = []
    for w in windows:
        addr, need_geo, matched_fence = _addr_lookup_with_geofence(cache_map, fences, w.latitude, w.longitude, w.address)
        range_loss = None
        energy_loss = None
        soc_delta = None
        if not w.is_ongoing and w.start_rated_range_km is not None and w.end_rated_range_km is not None:
            loss = max(0.0, w.start_rated_range_km - w.end_rated_range_km)
            range_loss = round(loss, 1)
            energy_loss = round(loss * eff, 2) if loss > 0 else 0.0
        if not w.is_ongoing and w.start_battery_level is not None and w.end_battery_level is not None:
            delta = w.end_battery_level - w.start_battery_level
            soc_delta = delta if delta != 0 else None

        fee_row = fee_map.get(w.parking_key)
        fee_status, fee_amount, is_manual, fence_id, fence_name, monthly_fee = resolve_parking_fee_state(
            duration_min=w.duration_min,
            is_ongoing=w.is_ongoing,
            fee_row=fee_row,
            matched_fence=matched_fence,
        )
        items.append(
            {
                "type": "parking",
                "id": f"parking_{w.parking_key}",
                "parking_key": w.parking_key,
                "start_date": w.start_date.isoformat(),
                "end_date": w.end_date.isoformat() if w.end_date else None,
                "is_ongoing": w.is_ongoing,
                "duration_min": w.duration_min,
                "range_loss_km": range_loss,
                "energy_loss_kwh": energy_loss,
                "soc_delta": soc_delta,
                "fee_amount": fee_amount,
                "fee_status": fee_status,
                "is_manual_fee": is_manual,
                "geofence_id": fence_id,
                "geofence_name": fence_name,
                "monthly_fee": monthly_fee,
                "address": addr,
                "lat": w.latitude,
                "lon": w.longitude,
                "needs_geocode": need_geo,
            }
        )
    return items


async def _find_suggested_station(car_id: int) -> Optional[Dict[str, Any]]:
    """Detect most frequently visited unconfigured charging station (visits >= 2 within 200m)."""
    rows = await db.pool.fetch(
        """
        SELECT
            c.id, c.start_date, c.charge_energy_used, c.charge_energy_added,
            p.latitude AS lat, p.longitude AS lon,
            a.display_name AS address
        FROM charging_processes c
        LEFT JOIN positions p ON p.id = c.position_id
        LEFT JOIN addresses a ON a.id = c.address_id
        WHERE c.car_id = $1 AND c.end_date IS NOT NULL
          AND p.latitude IS NOT NULL AND p.longitude IS NOT NULL
        ORDER BY c.start_date DESC
        """,
        car_id,
    )
    if len(rows) < 2:
        return None

    existing_rules = await db.pool.fetch(
        "SELECT latitude, longitude, radius_m FROM app_charging_station_rules"
    )

    clusters: List[Dict[str, Any]] = []
    for r in rows:
        lat, lon = float(r["lat"]), float(r["lon"])
        # Skip if already configured or dismissed by any rule
        covered = any(
            haversine_meters(lat, lon, float(rule["latitude"]), float(rule["longitude"])) <= max(200.0, float(rule["radius_m"]))
            for rule in existing_rules
        )
        if covered:
            continue
        placed = False
        for cl in clusters:
            if haversine_meters(lat, lon, cl["lat"], cl["lon"]) <= 200.0:
                cl["count"] += 1
                placed = True
                break
        if not placed:
            energy = float(r["charge_energy_used"] or r["charge_energy_added"] or 0.0)
            clusters.append(
                {
                    "lat": lat,
                    "lon": lon,
                    "count": 1,
                    "address": r["address"],
                    "sample_charge_id": int(r["id"]),
                    "sample_energy_kwh": round(energy, 1),
                }
            )

    eligible = [cl for cl in clusters if cl["count"] >= 2]
    if not eligible:
        return None
    best = max(eligible, key=lambda c: c["count"])
    cache_map = await load_address_cache_map(db.pool, [(best["lat"], best["lon"])])
    short_name, _ = _addr_lookup(cache_map, best["lat"], best["lon"], best["address"])
    return {
        "name": short_name,
        "latitude": best["lat"],
        "longitude": best["lon"],
        "visit_count": best["count"],
        "sample_charge_id": best["sample_charge_id"],
        "sample_energy_kwh": best["sample_energy_kwh"],
    }


@router.get("/records/recent")
async def get_recent_drive(car_id: Optional[int] = Query(default=None)) -> Dict[str, Any]:
    cid = await resolve_car_id(db.pool, car_id)
    eff, _ = await get_car_efficiency(db.pool, cid)
    fences = await load_parking_geofences(db.pool)
    row = await db.pool.fetchrow(
        """
        SELECT
            d.id, d.start_date, d.end_date, d.distance, d.duration_min,
            d.start_rated_range_km, d.end_rated_range_km,
            d.start_ideal_range_km, d.end_ideal_range_km,
            sp.latitude AS start_lat, sp.longitude AS start_lon,
            ep.latitude AS end_lat, ep.longitude AS end_lon,
            sa.display_name AS start_address, ea.display_name AS end_address
        FROM drives d
        LEFT JOIN positions sp ON sp.id = d.start_position_id
        LEFT JOIN positions ep ON ep.id = d.end_position_id
        LEFT JOIN addresses sa ON sa.id = d.start_address_id
        LEFT JOIN addresses ea ON ea.id = d.end_address_id
        WHERE d.car_id = $1 AND d.end_date IS NOT NULL
        ORDER BY d.start_date DESC
        LIMIT 1
        """,
        cid,
    )

    drive_payload: Optional[Dict[str, Any]] = None
    if row:
        pos_rows = await db.pool.fetch(
            "SELECT latitude, longitude, speed FROM positions WHERE drive_id = $1 ORDER BY date ASC",
            int(row["id"]),
        )
        idxs = downsample_indices(len(pos_rows), 60)
        thumb_points = [
            {
                "lat": float(pos_rows[i]["latitude"]),
                "lon": float(pos_rows[i]["longitude"]),
                "speed": round(float(pos_rows[i]["speed"] or 0.0), 1),
            }
            for i in idxs
            if pos_rows[i]["latitude"] is not None and pos_rows[i]["longitude"] is not None
        ]

        slat = float(row["start_lat"]) if row["start_lat"] is not None else None
        slon = float(row["start_lon"]) if row["start_lon"] is not None else None
        elat = float(row["end_lat"]) if row["end_lat"] is not None else None
        elon = float(row["end_lon"]) if row["end_lon"] is not None else None
        cache_map = await load_address_cache_map(db.pool, [(slat, slon), (elat, elon)])
        s_addr, s_need, _ = _addr_lookup_with_geofence(cache_map, fences, slat, slon, row["start_address"])
        e_addr, e_need, _ = _addr_lookup_with_geofence(cache_map, fences, elat, elon, row["end_address"])

        dist = float(row["distance"] or 0.0)
        s_range = row["start_rated_range_km"] if row["start_rated_range_km"] is not None else row["start_ideal_range_km"]
        e_range = row["end_rated_range_km"] if row["end_rated_range_km"] is not None else row["end_ideal_range_km"]
        range_used = max(0.0, float(s_range) - float(e_range)) if (s_range is not None and e_range is not None) else 0.0
        energy = range_used * eff
        wh_per_km = int(round(energy * 1000.0 / dist)) if (dist > 0 and energy > 0) else None
        kwh_per_100km = round(energy * 100.0 / dist, 1) if (dist > 0 and energy > 0) else None

        drive_payload = {
            "drive_id": int(row["id"]),
            "start_date": to_utc_aware(row["start_date"]).isoformat(),  # type: ignore[union-attr]
            "end_date": to_utc_aware(row["end_date"]).isoformat(),  # type: ignore[union-attr]
            "duration_min": round(float(row["duration_min"] or 0.0), 1),
            "distance_km": round(dist, 1),
            "efficiency_wh_km": wh_per_km,
            "efficiency_kwh_100km": kwh_per_100km,
            "start_address": s_addr,
            "end_address": e_addr,
            "start_lat": slat,
            "start_lon": slon,
            "end_lat": elat,
            "end_lon": elon,
            "needs_geocode": s_need or e_need,
            "route_points": thumb_points,
        }

    # Latest charging session for `最近充电` card
    c_row = await db.pool.fetchrow(
        """
        SELECT
            c.id, c.start_date, c.end_date, c.duration_min,
            c.charge_energy_added, c.start_battery_level, c.end_battery_level,
            c.start_rated_range_km, c.end_rated_range_km,
            c.start_ideal_range_km, c.end_ideal_range_km,
            p.latitude AS lat, p.longitude AS lon,
            a.display_name AS address
        FROM charging_processes c
        LEFT JOIN positions p ON p.id = c.position_id
        LEFT JOIN addresses a ON a.id = c.address_id
        WHERE c.car_id = $1
        ORDER BY c.start_date DESC
        LIMIT 1
        """,
        cid,
    )
    charge_payload: Optional[Dict[str, Any]] = None
    if c_row:
        pwr_rows = await db.pool.fetch(
            "SELECT charger_power FROM charges WHERE charging_process_id = $1 AND charger_power IS NOT NULL ORDER BY date ASC",
            int(c_row["id"]),
        )
        all_pwrs = [float(pr["charger_power"]) for pr in pwr_rows]
        p_idxs = downsample_indices(len(all_pwrs), 48)
        power_points = [round(all_pwrs[i], 1) for i in p_idxs]
        max_power = int(round(max(all_pwrs))) if all_pwrs else None

        clat = float(c_row["lat"]) if c_row["lat"] is not None else None
        clon = float(c_row["lon"]) if c_row["lon"] is not None else None
        c_cache = await load_address_cache_map(db.pool, [(clat, clon)])
        c_addr, _ = _addr_lookup(c_cache, clat, clon, c_row["address"])
        cs_range = c_row["start_rated_range_km"] if c_row["start_rated_range_km"] is not None else c_row["start_ideal_range_km"]
        ce_range = c_row["end_rated_range_km"] if c_row["end_rated_range_km"] is not None else c_row["end_ideal_range_km"]

        charge_payload = {
            "charge_id": int(c_row["id"]),
            "start_date": to_utc_aware(c_row["start_date"]).isoformat(),  # type: ignore[union-attr]
            "end_date": to_utc_aware(c_row["end_date"]).isoformat() if c_row["end_date"] else None,  # type: ignore[union-attr]
            "is_ongoing": c_row["end_date"] is None,
            "duration_min": round(float(c_row["duration_min"] or 0.0), 1),
            "start_soc": int(c_row["start_battery_level"]) if c_row["start_battery_level"] is not None else None,
            "end_soc": int(c_row["end_battery_level"]) if c_row["end_battery_level"] is not None else None,
            "start_range_km": int(round(float(cs_range))) if cs_range is not None else None,
            "end_range_km": int(round(float(ce_range))) if ce_range is not None else None,
            "max_power_kw": max_power,
            "energy_added_kwh": round(float(c_row["charge_energy_added"] or 0.0), 1),
            "address": c_addr,
            "power_points": power_points,
        }

    suggested_station = await _find_suggested_station(cid)
    return {
        "drive": drive_payload,
        "charge": charge_payload,
        "suggested_station": suggested_station,
    }


@router.get("/records/timeline")
async def get_timeline(
    car_id: Optional[int] = Query(default=None),
    type: Literal["all", "drive", "charge", "parking"] = Query(default="all"),
    period: Optional[str] = Query(default="30d"),
    start_date: Optional[str] = Query(default=None),
    end_date: Optional[str] = Query(default=None),
    category: Optional[Literal["commute", "personal", "travel"]] = Query(default=None),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
) -> Dict[str, Any]:
    cid = await resolve_car_id(db.pool, car_id)
    eff, _ = await get_car_efficiency(db.pool, cid)
    fences = await load_parking_geofences(db.pool)
    s_dt, e_dt = parse_period_bounds(period, start_date, end_date)

    items: List[Dict[str, Any]] = []
    if category is not None:
        items.extend(await _fetch_drive_items(cid, s_dt, e_dt, category, eff, fences))
    else:
        if type in ("all", "drive"):
            items.extend(await _fetch_drive_items(cid, s_dt, e_dt, None, eff, fences))
        if type in ("all", "charge"):
            items.extend(await _fetch_charge_items(cid, s_dt, e_dt))
        if type in ("all", "parking"):
            items.extend(await _fetch_parking_items(cid, s_dt, e_dt, eff, fences))

    items.sort(key=lambda x: x["start_date"], reverse=True)
    total = len(items)
    offset = (page - 1) * page_size
    page_items = items[offset : offset + page_size]

    return {
        "page": page,
        "page_size": page_size,
        "total": total,
        "has_more": (offset + page_size) < total,
        "items": page_items,
    }


@router.get("/records/day")
async def get_day_records(
    date: str = Query(..., description="YYYY-MM-DD in local timezone"),
    car_id: Optional[int] = Query(default=None),
) -> Dict[str, Any]:
    try:
        day_local = datetime.strptime(date, "%Y-%m-%d").replace(tzinfo=local_tz())
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid date format; expected YYYY-MM-DD")

    s_dt = day_local.astimezone(timezone.utc)
    e_dt = (day_local + timedelta(days=1) - timedelta(seconds=1)).astimezone(timezone.utc)
    cid = await resolve_car_id(db.pool, car_id)
    eff, _ = await get_car_efficiency(db.pool, cid)

    drives = await _fetch_drive_items(cid, s_dt, e_dt, None, eff)
    parkings = await _fetch_parking_items(cid, s_dt, e_dt, eff)
    items = sorted(drives + parkings, key=lambda x: x["start_date"], reverse=True)
    total_dist = round(sum(float(d["distance_km"]) for d in drives), 1)
    return {"date": date, "total_distance_km": total_dist, "items": items}


@router.get("/parkings/recent")
async def get_recent_parkings_for_fees(
    car_id: Optional[int] = Query(default=None),
    period: Optional[str] = Query(default="30d"),
    limit: int = Query(default=20, ge=1, le=50),
) -> Dict[str, Any]:
    cid = await resolve_car_id(db.pool, car_id)
    eff, _ = await get_car_efficiency(db.pool, cid)
    s_dt, e_dt = parse_period_bounds(period, None, None)
    items = await _fetch_parking_items(cid, s_dt, e_dt, eff)
    completed = [p for p in items if not p["is_ongoing"]]
    completed.sort(key=lambda x: x["start_date"], reverse=True)
    return {"items": completed[:limit]}
