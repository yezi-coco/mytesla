from __future__ import annotations

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    database_url: str = "postgresql://teslamate:teslamate@localhost:5432/teslamate"
    api_auth_token: str = "dev-token-change-me"
    amap_api_key: str = ""
    default_efficiency_kwh_per_km: float = 0.135
    tz: str = "Asia/Shanghai"
    geojson_dir: str = "/app/geo"
    parking_sweep_interval_sec: int = 120
    min_parking_minutes: int = 3
    api_host: str = "0.0.0.0"
    api_port: int = 8088


settings = Settings()
