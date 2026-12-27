from __future__ import annotations

import asyncio
import logging
from typing import Optional

import asyncpg

logger = logging.getLogger(__name__)

# Idempotent DDL for all 5 MyTesla extension tables.
# Intentionally avoids hard foreign keys to TeslaMate native tables so future
# TeslaMate Ecto schema migrations are never blocked.
APP_TABLES_DDL = """
CREATE TABLE IF NOT EXISTS app_drive_tags (
    drive_id INTEGER PRIMARY KEY,
    category VARCHAR(16) NULL CHECK (category IS NULL OR category IN ('commute', 'personal', 'travel')),
    is_manual BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_saved_places (
    place_key VARCHAR(16) PRIMARY KEY CHECK (place_key IN ('home', 'work')),
    name VARCHAR(32) NOT NULL,
    address VARCHAR(256) NOT NULL DEFAULT '',
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    radius_m INTEGER NOT NULL DEFAULT 300 CHECK (radius_m BETWEEN 50 AND 1000),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_meta (
    key VARCHAR(64) PRIMARY KEY,
    value TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_parking_geofences (
    id SERIAL PRIMARY KEY,
    name VARCHAR(64) NOT NULL,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    radius_m INTEGER NOT NULL DEFAULT 300 CHECK (radius_m BETWEEN 50 AND 1000),
    free_minutes INTEGER NOT NULL DEFAULT 0,
    unit_minutes INTEGER NOT NULL DEFAULT 30 CHECK (unit_minutes > 0),
    rate_per_unit NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    fixed_fee NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    cap_fee NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    daily_fee NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    monthly_fee NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_parking_records (
    parking_key VARCHAR(64) PRIMARY KEY,
    car_id SMALLINT NOT NULL,
    start_date TIMESTAMPTZ NOT NULL,
    end_date TIMESTAMPTZ,
    latitude DOUBLE PRECISION,
    longitude DOUBLE PRECISION,
    fee_amount NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    is_manual BOOLEAN NOT NULL DEFAULT FALSE,
    geofence_id INTEGER REFERENCES app_parking_geofences(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_app_parking_records_dates
    ON app_parking_records(car_id, start_date DESC);

CREATE TABLE IF NOT EXISTS app_address_cache (
    geo_key VARCHAR(32) PRIMARY KEY,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    short_name VARCHAR(128) NOT NULL,
    full_address VARCHAR(256) NOT NULL,
    source VARCHAR(16) NOT NULL DEFAULT 'amap',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_drive_elevation_cache (
    drive_id INTEGER PRIMARY KEY,
    elevations_json JSONB NOT NULL,
    climb_m INTEGER NOT NULL DEFAULT 0,
    descent_m INTEGER NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_charging_station_rules (
    id SERIAL PRIMARY KEY,
    name VARCHAR(128) NOT NULL,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    radius_m INTEGER NOT NULL DEFAULT 200 CHECK (radius_m BETWEEN 50 AND 1000),
    slots_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_dismissed BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS app_charge_extras (
    charge_id INTEGER PRIMARY KEY,
    parking_fee NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    is_manual_cost BOOLEAN NOT NULL DEFAULT FALSE,
    station_rule_id INTEGER REFERENCES app_charging_station_rules(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
"""

# Idempotent migrations for existing databases.
APP_MIGRATIONS_SQL = """
DO $$
DECLARE
    cname TEXT;
BEGIN
    FOR cname IN
        SELECT conname FROM pg_constraint
        WHERE conrelid = 'app_drive_tags'::regclass AND contype = 'c'
    LOOP
        EXECUTE format('ALTER TABLE app_drive_tags DROP CONSTRAINT IF EXISTS %I', cname);
    END LOOP;
END $$;

UPDATE app_drive_tags SET category = 'commute' WHERE category = 'business';

ALTER TABLE app_drive_tags ALTER COLUMN category DROP NOT NULL;

ALTER TABLE app_drive_tags
    ADD CONSTRAINT app_drive_tags_category_check
    CHECK (category IS NULL OR category IN ('commute', 'personal', 'travel'));

ALTER TABLE app_drive_tags
    ADD COLUMN IF NOT EXISTS is_manual BOOLEAN NOT NULL DEFAULT TRUE;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM app_meta WHERE key = 'saved_places_seeded_v1') THEN
        INSERT INTO app_saved_places (place_key, name, address, latitude, longitude, radius_m, updated_at)
        SELECT 'home', '家', COALESCE(name, '家'), latitude, longitude, radius_m, NOW()
        FROM app_parking_geofences
        WHERE name = '家'
        ORDER BY id ASC
        LIMIT 1
        ON CONFLICT (place_key) DO NOTHING;

        INSERT INTO app_saved_places (place_key, name, address, latitude, longitude, radius_m, updated_at)
        SELECT 'work', '公司', COALESCE(name, '公司'), latitude, longitude, radius_m, NOW()
        FROM app_parking_geofences
        WHERE name = '公司'
        ORDER BY id ASC
        LIMIT 1
        ON CONFLICT (place_key) DO NOTHING;

        INSERT INTO app_meta (key, value, updated_at)
        VALUES ('saved_places_seeded_v1', 'done', NOW())
        ON CONFLICT (key) DO NOTHING;
    END IF;
END $$;

DELETE FROM app_address_cache
WHERE source = 'apple'
  AND latitude BETWEEN 0.8293 AND 55.8271
  AND longitude BETWEEN 72.004 AND 137.8347
  AND short_name !~ '[\u4e00-\u9fff]';

ALTER TABLE app_parking_geofences
    ADD COLUMN IF NOT EXISTS daily_fee NUMERIC(10, 2) NOT NULL DEFAULT 0.00;
"""


class Database:
    def __init__(self) -> None:
        self._pool: Optional[asyncpg.Pool] = None

    @property
    def pool(self) -> asyncpg.Pool:
        if self._pool is None:
            raise RuntimeError("Database pool is not initialized")
        return self._pool

    async def connect(self, dsn: str, max_attempts: int = 10, retry_delay: float = 2.0) -> None:
        last_err: Optional[Exception] = None
        for attempt in range(1, max_attempts + 1):
            try:
                self._pool = await asyncpg.create_pool(dsn=dsn, min_size=1, max_size=8)
                logger.info("Connected to PostgreSQL pool")
                return
            except Exception as exc:  # pragma: no cover - runtime retry
                last_err = exc
                logger.warning("PostgreSQL connect attempt %s/%s failed: %s", attempt, max_attempts, exc)
                await asyncio.sleep(retry_delay)
        raise RuntimeError(f"Failed to connect to PostgreSQL after {max_attempts} attempts: {last_err}")

    async def close(self) -> None:
        if self._pool is not None:
            await self._pool.close()
            self._pool = None

    async def wait_for_teslamate_tables(self, timeout_sec: int = 60) -> bool:
        """Wait until TeslaMate has run its migrations and created core tables."""
        elapsed = 0
        while elapsed < timeout_sec:
            exists = await self.pool.fetchval(
                "SELECT to_regclass('public.drives') IS NOT NULL "
                "AND to_regclass('public.positions') IS NOT NULL "
                "AND to_regclass('public.cars') IS NOT NULL"
            )
            if exists:
                return True
            await asyncio.sleep(2)
            elapsed += 2
        logger.warning("TeslaMate core tables not detected within %ss; proceeding with app_* DDL anyway", timeout_sec)
        return False

    async def init_app_tables(self) -> None:
        await self.wait_for_teslamate_tables(timeout_sec=30)
        async with self.pool.acquire() as conn:
            await conn.execute(APP_TABLES_DDL)
            await conn.execute(APP_MIGRATIONS_SQL)
        logger.info("Initialized MyTesla app_* extension tables")


db = Database()
