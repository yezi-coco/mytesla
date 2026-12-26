"""Dual-path Chinese reverse geocoding cache: Amap Web API or iOS CLGeocoder write-back."""

from __future__ import annotations

import logging
from typing import Dict, Optional, Tuple

import asyncpg
import httpx

from app.config import settings
from app.services.geo import geo_cache_key, is_valid_cached_address, wgs84_to_gcj02

logger = logging.getLogger(__name__)


class AddressResolver:
    def __init__(self, pool: asyncpg.Pool) -> None:
        self._pool = pool

    async def resolve(
        self,
        lat: Optional[float],
        lon: Optional[float],
        fallback_name: Optional[str] = None,
    ) -> Tuple[str, str, bool]:
        """Return (short_name, full_address, needs_geocode)."""
        if lat is None or lon is None:
            fb = fallback_name or "未知地点"
            return fb, fb, False

        key = geo_cache_key(lat, lon)
        row = await self._pool.fetchrow(
            "SELECT short_name, full_address FROM app_address_cache WHERE geo_key = $1",
            key,
        )
        cached_fallback: Optional[str] = None
        if row:
            if is_valid_cached_address(lat, lon, row["short_name"]):
                return row["short_name"], row["full_address"], False
            cached_fallback = row["short_name"]

        # Path A: optional Amap Web API (free personal quota)
        if settings.amap_api_key:
            amap_res = await self._fetch_amap(lat, lon)
            if amap_res is not None:
                short_name, full_address = amap_res
                await self.save_cache(lat, lon, short_name, full_address, source="amap")
                return short_name, full_address, False

        # Path B: fallback name + flag for iOS CLGeocoder write-back
        fb = fallback_name or cached_fallback or "未知地点"
        return fb, fb, True

    async def resolve_batch(
        self,
        coords: list[Tuple[Optional[float], Optional[float], Optional[str]]],
    ) -> Dict[str, Tuple[str, str, bool]]:
        keys = [geo_cache_key(lat, lon) for lat, lon, _ in coords if lat is not None and lon is not None]
        cached: Dict[str, Tuple[str, str, bool]] = {}
        if keys:
            rows = await self._pool.fetch(
                "SELECT geo_key, short_name, full_address FROM app_address_cache WHERE geo_key = ANY($1::text[])",
                list(set(keys)),
            )
            for r in rows:
                cached[r["geo_key"]] = (r["short_name"], r["full_address"], False)
        return cached

    async def save_cache(
        self,
        lat: float,
        lon: float,
        short_name: str,
        full_address: str,
        source: str = "apple",
    ) -> bool:
        if not is_valid_cached_address(lat, lon, short_name):
            logger.info(
                "Ignored invalid/non-CJK cached address for %s,%s (source=%s): %s",
                lat,
                lon,
                source,
                short_name,
            )
            return False
        key = geo_cache_key(lat, lon)
        await self._pool.execute(
            """
            INSERT INTO app_address_cache (geo_key, latitude, longitude, short_name, full_address, source, updated_at)
            VALUES ($1, $2, $3, $4, $5, $6, NOW())
            ON CONFLICT (geo_key) DO UPDATE SET
                short_name = EXCLUDED.short_name,
                full_address = EXCLUDED.full_address,
                source = EXCLUDED.source,
                updated_at = NOW()
            """,
            key,
            lat,
            lon,
            short_name[:128],
            full_address[:256],
            source,
        )
        return True

    async def _fetch_amap(self, wgs_lat: float, wgs_lon: float) -> Optional[Tuple[str, str]]:
        gcj_lat, gcj_lon = wgs84_to_gcj02(wgs_lat, wgs_lon)
        url = "https://restapi.amap.com/v3/geocode/regeo"
        params = {
            "key": settings.amap_api_key,
            "location": f"{gcj_lon:.6f},{gcj_lat:.6f}",
            "extensions": "all",
            "radius": 200,
        }
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get(url, params=params)
                resp.raise_for_status()
                payload = resp.json()
            if payload.get("status") != "1":
                return None
            regeo = payload.get("regeocode") or {}
            full_address = str(regeo.get("formatted_address") or "").strip()
            comp = regeo.get("addressComponent") or {}
            city = comp.get("city")
            if isinstance(city, list):
                city = comp.get("province") or ""
            city = str(city or "")
            pois = regeo.get("pois") or []
            if pois and pois[0].get("name"):
                poi_name = str(pois[0]["name"]).strip()
                short_name = f"{poi_name}, {city}" if city else poi_name
            else:
                district = str(comp.get("district") or "")
                short_name = f"{district}, {city}".strip(", ") if (district or city) else full_address
            if not short_name:
                return None
            return short_name[:128], (full_address or short_name)[:256]
        except Exception as exc:  # pragma: no cover - external API fallback
            logger.warning("Amap reverse geocode failed for %s,%s: %s", wgs_lat, wgs_lon, exc)
            return None
