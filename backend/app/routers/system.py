from __future__ import annotations

from typing import List

from fastapi import APIRouter, Depends, Request

from app.auth import verify_bearer_token
from app.config import settings
from app.db import db
from app.schemas import AddressCacheRequest, CarItem, GenericOkResponse, HealthResponse
from app.services.geocoder import AddressResolver
from app.services.repository import to_utc_aware

router = APIRouter(tags=["system"], dependencies=[Depends(verify_bearer_token)])


@router.get("/health", response_model=HealthResponse)
async def health_check(request: Request) -> HealthResponse:
    city_index = request.app.state.city_index
    db_ok = False
    tm_ready = False
    latest_pos = None
    try:
        db_ok = bool(await db.pool.fetchval("SELECT 1"))
        tm_ready = bool(
            await db.pool.fetchval(
                "SELECT to_regclass('public.drives') IS NOT NULL "
                "AND to_regclass('public.positions') IS NOT NULL "
                "AND to_regclass('public.cars') IS NOT NULL"
            )
        )
        if tm_ready:
            latest_pos = to_utc_aware(await db.pool.fetchval("SELECT MAX(date) FROM positions"))
    except Exception:
        db_ok = False
    return HealthResponse(
        status="ok" if db_ok else "degraded",
        database_connected=db_ok,
        teslamate_tables_ready=tm_ready,
        latest_position_at=latest_pos,
        city_index_source=city_index.source_name,
        city_index_count=city_index.city_count,
    )


@router.get("/cars", response_model=List[CarItem])
async def list_cars() -> List[CarItem]:
    rows = await db.pool.fetch("SELECT id, name, model, trim_badging, efficiency FROM cars ORDER BY id ASC")
    items: List[CarItem] = []
    for r in rows:
        eff = r["efficiency"]
        if eff is not None and float(eff) > 0:
            eff_val = float(eff)
            source = "calibrated"
        else:
            eff_val = float(settings.default_efficiency_kwh_per_km)
            source = "default"
        items.append(
            CarItem(
                id=int(r["id"]),
                name=r["name"] or f"Tesla #{r['id']}",
                model=r["model"],
                trim_badging=r["trim_badging"],
                efficiency_kwh_per_km=round(eff_val, 4),
                efficiency_source=source,  # type: ignore[arg-type]
            )
        )
    return items


@router.post("/addresses/cache", response_model=GenericOkResponse)
async def save_address_cache(payload: AddressCacheRequest) -> GenericOkResponse:
    resolver = AddressResolver(db.pool)
    saved = await resolver.save_cache(
        lat=payload.latitude,
        lon=payload.longitude,
        short_name=payload.short_name,
        full_address=payload.full_address,
        source=payload.source,
    )
    return GenericOkResponse(message="address cached" if saved else "address ignored (non-cjk in china)")
