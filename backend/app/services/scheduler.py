"""Background geofence parking fee & TOU charging cost sweeper (strictly local DB, ZERO Tesla API calls)."""

from __future__ import annotations

import asyncio
import logging
from datetime import datetime, timedelta, timezone
from typing import Optional

import asyncpg

from app.config import settings
from app.services.geo import haversine_meters
from app.services.parking import derive_parking_windows
from app.services.pricing import ParkingFeeRule, calculate_parking_fee
from app.services.repository import (
    auto_classify_commute_drives,
    compute_and_store_charge_tou_cost,
    load_activity_windows,
    local_tz,
    parse_tariff_slots,
    to_utc_naive,
)

logger = logging.getLogger(__name__)


class GeofenceParkingSweeper:
    def __init__(self, pool: asyncpg.Pool) -> None:
        self._pool = pool
        self._task: Optional[asyncio.Task[None]] = None

    def start(self) -> None:
        if self._task is None:
            self._task = asyncio.create_task(self._loop(), name="geofence-parking-sweeper")
            logger.info("Started GeofenceParkingSweeper (interval=%ss)", settings.parking_sweep_interval_sec)

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass
            self._task = None

    async def _loop(self) -> None:
        await asyncio.sleep(5)
        while True:
            try:
                await self.sweep_once()
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                logger.warning("GeofenceParkingSweeper error: %s", exc)
            await asyncio.sleep(settings.parking_sweep_interval_sec)

    async def sweep_once(self) -> int:
        """Scan recently completed/ongoing parkings, completed charges & recent drives (last 48h)."""
        settled_count = 0
        settled_count += await self._sweep_parking_geofences(lookback_days=2)
        settled_count += await self._sweep_charging_station_rules()
        settled_count += await self._sweep_commute_drives()
        return settled_count

    async def sweep_parking_geofences_window(
        self,
        lookback_days: int = 30,
        reset_geofence_id: Optional[int] = None,
    ) -> int:
        """Recalculate non-manual geofence parking records over a wider window (e.g. after rule edit)."""
        if reset_geofence_id is not None:
            since = datetime.now(timezone.utc) - timedelta(days=lookback_days)
            await self._pool.execute(
                """
                DELETE FROM app_parking_records
                WHERE geofence_id = $1
                  AND is_manual = FALSE
                  AND start_date >= $2
                """,
                int(reset_geofence_id),
                since,
            )
        return await self._sweep_parking_geofences(lookback_days=lookback_days)

    async def _sweep_commute_drives(self) -> int:
        since = datetime.now(timezone.utc) - timedelta(hours=48)
        return await auto_classify_commute_drives(self._pool, since_utc=since)

    async def _sweep_parking_geofences(self, lookback_days: int = 2) -> int:
        fences = await self._pool.fetch("SELECT * FROM app_parking_geofences ORDER BY id ASC")
        if not fences:
            return 0

        cars = await self._pool.fetch("SELECT id FROM cars ORDER BY id ASC")
        now = datetime.now(timezone.utc)
        since = now - timedelta(days=max(1, lookback_days))
        tz = local_tz()
        settled_count = 0

        for car_row in cars:
            car_id = int(car_row["id"])
            activities = await load_activity_windows(self._pool, car_id, since, now)
            windows = derive_parking_windows(
                car_id=car_id,
                activities=activities,
                now=now,
                min_duration_min=settings.min_parking_minutes,
                include_ongoing=True,
            )
            windows.sort(key=lambda w: w.start_date)

            for w in windows:
                if w.latitude is None or w.longitude is None:
                    continue

                existing = await self._pool.fetchrow(
                    "SELECT is_manual, geofence_id FROM app_parking_records WHERE parking_key = $1",
                    w.parking_key,
                )
                if existing and existing["is_manual"]:
                    continue

                best_fence = None
                best_dist = float("inf")
                for fence in fences:
                    dist = haversine_meters(w.latitude, w.longitude, fence["latitude"], fence["longitude"])
                    if dist <= fence["radius_m"] and dist < best_dist:
                        best_dist = dist
                        best_fence = fence

                if best_fence is None:
                    continue

                rule = ParkingFeeRule(
                    free_minutes=int(best_fence["free_minutes"]),
                    unit_minutes=int(best_fence["unit_minutes"]),
                    rate_per_unit=float(best_fence["rate_per_unit"]),
                    fixed_fee=float(best_fence["fixed_fee"]),
                    cap_fee=float(best_fence["cap_fee"]),
                    daily_fee=float(best_fence["daily_fee"] if "daily_fee" in best_fence and best_fence["daily_fee"] is not None else 0.0),
                    monthly_fee=float(best_fence["monthly_fee"]),
                )

                # For ongoing parking, pre-record monthly-fee or daily-fee (once past free_minutes)
                if w.is_ongoing:
                    if rule.monthly_fee > 0:
                        pass
                    elif rule.daily_fee > 0 and (rule.free_minutes == 0 or w.duration_min >= rule.free_minutes):
                        pass
                    else:
                        continue

                local_start = w.start_date.astimezone(tz)
                fence_id = int(best_fence["id"])

                is_first_in_month = True
                if rule.monthly_fee > 0:
                    month_start_utc = local_start.replace(
                        day=1, hour=0, minute=0, second=0, microsecond=0
                    ).astimezone(timezone.utc)
                    other_month_count = await self._pool.fetchval(
                        """
                        SELECT COUNT(*) FROM app_parking_records
                        WHERE car_id = $1 AND geofence_id = $2
                          AND start_date >= $3 AND start_date < $4
                          AND parking_key <> $5
                        """,
                        car_id,
                        fence_id,
                        month_start_utc,
                        w.start_date,
                        w.parking_key,
                    )
                    is_first_in_month = int(other_month_count or 0) == 0

                is_first_in_day = True
                if rule.monthly_fee <= 0 and rule.daily_fee > 0:
                    local_day_start = local_start.replace(hour=0, minute=0, second=0, microsecond=0)
                    day_start_utc = local_day_start.astimezone(timezone.utc)
                    day_end_utc = (local_day_start + timedelta(days=1)).astimezone(timezone.utc)
                    other_charged_day_count = await self._pool.fetchval(
                        """
                        SELECT COUNT(*) FROM app_parking_records
                        WHERE car_id = $1 AND geofence_id = $2
                          AND start_date >= $3 AND start_date < $4
                          AND parking_key <> $5
                          AND fee_amount > 0
                        """,
                        car_id,
                        fence_id,
                        day_start_utc,
                        day_end_utc,
                        w.parking_key,
                    )
                    is_first_in_day = int(other_charged_day_count or 0) == 0

                fee = calculate_parking_fee(
                    w.duration_min,
                    rule,
                    is_first_in_month=is_first_in_month,
                    is_first_in_day=is_first_in_day,
                )

                await self._pool.execute(
                    """
                    INSERT INTO app_parking_records (
                        parking_key, car_id, start_date, end_date,
                        latitude, longitude, fee_amount, is_manual, geofence_id, updated_at
                    ) VALUES ($1, $2, $3, $4, $5, $6, $7, FALSE, $8, NOW())
                    ON CONFLICT (parking_key) DO UPDATE SET
                        end_date = EXCLUDED.end_date,
                        fee_amount = EXCLUDED.fee_amount,
                        geofence_id = EXCLUDED.geofence_id,
                        updated_at = NOW()
                    WHERE app_parking_records.is_manual = FALSE
                    """,
                    w.parking_key,
                    car_id,
                    w.start_date,
                    w.end_date,
                    w.latitude,
                    w.longitude,
                    fee,
                    fence_id,
                )
                settled_count += 1

        return settled_count

    async def _sweep_charging_station_rules(self) -> int:
        rules = await self._pool.fetch(
            "SELECT * FROM app_charging_station_rules WHERE is_dismissed = FALSE ORDER BY id ASC"
        )
        if not rules:
            return 0

        since = datetime.now(timezone.utc) - timedelta(hours=48)
        rows = await self._pool.fetch(
            """
            SELECT
                c.id, c.start_date, c.end_date,
                c.charge_energy_used, c.charge_energy_added, c.cost,
                p.latitude AS lat, p.longitude AS lon,
                COALESCE(ce.is_manual_cost, FALSE) AS is_manual_cost,
                ce.station_rule_id
            FROM charging_processes c
            LEFT JOIN positions p ON p.id = c.position_id
            LEFT JOIN app_charge_extras ce ON ce.charge_id = c.id
            WHERE c.end_date IS NOT NULL
              AND c.start_date >= $1
              AND COALESCE(ce.is_manual_cost, FALSE) = FALSE
              AND p.latitude IS NOT NULL AND p.longitude IS NOT NULL
            """,
            to_utc_naive(since),
        )
        settled = 0
        for r in rows:
            best_rule = None
            best_dist = float("inf")
            for rule in rules:
                dist = haversine_meters(
                    float(r["lat"]), float(r["lon"]), float(rule["latitude"]), float(rule["longitude"])
                )
                if dist <= float(rule["radius_m"]) and dist < best_dist:
                    best_dist = dist
                    best_rule = rule
            if best_rule is None:
                continue
            # Skip if already settled by the same rule and cost is populated
            if r["cost"] is not None and r["station_rule_id"] == int(best_rule["id"]):
                continue
            slots = parse_tariff_slots(best_rule["slots_json"])
            if slots:
                cost = await compute_and_store_charge_tou_cost(self._pool, r, int(best_rule["id"]), slots)
                if cost is not None:
                    settled += 1
        return settled
