from __future__ import annotations

from typing import Any, Dict, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request

from app.auth import verify_bearer_token
from app.db import db
from app.schemas import BatchTagRequest, GenericOkResponse
from app.services.analytics import PositionPoint, analyze_drive_positions
from app.services.elevation import ElevationEnricher
from app.services.geo import CityIndex, shorten_cn_address
from app.services.geocoder import AddressResolver
from app.services.repository import (
    detect_home_city,
    get_car_efficiency,
    get_global_avg_price,
    load_active_charging_station_rules,
    load_parking_geofences,
    load_saved_places,
    match_charging_station_rule,
    match_parking_geofence,
    match_saved_place,
    sync_untagged_drives,
    to_utc_aware,
)

router = APIRouter(tags=["drives"], dependencies=[Depends(verify_bearer_token)])


@router.post("/drives/tags/batch", response_model=GenericOkResponse)
async def batch_tag_drives(payload: BatchTagRequest) -> GenericOkResponse:
    async with db.pool.acquire() as conn:
        if payload.category is None:
            await conn.executemany(
                """
                INSERT INTO app_drive_tags (drive_id, category, is_manual, updated_at)
                VALUES ($1, NULL, TRUE, NOW())
                ON CONFLICT (drive_id) DO UPDATE SET
                    category = NULL,
                    is_manual = TRUE,
                    updated_at = NOW()
                """,
                [(did,) for did in payload.drive_ids],
            )
            return GenericOkResponse(
                message="tags cleared",
                data={"count": len(payload.drive_ids), "category": None},
            )
        await conn.executemany(
            """
            INSERT INTO app_drive_tags (drive_id, category, is_manual, updated_at)
            VALUES ($1, $2, TRUE, NOW())
            ON CONFLICT (drive_id) DO UPDATE SET
                category = EXCLUDED.category,
                is_manual = TRUE,
                updated_at = NOW()
            """,
            [(did, payload.category) for did in payload.drive_ids],
        )
    return GenericOkResponse(
        message="tags updated",
        data={"count": len(payload.drive_ids), "category": payload.category},
    )


@router.get("/drives/{drive_id}")
async def get_drive_detail(
    drive_id: int,
    request: Request,
    enrich_elevation: bool = Query(default=True),
) -> Dict[str, Any]:
    await sync_untagged_drives(db.pool)
    row = await db.pool.fetchrow(
        """
        SELECT
            d.id, d.car_id, d.start_date, d.end_date, d.distance, d.duration_min,
            d.start_rated_range_km, d.end_rated_range_km,
            d.start_ideal_range_km, d.end_ideal_range_km,
            d.outside_temp_avg, d.inside_temp_avg,
            sp.latitude AS start_lat, sp.longitude AS start_lon,
            ep.latitude AS end_lat, ep.longitude AS end_lon,
            sp.battery_level AS start_soc, ep.battery_level AS end_soc,
            sa.display_name AS start_address, ea.display_name AS end_address,
            t.category,
            c.name AS car_name, c.model AS car_model, c.trim_badging AS car_trim
        FROM drives d
        LEFT JOIN positions sp ON sp.id = d.start_position_id
        LEFT JOIN positions ep ON ep.id = d.end_position_id
        LEFT JOIN addresses sa ON sa.id = d.start_address_id
        LEFT JOIN addresses ea ON ea.id = d.end_address_id
        LEFT JOIN app_drive_tags t ON t.drive_id = d.id
        LEFT JOIN cars c ON c.id = d.car_id
        WHERE d.id = $1
        """,
        drive_id,
    )
    if not row:
        raise HTTPException(status_code=404, detail="Drive not found")

    car_id = int(row["car_id"])
    eff, eff_source = await get_car_efficiency(db.pool, car_id)
    avg_price = await get_global_avg_price(db.pool, car_id)

    pos_rows = await db.pool.fetch(
        """
        SELECT
            date, latitude, longitude, speed, power, elevation,
            battery_level, rated_battery_range_km, outside_temp, inside_temp, is_climate_on
        FROM positions
        WHERE drive_id = $1
        ORDER BY date ASC
        """,
        drive_id,
    )

    points = [
        PositionPoint(
            ts=to_utc_aware(p["date"]),  # type: ignore[arg-type]
            lat=float(p["latitude"]) if p["latitude"] is not None else None,
            lon=float(p["longitude"]) if p["longitude"] is not None else None,
            speed=float(p["speed"]) if p["speed"] is not None else None,
            power=float(p["power"]) if p["power"] is not None else None,
            elevation=float(p["elevation"]) if p["elevation"] is not None else None,
            battery_level=int(p["battery_level"]) if p["battery_level"] is not None else None,
            rated_range_km=float(p["rated_battery_range_km"]) if p["rated_battery_range_km"] is not None else None,
            outside_temp=float(p["outside_temp"]) if p["outside_temp"] is not None else None,
            inside_temp=float(p["inside_temp"]) if p["inside_temp"] is not None else None,
            is_climate_on=bool(p["is_climate_on"]),
        )
        for p in pos_rows
    ]

    # Elevation fallback if positions.elevation is mostly missing
    cached_elevs = None
    valid_elev_count = sum(1 for p in points if p.elevation is not None)
    if enrich_elevation and points and valid_elev_count < max(2, int(len(points) * 0.2)):
        coords = [(p.lat, p.lon) for p in points if p.lat is not None and p.lon is not None]
        cached_elevs = await ElevationEnricher(db.pool).get_or_fetch(drive_id, coords)

    s_range = row["start_rated_range_km"] if row["start_rated_range_km"] is not None else row["start_ideal_range_km"]
    e_range = row["end_rated_range_km"] if row["end_rated_range_km"] is not None else row["end_ideal_range_km"]
    range_used = max(0.0, float(s_range) - float(e_range)) if (s_range is not None and e_range is not None) else 0.0

    analysis = analyze_drive_positions(
        points=points,
        distance_km=float(row["distance"] or 0.0),
        rated_range_used_km=range_used,
        efficiency_kwh_per_km=eff,
        avg_price=avg_price,
        cached_elevations=cached_elevs,
    )

    resolver = AddressResolver(db.pool)
    slat = float(row["start_lat"]) if row["start_lat"] is not None else None
    slon = float(row["start_lon"]) if row["start_lon"] is not None else None
    elat = float(row["end_lat"]) if row["end_lat"] is not None else None
    elon = float(row["end_lon"]) if row["end_lon"] is not None else None
    s_addr, s_full, s_need = await resolver.resolve(slat, slon, row["start_address"])
    e_addr, e_full, e_need = await resolver.resolve(elat, elon, row["end_address"])
    saved_places = await load_saved_places(db.pool)
    fences = await load_parking_geofences(db.pool)
    station_rules = await load_active_charging_station_rules(db.pool)
    city_index: Optional[CityIndex] = getattr(request.app.state, "city_index", None)
    home_city = await detect_home_city(db.pool, car_id, city_index)
    if s_place := match_saved_place(slat, slon, saved_places):
        s_addr = str(s_place["name"])
        s_need = False
    elif s_fence := match_parking_geofence(slat, slon, fences):
        s_addr = str(s_fence["name"])
        s_need = False
    elif s_station := match_charging_station_rule(slat, slon, station_rules):
        s_addr = str(s_station["name"])
        s_need = False
    else:
        s_city = city_index.match_city(slat, slon) if (city_index is not None and slat is not None and slon is not None) else None
        s_addr = shorten_cn_address(s_addr, city=s_city, home_city=home_city)
    if e_place := match_saved_place(elat, elon, saved_places):
        e_addr = str(e_place["name"])
        e_need = False
    elif e_fence := match_parking_geofence(elat, elon, fences):
        e_addr = str(e_fence["name"])
        e_need = False
    elif e_station := match_charging_station_rule(elat, elon, station_rules):
        e_addr = str(e_station["name"])
        e_need = False
    else:
        e_city = city_index.match_city(elat, elon) if (city_index is not None and elat is not None and elon is not None) else None
        e_addr = shorten_cn_address(e_addr, city=e_city, home_city=home_city)

    return {
        "drive_id": int(row["id"]),
        "car_name": row["car_name"] or "Tesla",
        "car_model": row["car_model"],
        "car_trim": row["car_trim"],
        "start_date": to_utc_aware(row["start_date"]).isoformat(),  # type: ignore[union-attr]
        "end_date": to_utc_aware(row["end_date"]).isoformat() if row["end_date"] else None,  # type: ignore[union-attr]
        "duration_min": round(float(row["duration_min"] or 0.0), 1),
        "distance_km": round(float(row["distance"] or 0.0), 1),
        "category": row["category"],
        "start_address": s_addr,
        "start_full_address": s_full,
        "end_address": e_addr,
        "end_full_address": e_full,
        "start_lat": slat,
        "start_lon": slon,
        "end_lat": elat,
        "end_lon": elon,
        "needs_geocode": s_need or e_need,
        "start_battery_level": int(row["start_soc"]) if row["start_soc"] is not None else None,
        "end_battery_level": int(row["end_soc"]) if row["end_soc"] is not None else None,
        "start_range_km": round(float(s_range), 0) if s_range is not None else None,
        "end_range_km": round(float(e_range), 0) if e_range is not None else None,
        "range_used_km": round(range_used, 1),
        "outside_temp_avg": round(float(row["outside_temp_avg"]), 1) if row["outside_temp_avg"] is not None else None,
        "inside_temp_avg": round(float(row["inside_temp_avg"]), 1) if row["inside_temp_avg"] is not None else None,
        "efficiency_source": eff_source,
        "avg_electricity_price": avg_price,
        **analysis,
    }
