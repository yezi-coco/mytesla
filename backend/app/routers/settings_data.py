from __future__ import annotations

import asyncio
import json
import logging
from datetime import datetime, timezone
from typing import Any, Dict, List, Literal, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request

logger = logging.getLogger(__name__)

from app.auth import verify_bearer_token
from app.config import settings
from app.db import db
from app.schemas import (
    CategorySummaryItem,
    ChargingStationRuleItem,
    ChargingStationRulePayload,
    GenericOkResponse,
    GeofenceItem,
    GeofencePayload,
    SavedPlaceItem,
    SavedPlacePayload,
    TariffSlotSchema,
)
from app.services.analytics import downsample_indices
from app.services.repository import (
    auto_classify_drives,
    load_saved_places,
    local_tz,
    recalculate_station_rule_charges,
    resolve_car_id,
    sync_untagged_drives,
    to_utc_naive,
)

router = APIRouter(tags=["settings"], dependencies=[Depends(verify_bearer_token)])


@router.get("/footprint")
async def get_footprint(
    request: Request,
    year: Optional[int] = Query(default=None),
    car_id: Optional[int] = Query(default=None),
) -> Dict[str, Any]:
    cid = await resolve_car_id(db.pool, car_id)
    city_index = request.app.state.city_index
    tz = local_tz()

    params: List[Any] = [cid]
    where = ["d.car_id = $1", "d.end_date IS NOT NULL"]
    if year is not None:
        s_dt = to_utc_naive(datetime(year, 1, 1, tzinfo=tz))
        e_dt = to_utc_naive(datetime(year + 1, 1, 1, tzinfo=tz))
        params.extend([s_dt, e_dt])
        where.append(f"d.start_date >= ${len(params)-1} AND d.start_date < ${len(params)}")

    summary_row = await db.pool.fetchrow(
        f"""
        SELECT
            COALESCE(SUM(d.distance), 0) AS total_distance_km,
            COUNT(DISTINCT (d.start_date AT TIME ZONE 'UTC' AT TIME ZONE '{settings.tz}')::date) AS active_days
        FROM drives d
        WHERE {' AND '.join(where)}
        """,
        *params,
    )

    drive_ids = await db.pool.fetch(
        f"SELECT d.id FROM drives d WHERE {' AND '.join(where)}",
        *params,
    )

    lit_cities: Dict[str, Dict[str, Any]] = {}
    corners = set()
    for dr in drive_ids:
        pts = await db.pool.fetch(
            "SELECT latitude, longitude FROM positions WHERE drive_id = $1 AND latitude IS NOT NULL AND longitude IS NOT NULL ORDER BY date ASC",
            int(dr["id"]),
        )
        # Corners (~1km rounded grid)
        for p in pts:
            corners.add((round(float(p["latitude"]), 2), round(float(p["longitude"]), 2)))
        # Match cities on downsampled points
        for i in downsample_indices(len(pts), 40):
            lat = float(pts[i]["latitude"])
            lon = float(pts[i]["longitude"])
            city_name = city_index.match_city(lat, lon)
            if city_name and city_name not in lit_cities:
                feat = city_index.get_city_feature(city_name)
                if feat is not None:
                    lit_cities[city_name] = {
                        "name": feat.name,
                        "adcode": feat.adcode,
                        "polygons": feat.polygons,
                    }

    return {
        "year": year,
        "lit_city_count": len(lit_cities),
        "lit_corner_count": len(corners),
        "active_days": int(summary_row["active_days"] or 0),
        "total_distance_km": round(float(summary_row["total_distance_km"] or 0.0), 1),
        "cities": list(lit_cities.values()),
    }


@router.get("/categories/summary", response_model=List[CategorySummaryItem])
async def get_categories_summary() -> List[CategorySummaryItem]:
    await sync_untagged_drives(db.pool)
    rows = await db.pool.fetch(
        "SELECT category, COUNT(*) AS cnt FROM app_drive_tags WHERE category IS NOT NULL GROUP BY category"
    )
    counts = {r["category"]: int(r["cnt"]) for r in rows}
    return [
        CategorySummaryItem(category="commute", label="通勤", count=counts.get("commute", 0)),
        CategorySummaryItem(category="personal", label="个人", count=counts.get("personal", 0)),
        CategorySummaryItem(category="travel", label="旅游", count=counts.get("travel", 0)),
    ]


@router.get("/geofences", response_model=List[GeofenceItem])
async def list_geofences() -> List[GeofenceItem]:
    rows = await db.pool.fetch("SELECT * FROM app_parking_geofences ORDER BY id ASC")
    return [
        GeofenceItem(
            id=int(r["id"]),
            name=r["name"],
            latitude=float(r["latitude"]),
            longitude=float(r["longitude"]),
            radius_m=int(r["radius_m"]),
            free_minutes=int(r["free_minutes"]),
            unit_minutes=int(r["unit_minutes"]),
            rate_per_unit=float(r["rate_per_unit"]),
            fixed_fee=float(r["fixed_fee"]),
            cap_fee=float(r["cap_fee"]),
            daily_fee=float(r["daily_fee"] if r["daily_fee"] is not None else 0.0),
            monthly_fee=float(r["monthly_fee"]),
            created_at=r["created_at"],
            updated_at=r["updated_at"],
        )
        for r in rows
    ]


@router.post("/geofences", response_model=GeofenceItem)
async def create_geofence(request: Request, payload: GeofencePayload) -> GeofenceItem:
    r = await db.pool.fetchrow(
        """
        INSERT INTO app_parking_geofences (
            name, latitude, longitude, radius_m,
            free_minutes, unit_minutes, rate_per_unit, fixed_fee, cap_fee, daily_fee, monthly_fee
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)
        RETURNING *
        """,
        payload.name,
        payload.latitude,
        payload.longitude,
        payload.radius_m,
        payload.free_minutes,
        payload.unit_minutes,
        payload.rate_per_unit,
        payload.fixed_fee,
        payload.cap_fee,
        payload.daily_fee,
        payload.monthly_fee,
    )
    if getattr(request.app.state, "sweeper", None) is not None:
        try:
            await request.app.state.sweeper.sweep_parking_geofences_window(
                lookback_days=30,
                reset_geofence_id=int(r["id"]),
            )
        except Exception as exc:
            logger.warning("Geofence %s recalculation failed: %s", r["id"], exc)
    return GeofenceItem(
        id=int(r["id"]),
        name=r["name"],
        latitude=float(r["latitude"]),
        longitude=float(r["longitude"]),
        radius_m=int(r["radius_m"]),
        free_minutes=int(r["free_minutes"]),
        unit_minutes=int(r["unit_minutes"]),
        rate_per_unit=float(r["rate_per_unit"]),
        fixed_fee=float(r["fixed_fee"]),
        cap_fee=float(r["cap_fee"]),
        daily_fee=float(r["daily_fee"] if r["daily_fee"] is not None else 0.0),
        monthly_fee=float(r["monthly_fee"]),
        created_at=r["created_at"],
        updated_at=r["updated_at"],
    )


@router.put("/geofences/{geofence_id}", response_model=GeofenceItem)
async def update_geofence(request: Request, geofence_id: int, payload: GeofencePayload) -> GeofenceItem:
    r = await db.pool.fetchrow(
        """
        UPDATE app_parking_geofences SET
            name=$1, latitude=$2, longitude=$3, radius_m=$4,
            free_minutes=$5, unit_minutes=$6, rate_per_unit=$7,
            fixed_fee=$8, cap_fee=$9, daily_fee=$10, monthly_fee=$11, updated_at=NOW()
        WHERE id=$12
        RETURNING *
        """,
        payload.name,
        payload.latitude,
        payload.longitude,
        payload.radius_m,
        payload.free_minutes,
        payload.unit_minutes,
        payload.rate_per_unit,
        payload.fixed_fee,
        payload.cap_fee,
        payload.daily_fee,
        payload.monthly_fee,
        geofence_id,
    )
    if not r:
        raise HTTPException(status_code=404, detail="Geofence not found")
    if getattr(request.app.state, "sweeper", None) is not None:
        try:
            await request.app.state.sweeper.sweep_parking_geofences_window(
                lookback_days=30,
                reset_geofence_id=int(r["id"]),
            )
        except Exception as exc:
            logger.warning("Geofence %s recalculation failed: %s", r["id"], exc)
    return GeofenceItem(
        id=int(r["id"]),
        name=r["name"],
        latitude=float(r["latitude"]),
        longitude=float(r["longitude"]),
        radius_m=int(r["radius_m"]),
        free_minutes=int(r["free_minutes"]),
        unit_minutes=int(r["unit_minutes"]),
        rate_per_unit=float(r["rate_per_unit"]),
        fixed_fee=float(r["fixed_fee"]),
        cap_fee=float(r["cap_fee"]),
        daily_fee=float(r["daily_fee"] if r["daily_fee"] is not None else 0.0),
        monthly_fee=float(r["monthly_fee"]),
        created_at=r["created_at"],
        updated_at=r["updated_at"],
    )


@router.delete("/geofences/{geofence_id}", response_model=GenericOkResponse)
async def delete_geofence(geofence_id: int) -> GenericOkResponse:
    # Historical settled fees in app_parking_records are preserved (geofence_id SET NULL).
    result = await db.pool.execute("DELETE FROM app_parking_geofences WHERE id = $1", geofence_id)
    if result == "DELETE 0":
        raise HTTPException(status_code=404, detail="Geofence not found")
    return GenericOkResponse(message="geofence deleted", data={"id": geofence_id})


def _row_to_station_item(r: Any) -> ChargingStationRuleItem:
    raw_slots = r["slots_json"]
    if isinstance(raw_slots, str):
        raw_slots = json.loads(raw_slots)
    slots = [TariffSlotSchema(**s) for s in (raw_slots or [])]
    return ChargingStationRuleItem(
        id=int(r["id"]),
        name=r["name"],
        latitude=float(r["latitude"]),
        longitude=float(r["longitude"]),
        radius_m=int(r["radius_m"]),
        slots=slots,
        created_at=r["created_at"],
        updated_at=r["updated_at"],
    )


@router.get("/charging-stations", response_model=List[ChargingStationRuleItem])
async def list_charging_stations() -> List[ChargingStationRuleItem]:
    rows = await db.pool.fetch(
        "SELECT * FROM app_charging_station_rules WHERE is_dismissed = FALSE ORDER BY id ASC"
    )
    return [_row_to_station_item(r) for r in rows]


@router.post("/charging-stations", response_model=ChargingStationRuleItem)
async def create_charging_station(payload: ChargingStationRulePayload) -> ChargingStationRuleItem:
    slots_json = json.dumps([s.model_dump() for s in payload.slots], ensure_ascii=False)
    r = await db.pool.fetchrow(
        """
        INSERT INTO app_charging_station_rules (name, latitude, longitude, radius_m, slots_json, is_dismissed)
        VALUES ($1, $2, $3, $4, $5::jsonb, FALSE)
        RETURNING *
        """,
        payload.name,
        payload.latitude,
        payload.longitude,
        payload.radius_m,
        slots_json,
    )
    if payload.recalculate_history:
        await recalculate_station_rule_charges(db.pool, int(r["id"]))
    return _row_to_station_item(r)


@router.put("/charging-stations/{rule_id}", response_model=ChargingStationRuleItem)
async def update_charging_station(rule_id: int, payload: ChargingStationRulePayload) -> ChargingStationRuleItem:
    slots_json = json.dumps([s.model_dump() for s in payload.slots], ensure_ascii=False)
    r = await db.pool.fetchrow(
        """
        UPDATE app_charging_station_rules SET
            name=$1, latitude=$2, longitude=$3, radius_m=$4,
            slots_json=$5::jsonb, is_dismissed=FALSE, updated_at=NOW()
        WHERE id=$6
        RETURNING *
        """,
        payload.name,
        payload.latitude,
        payload.longitude,
        payload.radius_m,
        slots_json,
        rule_id,
    )
    if not r:
        raise HTTPException(status_code=404, detail="Charging station rule not found")
    if payload.recalculate_history:
        await recalculate_station_rule_charges(db.pool, int(r["id"]))
    return _row_to_station_item(r)


@router.delete("/charging-stations/{rule_id}", response_model=GenericOkResponse)
async def delete_charging_station(rule_id: int) -> GenericOkResponse:
    result = await db.pool.execute("DELETE FROM app_charging_station_rules WHERE id = $1", rule_id)
    if result == "DELETE 0":
        raise HTTPException(status_code=404, detail="Charging station rule not found")
    return GenericOkResponse(message="charging station deleted", data={"id": rule_id})


@router.get("/settings/saved-places", response_model=List[SavedPlaceItem])
async def list_saved_places() -> List[SavedPlaceItem]:
    rows = await load_saved_places(db.pool)
    return [
        SavedPlaceItem(
            place_key=r["place_key"],
            name=r["name"],
            address=r["address"] or "",
            latitude=float(r["latitude"]),
            longitude=float(r["longitude"]),
            radius_m=int(r["radius_m"]),
            updated_at=r["updated_at"],
        )
        for r in rows
    ]


@router.put("/settings/saved-places/{place_key}", response_model=SavedPlaceItem)
async def upsert_saved_place(
    place_key: Literal["home", "work"],
    payload: SavedPlacePayload,
) -> SavedPlaceItem:
    default_name = "家" if place_key == "home" else "公司"
    name = (payload.name or "").strip() or default_name
    address = (payload.address or "").strip()
    r = await db.pool.fetchrow(
        """
        INSERT INTO app_saved_places (place_key, name, address, latitude, longitude, radius_m, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, NOW())
        ON CONFLICT (place_key) DO UPDATE SET
            name = EXCLUDED.name,
            address = EXCLUDED.address,
            latitude = EXCLUDED.latitude,
            longitude = EXCLUDED.longitude,
            radius_m = EXCLUDED.radius_m,
            updated_at = NOW()
        RETURNING place_key, name, address, latitude, longitude, radius_m, updated_at
        """,
        place_key,
        name,
        address,
        payload.latitude,
        payload.longitude,
        payload.radius_m,
    )
    await auto_classify_drives(db.pool, since_utc=None)
    return SavedPlaceItem(
        place_key=r["place_key"],
        name=r["name"],
        address=r["address"] or "",
        latitude=float(r["latitude"]),
        longitude=float(r["longitude"]),
        radius_m=int(r["radius_m"]),
        updated_at=r["updated_at"],
    )


@router.delete("/settings/saved-places/{place_key}", response_model=GenericOkResponse)
async def delete_saved_place(place_key: Literal["home", "work"]) -> GenericOkResponse:
    await db.pool.execute("DELETE FROM app_saved_places WHERE place_key = $1", place_key)
    await auto_classify_drives(db.pool, since_utc=None)
    return GenericOkResponse(message="saved place cleared", data={"place_key": place_key})
