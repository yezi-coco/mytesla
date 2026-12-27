from __future__ import annotations

from datetime import datetime
from typing import Any, List, Literal, Optional

from pydantic import BaseModel, Field


class HealthResponse(BaseModel):
    status: str = "ok"
    database_connected: bool
    teslamate_tables_ready: bool
    latest_position_at: Optional[datetime] = None
    city_index_source: str = ""
    city_index_count: int = 0


class CarItem(BaseModel):
    id: int
    name: str
    model: Optional[str] = None
    trim_badging: Optional[str] = None
    efficiency_kwh_per_km: float
    efficiency_source: Literal["calibrated", "default"]


class AddressCacheRequest(BaseModel):
    latitude: float
    longitude: float
    short_name: str = Field(min_length=1, max_length=128)
    full_address: str = Field(min_length=1, max_length=256)
    source: Literal["apple", "amap"] = "apple"


class BatchTagRequest(BaseModel):
    drive_ids: List[int] = Field(min_length=1)
    category: Optional[Literal["commute", "personal", "travel"]] = None


class FeeUpdateRequest(BaseModel):
    fee_amount: float = Field(ge=0)


class ChargeCostUpdateRequest(BaseModel):
    cost: float = Field(ge=0)


class ChargeParkingFeeUpdateRequest(BaseModel):
    parking_fee: float = Field(ge=0)


class TariffSlotSchema(BaseModel):
    start_min: int = Field(ge=0, le=1439)
    end_min: int = Field(ge=1, le=1440)
    energy_price: float = Field(ge=0)
    service_fee: float = Field(default=0.0, ge=0)
    label: str = Field(default="", max_length=32)


class ChargingStationRulePayload(BaseModel):
    name: str = Field(min_length=1, max_length=128)
    latitude: float  # WGS-84
    longitude: float
    radius_m: int = Field(default=200, ge=50, le=1000)
    slots: List[TariffSlotSchema] = Field(min_length=1)
    recalculate_history: bool = True


class ChargingStationRuleItem(BaseModel):
    id: int
    name: str
    latitude: float
    longitude: float
    radius_m: int
    slots: List[TariffSlotSchema]
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None


class SavedPlacePayload(BaseModel):
    name: Optional[str] = Field(default=None, max_length=32)
    address: str = Field(default="", max_length=256)
    latitude: float  # WGS-84
    longitude: float
    radius_m: int = Field(default=300, ge=50, le=1000)


class SavedPlaceItem(BaseModel):
    place_key: Literal["home", "work"]
    name: str
    address: str = ""
    latitude: float
    longitude: float
    radius_m: int
    updated_at: Optional[datetime] = None


class GeofencePayload(BaseModel):
    name: str = Field(min_length=1, max_length=64)
    latitude: float  # WGS-84 (iOS client converts GCJ-02 -> WGS-84 before submitting)
    longitude: float
    radius_m: int = Field(default=300, ge=50, le=1000)
    free_minutes: int = Field(default=0, ge=0)
    unit_minutes: int = Field(default=30, gt=0)
    rate_per_unit: float = Field(default=0.0, ge=0)
    fixed_fee: float = Field(default=0.0, ge=0)
    cap_fee: float = Field(default=0.0, ge=0)
    daily_fee: float = Field(default=0.0, ge=0)
    monthly_fee: float = Field(default=0.0, ge=0)


class GeofenceItem(GeofencePayload):
    id: int
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None


class CategorySummaryItem(BaseModel):
    category: Literal["commute", "personal", "travel"]
    label: str
    count: int


class GenericOkResponse(BaseModel):
    ok: bool = True
    message: str = "success"
    data: Optional[dict[str, Any]] = None
