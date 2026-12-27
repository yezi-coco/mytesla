from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional

from fastapi import APIRouter, Depends, HTTPException, Request

from app.auth import verify_bearer_token
from app.config import settings
from app.db import db
from app.schemas import FeeUpdateRequest, GenericOkResponse
from app.services.analytics import PositionPoint
from app.services.geo import CityIndex, shorten_cn_address
from app.services.geocoder import AddressResolver
from app.services.parking import (
    StateSlice,
    build_sleep_gantt,
    compute_climate_minutes,
    derive_parking_windows,
)
from app.services.pricing import resolve_parking_fee_state
from app.services.repository import (
    detect_home_city,
    load_active_charging_station_rules,
    load_activity_windows,
    load_parking_geofences,
    load_saved_places,
    local_tz,
    match_charging_station_rule,
    match_parking_geofence,
    match_saved_place,
    to_utc_aware,
    to_utc_naive,
)

router = APIRouter(tags=["parkings"], dependencies=[Depends(verify_bearer_token)])


def _parse_parking_key(parking_key: str) -> tuple[int, datetime]:
    parts = parking_key.split("_")
    if len(parts) != 2:
        raise HTTPException(status_code=400, detail="Invalid parking_key format")
    try:
        car_id = int(parts[0])
        epoch_sec = int(parts[1])
        return car_id, datetime.fromtimestamp(epoch_sec, tz=timezone.utc)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid parking_key values")


@router.get("/parking/{parking_key}")
async def get_parking_detail(parking_key: str, request: Request) -> Dict[str, Any]:
    car_id, start_ts = _parse_parking_key(parking_key)
    now = datetime.now(timezone.utc)
    activities = await load_activity_windows(
        db.pool,
        car_id,
        start_ts - timedelta(days=2),
        start_ts + timedelta(days=7),
    )
    windows = derive_parking_windows(
        car_id=car_id,
        activities=activities,
        now=now,
        min_duration_min=settings.min_parking_minutes,
        include_ongoing=True,
    )
    target = next((w for w in windows if w.parking_key == parking_key), None)
    if target is None:
        raise HTTPException(status_code=404, detail="Parking record not found")

    window_end = target.end_date or now

    # Fetch states overlapping [start_date, window_end]
    state_rows = await db.pool.fetch(
        """
        SELECT state, start_date, end_date
        FROM states
        WHERE car_id = $1
          AND start_date <= $3
          AND (end_date IS NULL OR end_date >= $2)
        ORDER BY start_date ASC
        """,
        car_id,
        to_utc_naive(target.start_date),
        to_utc_naive(window_end),
    )
    states = [
        StateSlice(
            state=r["state"],
            start_date=to_utc_aware(r["start_date"]),  # type: ignore[arg-type]
            end_date=to_utc_aware(r["end_date"]),
        )
        for r in state_rows
    ]
    gantt = build_sleep_gantt(target.start_date, window_end, states)

    # Fetch climate & outside temperature samples during parking (no sentry_mode in TeslaMate positions)
    pos_rows = await db.pool.fetch(
        """
        SELECT date, outside_temp, is_climate_on
        FROM positions
        WHERE car_id = $1 AND date >= $2 AND date <= $3
        ORDER BY date ASC
        """,
        car_id,
        to_utc_naive(target.start_date),
        to_utc_naive(window_end),
    )
    pos_points = [
        PositionPoint(
            ts=to_utc_aware(r["date"]),  # type: ignore[arg-type]
            outside_temp=float(r["outside_temp"]) if r["outside_temp"] is not None else None,
            is_climate_on=bool(r["is_climate_on"]),
        )
        for r in pos_rows
    ]
    climate_min = compute_climate_minutes(pos_points)
    temps = [p.outside_temp for p in pos_points if p.outside_temp is not None]
    temp_start = temps[0] if temps else target.start_outside_temp
    temp_end = temps[-1] if temps else target.end_outside_temp

    fee_row = await db.pool.fetchrow(
        "SELECT fee_amount, is_manual, geofence_id FROM app_parking_records WHERE parking_key = $1",
        parking_key,
    )
    fences = await load_parking_geofences(db.pool)
    matched_fence = match_parking_geofence(target.latitude, target.longitude, fences)
    daily_already_charged = False
    if matched_fence is not None and float(matched_fence.get("daily_fee") or 0.0) > 0:
        tz = local_tz()
        local_day_start = target.start_date.astimezone(tz).replace(hour=0, minute=0, second=0, microsecond=0)
        day_start_utc = local_day_start.astimezone(timezone.utc)
        day_end_utc = (local_day_start + timedelta(days=1)).astimezone(timezone.utc)
        other_charged = await db.pool.fetchval(
            """
            SELECT COUNT(*) FROM app_parking_records
            WHERE car_id = $1 AND geofence_id = $2
              AND start_date >= $3 AND start_date < $4
              AND parking_key <> $5
              AND fee_amount > 0
            """,
            car_id,
            int(matched_fence["id"]),
            day_start_utc,
            day_end_utc,
            parking_key,
        )
        if int(other_charged or 0) > 0:
            daily_already_charged = True
        else:
            free_min = int(matched_fence.get("free_minutes") or 0)
            target_day = local_day_start.date()
            for other_w in windows:
                if other_w.parking_key == parking_key or other_w.start_date >= target.start_date:
                    continue
                if other_w.start_date.astimezone(tz).date() != target_day:
                    continue
                other_fence = match_parking_geofence(other_w.latitude, other_w.longitude, fences)
                if other_fence is not None and int(other_fence["id"]) == int(matched_fence["id"]):
                    if other_w.duration_min > free_min or (other_w.is_ongoing and free_min == 0):
                        daily_already_charged = True
                        break

    fee_status, fee_amount, is_manual, fence_id, fence_name, monthly_fee = resolve_parking_fee_state(
        duration_min=target.duration_min,
        is_ongoing=target.is_ongoing,
        fee_row=dict(fee_row) if fee_row else None,
        matched_fence=matched_fence,
        daily_already_charged=daily_already_charged,
    )

    resolver = AddressResolver(db.pool)
    short_addr, full_addr, need_geo = await resolver.resolve(target.latitude, target.longitude, target.address)
    saved_places = await load_saved_places(db.pool)
    station_rules = await load_active_charging_station_rules(db.pool)
    if matched_place := match_saved_place(target.latitude, target.longitude, saved_places):
        short_addr = str(matched_place["name"])
        need_geo = False
    elif fence_name:
        short_addr = fence_name
        need_geo = False
    elif matched_station := match_charging_station_rule(target.latitude, target.longitude, station_rules):
        short_addr = str(matched_station["name"])
        need_geo = False
    else:
        city_index: Optional[CityIndex] = getattr(request.app.state, "city_index", None)
        home_city = await detect_home_city(db.pool, car_id, city_index)
        matched_city = (
            city_index.match_city(target.latitude, target.longitude)
            if (city_index is not None and target.latitude is not None and target.longitude is not None)
            else None
        )
        short_addr = shorten_cn_address(short_addr, city=matched_city, home_city=home_city)

    range_loss = None
    soc_loss = None
    if not target.is_ongoing and target.start_rated_range_km is not None and target.end_rated_range_km is not None:
        range_loss = round(max(0.0, target.start_rated_range_km - target.end_rated_range_km), 1)
    if not target.is_ongoing and target.start_battery_level is not None and target.end_battery_level is not None:
        soc_loss = max(0, target.start_battery_level - target.end_battery_level)

    return {
        "parking_key": target.parking_key,
        "car_id": car_id,
        "start_date": target.start_date.isoformat(),
        "end_date": target.end_date.isoformat() if target.end_date else None,
        "is_ongoing": target.is_ongoing,
        "duration_min": target.duration_min,
        "address": short_addr,
        "full_address": full_addr,
        "lat": target.latitude,
        "lon": target.longitude,
        "needs_geocode": need_geo,
        "fee_amount": fee_amount,
        "fee_status": fee_status,
        "is_manual_fee": is_manual,
        "geofence_id": fence_id,
        "geofence_name": fence_name,
        "monthly_fee": monthly_fee,
        "range_loss_km": range_loss,
        "soc_loss_pct": soc_loss,
        "temp_start_c": round(float(temp_start), 1) if temp_start is not None else None,
        "temp_end_c": round(float(temp_end), 1) if temp_end is not None else None,
        "climate_minutes": climate_min,
        "sleep_gantt": gantt,
    }


@router.put("/parking/{parking_key}/fee", response_model=GenericOkResponse)
async def update_parking_fee(parking_key: str, payload: FeeUpdateRequest) -> GenericOkResponse:
    car_id, start_ts = _parse_parking_key(parking_key)
    await db.pool.execute(
        """
        INSERT INTO app_parking_records (
            parking_key, car_id, start_date, fee_amount, is_manual, updated_at
        ) VALUES ($1, $2, $3, $4, TRUE, NOW())
        ON CONFLICT (parking_key) DO UPDATE SET
            fee_amount = EXCLUDED.fee_amount,
            is_manual = TRUE,
            updated_at = NOW()
        """,
        parking_key,
        car_id,
        start_ts,
        round(payload.fee_amount, 2),
    )
    return GenericOkResponse(
        message="parking fee saved",
        data={"parking_key": parking_key, "fee_amount": round(payload.fee_amount, 2)},
    )
