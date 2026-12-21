"""Fallback elevation enricher using Open-Meteo Elevation API when positions.elevation is missing."""

from __future__ import annotations

import json
import logging
from typing import List, Optional, Sequence, Tuple

import asyncpg
import httpx

from app.services.analytics import compute_elevation_stats, downsample_indices

logger = logging.getLogger(__name__)


class ElevationEnricher:
    def __init__(self, pool: asyncpg.Pool) -> None:
        self._pool = pool

    async def get_or_fetch(
        self,
        drive_id: int,
        coords: Sequence[Tuple[float, float]],
    ) -> Optional[List[float]]:
        row = await self._pool.fetchrow(
            "SELECT elevations_json FROM app_drive_elevation_cache WHERE drive_id = $1",
            drive_id,
        )
        if row and row["elevations_json"]:
            data = row["elevations_json"]
            return json.loads(data) if isinstance(data, str) else list(data)

        if len(coords) < 2:
            return None

        # Open-Meteo supports up to ~100 coords per GET request
        idxs = downsample_indices(len(coords), 60)
        sampled = [coords[i] for i in idxs]
        lats = ",".join(f"{c[0]:.5f}" for c in sampled)
        lons = ",".join(f"{c[1]:.5f}" for c in sampled)
        url = "https://api.open-meteo.com/v1/elevation"

        try:
            async with httpx.AsyncClient(timeout=6.0) as client:
                resp = await client.get(url, params={"latitude": lats, "longitude": lons})
                resp.raise_for_status()
                payload = resp.json()
            elevs = [float(v) for v in payload.get("elevation", []) if v is not None]
            if len(elevs) < 2:
                return None
            gain, loss, _, _ = compute_elevation_stats(elevs)
            await self._pool.execute(
                """
                INSERT INTO app_drive_elevation_cache (drive_id, elevations_json, climb_m, descent_m, updated_at)
                VALUES ($1, $2::jsonb, $3, $4, NOW())
                ON CONFLICT (drive_id) DO UPDATE SET
                    elevations_json = EXCLUDED.elevations_json,
                    climb_m = EXCLUDED.climb_m,
                    descent_m = EXCLUDED.descent_m,
                    updated_at = NOW()
                """,
                drive_id,
                json.dumps(elevs),
                gain,
                loss,
            )
            return elevs
        except Exception as exc:  # pragma: no cover - external fallback
            logger.warning("Open-Meteo elevation enrichment failed for drive %s: %s", drive_id, exc)
            return None
