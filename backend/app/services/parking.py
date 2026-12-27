"""Pure stdlib parking derivation, 3-lane sleep Gantt builder, and climate duration."""

from __future__ import annotations

import statistics
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Sequence, Tuple
from zoneinfo import ZoneInfo


def to_utc_aware(dt: Optional[datetime]) -> Optional[datetime]:
    """Normalize TeslaMate naive-UTC or aware datetime to UTC-aware datetime."""
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def to_utc_naive(dt: Optional[datetime]) -> Optional[datetime]:
    """Convert aware or naive-UTC datetime to naive UTC for TeslaMate timestamp columns."""
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt
    return dt.astimezone(timezone.utc).replace(tzinfo=None)


@dataclass(frozen=True)
class ActivityWindow:
    kind: str  # "drive" | "charge"
    activity_id: int
    start_date: datetime
    end_date: Optional[datetime]
    start_lat: Optional[float] = None
    start_lon: Optional[float] = None
    end_lat: Optional[float] = None
    end_lon: Optional[float] = None
    end_address: Optional[str] = None
    start_battery_level: Optional[int] = None
    end_battery_level: Optional[int] = None
    start_rated_range_km: Optional[float] = None
    end_rated_range_km: Optional[float] = None
    start_outside_temp: Optional[float] = None
    end_outside_temp: Optional[float] = None


@dataclass(frozen=True)
class ParkingWindow:
    parking_key: str
    car_id: int
    start_date: datetime
    end_date: Optional[datetime]
    is_ongoing: bool
    duration_min: float
    latitude: Optional[float]
    longitude: Optional[float]
    address: Optional[str]
    start_battery_level: Optional[int]
    end_battery_level: Optional[int]
    start_rated_range_km: Optional[float]
    end_rated_range_km: Optional[float]
    start_outside_temp: Optional[float]
    end_outside_temp: Optional[float]


@dataclass(frozen=True)
class StateSlice:
    state: str
    start_date: datetime
    end_date: Optional[datetime]


def make_parking_key(car_id: int, start_date: datetime) -> str:
    dt = start_date.replace(tzinfo=timezone.utc) if start_date.tzinfo is None else start_date.astimezone(timezone.utc)
    return f"{int(car_id)}_{int(dt.timestamp())}"


def derive_parking_windows(
    car_id: int,
    activities: Sequence[ActivityWindow],
    now: datetime,
    min_duration_min: int = 3,
    include_ongoing: bool = True,
) -> List[ParkingWindow]:
    """Derive parking windows from gaps between drives and charging processes."""
    if not activities:
        return []
    ordered = sorted(activities, key=lambda a: a.start_date)
    result: List[ParkingWindow] = []

    for i in range(len(ordered) - 1):
        cur = ordered[i]
        nxt = ordered[i + 1]
        if cur.end_date is None:
            continue
        gap_min = (nxt.start_date - cur.end_date).total_seconds() / 60.0
        if gap_min < min_duration_min:
            continue
        result.append(
            ParkingWindow(
                parking_key=make_parking_key(car_id, cur.end_date),
                car_id=car_id,
                start_date=cur.end_date,
                end_date=nxt.start_date,
                is_ongoing=False,
                duration_min=round(gap_min, 1),
                latitude=cur.end_lat if cur.end_lat is not None else nxt.start_lat,
                longitude=cur.end_lon if cur.end_lon is not None else nxt.start_lon,
                address=cur.end_address,
                start_battery_level=cur.end_battery_level,
                end_battery_level=nxt.start_battery_level,
                start_rated_range_km=cur.end_rated_range_km,
                end_rated_range_km=nxt.start_rated_range_km,
                start_outside_temp=cur.end_outside_temp,
                end_outside_temp=nxt.start_outside_temp,
            )
        )

    last = ordered[-1]
    if include_ongoing and last.end_date is not None:
        gap_min = (now - last.end_date).total_seconds() / 60.0
        if gap_min >= min_duration_min:
            result.append(
                ParkingWindow(
                    parking_key=make_parking_key(car_id, last.end_date),
                    car_id=car_id,
                    start_date=last.end_date,
                    end_date=None,
                    is_ongoing=True,
                    duration_min=round(gap_min, 1),
                    latitude=last.end_lat,
                    longitude=last.end_lon,
                    address=last.end_address,
                    start_battery_level=last.end_battery_level,
                    end_battery_level=None,
                    start_rated_range_km=last.end_rated_range_km,
                    end_rated_range_km=None,
                    start_outside_temp=last.end_outside_temp,
                    end_outside_temp=None,
                )
            )
    return result


def _map_state_to_lane(state: str) -> Optional[str]:
    norm = state.strip().lower()
    if norm == "asleep":
        return "asleep"
    if norm == "offline":
        return "offline"
    if norm in ("online", "updating", "suspended"):
        return "wake"
    return None


def build_sleep_gantt(
    start_date: datetime,
    end_date: datetime,
    states: Sequence[StateSlice],
) -> Dict[str, Any]:
    """Clip vehicle states to [start_date, end_date] and compute 3-lane sleep Gantt."""
    total_sec = (end_date - start_date).total_seconds()
    if total_sec <= 0:
        return {
            "sleep_rate_pct": 0,
            "offline_rate_pct": 0,
            "time_to_sleep_min": None,
            "wake_count": 0,
            "wake_pattern": "无唤醒",
            "segments": [],
        }

    ordered = sorted(states, key=lambda s: s.start_date)
    clipped: List[Dict[str, Any]] = []

    for sl in ordered:
        lane = _map_state_to_lane(sl.state)
        if lane is None:
            continue
        s_end = sl.end_date or end_date
        c_start = max(start_date, sl.start_date)
        c_end = min(end_date, s_end)
        if c_end <= c_start:
            continue
        if clipped and clipped[-1]["lane"] == lane and (c_start - clipped[-1]["_end"]).total_seconds() <= 2:
            clipped[-1]["_end"] = c_end
        else:
            clipped.append({"lane": lane, "_start": c_start, "_end": c_end})

    asleep_sec = 0.0
    offline_sec = 0.0
    first_sleep_ts: Optional[datetime] = None
    wake_count = 0
    wake_timestamps: List[datetime] = []

    for i, seg in enumerate(clipped):
        dur = (seg["_end"] - seg["_start"]).total_seconds()
        if seg["lane"] == "asleep":
            asleep_sec += dur
            if first_sleep_ts is None:
                first_sleep_ts = seg["_start"]
        elif seg["lane"] == "offline":
            offline_sec += dur
            if first_sleep_ts is None:
                first_sleep_ts = seg["_start"]
        elif seg["lane"] == "wake" and i > 0 and clipped[i - 1]["lane"] in ("asleep", "offline"):
            wake_count += 1
            wake_timestamps.append(seg["_start"])

    # Determine wake pattern
    if wake_count == 0:
        wake_pattern = "无唤醒"
    elif wake_count >= 2:
        intervals = [
            (wake_timestamps[i] - wake_timestamps[i - 1]).total_seconds()
            for i in range(1, len(wake_timestamps))
        ]
        mean_iv = statistics.mean(intervals) if intervals else 0.0
        if len(intervals) >= 2 and mean_iv > 0:
            stdev_iv = statistics.stdev(intervals)
            wake_pattern = "周期性" if (stdev_iv / mean_iv) <= 0.35 else ("频繁唤醒" if wake_count >= 5 else "偶发唤醒")
        elif wake_count >= 5:
            wake_pattern = "频繁唤醒"
        else:
            wake_pattern = "周期性"
    else:
        wake_pattern = "偶发唤醒"

    time_to_sleep_min = (
        int(round((first_sleep_ts - start_date).total_seconds() / 60.0))
        if first_sleep_ts is not None
        else None
    )

    segments_out = [
        {
            "lane": seg["lane"],
            "start_ratio": round((seg["_start"] - start_date).total_seconds() / total_sec, 4),
            "end_ratio": round((seg["_end"] - start_date).total_seconds() / total_sec, 4),
            "start_iso": seg["_start"].isoformat(),
            "end_iso": seg["_end"].isoformat(),
        }
        for seg in clipped
    ]

    return {
        "sleep_rate_pct": int(round(min(100.0, (asleep_sec + offline_sec) / total_sec * 100.0))),
        "offline_rate_pct": int(round(min(100.0, offline_sec / total_sec * 100.0))),
        "time_to_sleep_min": time_to_sleep_min,
        "wake_count": wake_count,
        "wake_pattern": wake_pattern,
        "segments": segments_out,
    }


def compute_climate_minutes(positions: Sequence[Any], max_gap_sec: float = 300.0) -> int:
    """Estimate active HVAC duration (minutes) during a parking window.

    Uses only positions.is_climate_on (sentry_mode is NOT stored in TeslaMate positions).
    """
    if len(positions) < 2:
        return 0
    ordered = sorted(positions, key=lambda p: p.ts)
    active_sec = 0.0
    for i in range(1, len(ordered)):
        prev = ordered[i - 1]
        cur = ordered[i]
        dt = (cur.ts - prev.ts).total_seconds()
        if dt <= 0 or dt > max_gap_sec:
            continue
        if prev.is_climate_on:
            active_sec += dt
    return int(round(active_sec / 60.0))


def compute_period_bounds(
    period: Optional[str],
    start_date: Optional[str],
    end_date: Optional[str],
    tz: ZoneInfo,
    now_local: Optional[datetime] = None,
) -> Tuple[Optional[datetime], Optional[datetime]]:
    """Parse period shortcuts ('today','7d','30d','week'/'this_week','month'/'this_month','year'/'this_year','all') into UTC bounds."""
    ref = now_local.astimezone(tz) if now_local is not None else datetime.now(tz)

    if start_date or end_date:
        if start_date:
            parsed_s = datetime.fromisoformat(start_date)
            s_dt = (parsed_s.replace(tzinfo=tz) if parsed_s.tzinfo is None else parsed_s).astimezone(timezone.utc)
        else:
            s_dt = None
        if end_date:
            parsed_e = datetime.fromisoformat(end_date)
            if len(end_date) == 10:
                parsed_e = parsed_e.replace(hour=23, minute=59, second=59)
            e_dt = (parsed_e.replace(tzinfo=tz) if parsed_e.tzinfo is None else parsed_e).astimezone(timezone.utc)
        else:
            e_dt = None
        return s_dt, e_dt

    p = (period or "30d").lower()
    if p == "all":
        return None, None
    if p == "today":
        s_local = ref.replace(hour=0, minute=0, second=0, microsecond=0)
    elif p == "7d":
        s_local = (ref - timedelta(days=6)).replace(hour=0, minute=0, second=0, microsecond=0)
    elif p in ("week", "this_week"):
        s_local = (ref - timedelta(days=ref.weekday())).replace(hour=0, minute=0, second=0, microsecond=0)
    elif p in ("month", "this_month"):
        s_local = ref.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    elif p in ("year", "this_year"):
        s_local = ref.replace(month=1, day=1, hour=0, minute=0, second=0, microsecond=0)
    else:  # default 30d
        s_local = (ref - timedelta(days=29)).replace(hour=0, minute=0, second=0, microsecond=0)
    return s_local.astimezone(timezone.utc), ref.astimezone(timezone.utc)
