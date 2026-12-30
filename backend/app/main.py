from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings
from app.db import db
from app.routers import charges, drives, parkings, records, settings_data, stats, system
from app.services.geo import CityIndex
from app.services.repository import auto_classify_drives
from app.services.scheduler import GeofenceParkingSweeper

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s [%(name)s] %(message)s",
)
logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI):
    app.state.city_index = CityIndex.from_directory(settings.geojson_dir)
    logger.info(
        "Loaded CityIndex from %s (%d cities)",
        app.state.city_index.source_name,
        app.state.city_index.city_count,
    )

    await db.connect(settings.database_url)
    await db.init_app_tables()

    try:
        classified = await auto_classify_drives(db.pool, since_utc=None)
        logger.info("Startup auto-classified %d drives", classified)
    except Exception as exc:
        logger.warning("Startup drive auto-classification failed: %s", exc)

    sweeper = GeofenceParkingSweeper(db.pool)
    app.state.sweeper = sweeper
    sweeper.start()

    try:
        yield
    finally:
        await sweeper.stop()
        await db.close()


app = FastAPI(
    title="MyTesla Personal API",
    version="1.0.1",
    description="Lightweight BFF service reading local TeslaMate PostgreSQL for MyTesla iOS app.",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

API_PREFIX = "/api/v1"
app.include_router(system.router, prefix=API_PREFIX)
app.include_router(records.router, prefix=API_PREFIX)
app.include_router(drives.router, prefix=API_PREFIX)
app.include_router(parkings.router, prefix=API_PREFIX)
app.include_router(charges.router, prefix=API_PREFIX)
app.include_router(stats.router, prefix=API_PREFIX)
app.include_router(settings_data.router, prefix=API_PREFIX)
