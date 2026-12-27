"""Pure stdlib drive analytics: regen, speed bands, congestion, harsh braking, elevation."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from typing import Any, Dict, List, Optional, Sequence, Tuple


@dataclass(frozen=True)
class PositionPoint:
    ts: datetime
    lat: Optional[float] = None
    lon: Optional[float] = None
    speed: Optional[float] = None  # km/h
    power: Optional[float] = None  # kW (+drive, -regen)
    elevation: Optional[float] = None  # meters
    battery_level: Optional[int] = None  # %
    rated_range_km: Optional[float] = None
    outside_temp: Optional[float] = None
    inside_temp: Optional[float] = None
    is_climate_on: bool = False


def _moving_average(values: Sequence[float], window: int = 5) -> List[float]:
    n = len(values)
    if n == 0:
        return []
    half = window // 2
    out: List[float] = []
    for i in range(n):
        lo = max(0, i - half)
        hi = min(n, i + half + 1)
        out.append(sum(values[lo:hi]) / (hi - lo))
    return out


def compute_elevation_stats(
    elevations: Sequence[float],
    deadband_m: float = 2.0,
) -> Tuple[int, int, Optional[int], Optional[int]]:
    """Smooth elevation samples and accumulate gain/loss above deadband noise."""
    if not elevations:
        return 0, 0, None, None
    smoothed = _moving_average(elevations, window=5 if len(elevations) >= 5 else 3)
    gain = 0.0
    loss = 0.0
    anchor = smoothed[0]
    for val in smoothed[1:]:
        diff = val - anchor
        if diff >= deadband_m:
            gain += diff
            anchor = val
        elif diff <= -deadband_m:
            loss += abs(diff)
            anchor = val
    return int(round(gain)), int(round(loss)), int(round(min(smoothed))), int(round(max(smoothed)))


def downsample_indices(length: int, max_points: int) -> List[int]:
    """Select evenly spaced indices always including first and last element."""
    if length <= 0:
        return []
    if length <= max_points:
        return list(range(length))
    step = (length - 1) / float(max_points - 1)
    indices = [int(round(i * step)) for i in range(max_points)]
    indices[0] = 0
    indices[-1] = length - 1
    # Deduplicate preserving order
    seen = set()
    out: List[int] = []
    for idx in indices:
        if idx not in seen:
            seen.add(idx)
            out.append(idx)
    return out


def _normalize_percentages(buckets: Sequence[float]) -> Tuple[int, int, int, int]:
    total = sum(buckets)
    if total <= 0:
        return 0, 0, 0, 0
    raw = [b * 100.0 / total for b in buckets]
    floors = [int(v) for v in raw]
    remainder = 100 - sum(floors)
    order = sorted(range(len(raw)), key=lambda i: raw[i] - floors[i], reverse=True)
    for i in range(remainder):
        floors[order[i]] += 1
    return floors[0], floors[1], floors[2], floors[3]


def analyze_drive_positions(
    points: Sequence[PositionPoint],
    distance_km: float,
    rated_range_used_km: Optional[float],
    efficiency_kwh_per_km: float,
    avg_price: Optional[float],
    cached_elevations: Optional[Sequence[float]] = None,
    max_series_points: int = 120,
    max_route_points: int = 200,
) -> Dict[str, Any]:
    """Compute all Tab 1 Drive Detail metrics and downsampled series."""
    ordered = sorted(points, key=lambda p: p.ts)
    range_used = float(rated_range_used_km or 0.0)
    energy_consumed = round(max(0.0, range_used * efficiency_kwh_per_km), 2) if range_used > 0 else 0.0
    avg_eff_wh_km = round(energy_consumed * 1000.0 / distance_km, 0) if distance_km > 0 and energy_consumed > 0 else None
    avg_eff_kwh_100km = round(energy_consumed * 100.0 / distance_km, 1) if distance_km > 0 and energy_consumed > 0 else None
    range_achievement_pct = round(distance_km / range_used * 100.0, 0) if range_used > 0 else None
    drive_cost = round(energy_consumed * avg_price, 2) if (avg_price is not None and energy_consumed > 0) else None

    regen_kwh = 0.0
    speed_buckets = [0.0, 0.0, 0.0, 0.0]  # 0-20, 20-40, 40-80, 80+
    congestion_sec = 0.0
    harsh_brakes = 0
    last_brake_ts: Optional[datetime] = None

    max_speed = 0.0
    max_power = 0.0
    max_regen = 0.0
    weighted_speed_sum = 0.0
    weighted_speed_sec = 0.0

    for idx, cur in enumerate(ordered):
        if cur.speed is not None and cur.speed > max_speed:
            max_speed = float(cur.speed)
        if cur.power is not None:
            if cur.power > max_power:
                max_power = float(cur.power)
            elif cur.power < 0 and abs(cur.power) > max_regen:
                max_regen = abs(float(cur.power))

        if idx == 0:
            continue
        prev = ordered[idx - 1]
        dt = (cur.ts - prev.ts).total_seconds()
        if dt <= 0 or dt > 60:
            # Skip invalid or long tunnel disconnection gaps
            continue

        # Time-weighted regen energy integration (kWh)
        if prev.power is not None and prev.power < 0:
            regen_kwh += abs(float(prev.power)) * dt / 3600.0

        # Speed bands, congestion & weighted average speed
        if prev.speed is not None:
            spd = max(0.0, float(prev.speed))
            weighted_speed_sum += spd * dt
            weighted_speed_sec += dt
            if spd <= 20.0:
                speed_buckets[0] += dt
                congestion_sec += dt
            elif spd <= 40.0:
                speed_buckets[1] += dt
            elif spd <= 80.0:
                speed_buckets[2] += dt
            else:
                speed_buckets[3] += dt

        # Harsh brake estimation: dv/dt <= -3.5 m/s^2 with 5s debounce
        if 1.0 <= dt <= 5.0 and prev.speed is not None and cur.speed is not None:
            accel = (float(cur.speed) - float(prev.speed)) / (3.6 * dt)
            if accel <= -3.5:
                if last_brake_ts is None or (cur.ts - last_brake_ts).total_seconds() >= 5.0:
                    harsh_brakes += 1
                    last_brake_ts = cur.ts

    s0, s20, s40, s80 = _normalize_percentages(speed_buckets)
    if weighted_speed_sec > 0:
        avg_speed = round(weighted_speed_sum / weighted_speed_sec, 1)
    elif len(ordered) >= 2:
        total_hours = (ordered[-1].ts - ordered[0].ts).total_seconds() / 3600.0
        avg_speed = round(distance_km / total_hours, 1) if total_hours > 0 else 0.0
    else:
        avg_speed = 0.0

    # Elevation: prefer positions.elevation if >= 20% present, else fallback to cached_elevations
    raw_elevs = [float(p.elevation) for p in ordered if p.elevation is not None]
    if ordered and len(raw_elevs) >= max(2, int(len(ordered) * 0.2)):
        elev_source: List[float] = raw_elevs
        elev_for_series: List[Optional[float]] = [float(p.elevation) if p.elevation is not None else None for p in ordered]
    elif cached_elevations:
        elev_source = [float(e) for e in cached_elevations]
        elev_for_series = list(elev_source)
    else:
        elev_source = []
        elev_for_series = []

    gain_m, loss_m, min_elev_m, max_elev_m = compute_elevation_stats(elev_source)
    has_elevation = bool(elev_source)

    # Downsample chart series
    series_idxs = downsample_indices(len(ordered), max_series_points)
    t0 = ordered[0].ts if ordered else None

    speed_series = []
    power_series = []
    battery_series = []
    elevation_series = []
    for i in series_idxs:
        p = ordered[i]
        offset_s = int((p.ts - t0).total_seconds()) if t0 else 0
        ts_iso = p.ts.isoformat()
        if p.speed is not None:
            speed_series.append({"t": offset_s, "ts": ts_iso, "v": round(float(p.speed), 1)})
        if p.power is not None:
            power_series.append({"t": offset_s, "ts": ts_iso, "v": round(float(p.power), 1)})
        if p.battery_level is not None:
            battery_series.append({"t": offset_s, "ts": ts_iso, "v": int(p.battery_level)})

    if elev_for_series:
        e_idxs = downsample_indices(len(elev_for_series), max_series_points)
        for i in e_idxs:
            val = elev_for_series[i]
            if val is not None:
                elevation_series.append({"t": i, "v": round(float(val), 1)})

    # Downsample route coordinates (raw WGS-84 + instantaneous speed for client GCJ-02 transform & speed coloring)
    geo_points = [p for p in ordered if p.lat is not None and p.lon is not None]
    route_idxs = downsample_indices(len(geo_points), max_route_points)
    route_points = [
        {
            "lat": round(float(geo_points[i].lat), 6),  # type: ignore[arg-type]
            "lon": round(float(geo_points[i].lon), 6),  # type: ignore[arg-type]
            "speed": round(float(geo_points[i].speed or 0.0), 1),
        }
        for i in route_idxs
    ]

    return {
        "energy_consumed_kwh": energy_consumed,
        "avg_efficiency_wh_km": int(avg_eff_wh_km) if avg_eff_wh_km is not None else None,
        "avg_efficiency_kwh_100km": avg_eff_kwh_100km,
        "range_achievement_pct": int(range_achievement_pct) if range_achievement_pct is not None else None,
        "regen_kwh": round(regen_kwh, 2),
        "drive_cost": drive_cost,
        "avg_speed_kmh": avg_speed,
        "max_speed_kmh": int(round(max_speed)),
        "max_power_kw": int(round(max_power)),
        "max_regen_kw": int(round(max_regen)),
        "speed_distribution": {
            "s0_20": s0,
            "s20_40": s20,
            "s40_80": s40,
            "s80_plus": s80,
        },
        "congestion_min": int(round(congestion_sec / 60.0)),
        "harsh_brake_count": harsh_brakes,
        "elevation_gain_m": gain_m if has_elevation else None,
        "elevation_loss_m": loss_m if has_elevation else None,
        "elevation_min_m": min_elev_m,
        "elevation_max_m": max_elev_m,
        "has_elevation": has_elevation,
        "series": {
            "speed": speed_series,
            "power": power_series,
            "elevation": elevation_series,
            "battery": battery_series,
        },
        "route_points": route_points,
    }


def compute_charge_heater_segments(
    samples: Sequence[Tuple[datetime, bool]],
    start_dt: datetime,
    end_dt: datetime,
    max_gap_sec: float = 600.0,
) -> Tuple[float, List[Dict[str, Any]]]:
    """Compute total active battery-heating minutes and normalized [0, 1] spans."""
    if not samples:
        return 0.0, []
    total_sec = (end_dt - start_dt).total_seconds()
    if total_sec <= 0:
        return 0.0, []

    ordered = sorted(samples, key=lambda x: x[0])
    segments: List[Dict[str, Any]] = []
    total_heat_sec = 0.0

    run_start: Optional[datetime] = None
    run_end: Optional[datetime] = None

    def _flush() -> None:
        nonlocal run_start, run_end, total_heat_sec
        if run_start is None or run_end is None:
            return
        seg_start = max(start_dt, run_start)
        seg_end = min(end_dt, run_end)
        if seg_end > seg_start:
            dur_sec = (seg_end - seg_start).total_seconds()
            total_heat_sec += dur_sec
            start_ratio = max(0.0, min(1.0, (seg_start - start_dt).total_seconds() / total_sec))
            end_ratio = max(0.0, min(1.0, (seg_end - start_dt).total_seconds() / total_sec))
            segments.append(
                {
                    "start_ratio": round(start_ratio, 4),
                    "end_ratio": round(end_ratio, 4),
                    "start_iso": seg_start.isoformat(),
                    "end_iso": seg_end.isoformat(),
                }
            )
        run_start = None
        run_end = None

    for i, (ts, is_on) in enumerate(ordered):
        if is_on:
            if run_start is None:
                run_start = ts
                run_end = ts
            elif run_end is not None and (ts - run_end).total_seconds() <= max_gap_sec:
                run_end = ts
            else:
                _flush()
                run_start = ts
                run_end = ts
            # Extend heating run up to the next sample if it transitions off within max_gap_sec
            if i + 1 < len(ordered):
                next_ts, next_on = ordered[i + 1]
                gap = (next_ts - ts).total_seconds()
                if not next_on and 0 < gap <= max_gap_sec:
                    run_end = next_ts
        else:
            if run_start is not None:
                _flush()

    _flush()
    return round(total_heat_sec / 60.0, 1), segments


def compute_battery_bar_powers(
    samples: Sequence[Tuple[Optional[int], Optional[float]]],
    start_soc: Optional[int],
    end_soc: Optional[int],
    bar_count: int = 32,
) -> List[Optional[float]]:
    """Map (soc, charger_power) samples to `bar_count` equal SoC bands over 0..100%."""
    if bar_count <= 0:
        return []
    if start_soc is None or end_soc is None or end_soc <= start_soc:
        return [None] * bar_count

    band_width = 100.0 / float(bar_count)
    buckets: List[List[float]] = [[] for _ in range(bar_count)]
    for soc, power in samples:
        if soc is None or power is None:
            continue
        p = max(0.0, float(power))
        s = max(0.0, min(100.0, float(soc)))
        idx = int(s / band_width)
        if idx >= bar_count:
            idx = bar_count - 1
        buckets[idx].append(p)

    sampled_avg: List[Optional[float]] = [
        (sum(vals) / len(vals)) if vals else None for vals in buckets
    ]
    known_indices = [i for i, v in enumerate(sampled_avg) if v is not None]
    if not known_indices:
        return [None] * bar_count

    result: List[Optional[float]] = []
    for i in range(bar_count):
        mid_soc = (i + 0.5) * band_width
        if mid_soc < float(start_soc) or mid_soc > float(end_soc):
            result.append(None)
            continue

        direct = sampled_avg[i]
        if direct is not None:
            result.append(round(direct, 1))
            continue

        # Linearly interpolate from nearest lower and upper sampled bands
        lower_idx = next((k for k in reversed(known_indices) if k < i), None)
        upper_idx = next((k for k in known_indices if k > i), None)
        if lower_idx is not None and upper_idx is not None:
            lv = sampled_avg[lower_idx]
            uv = sampled_avg[upper_idx]
            assert lv is not None and uv is not None
            ratio = (i - lower_idx) / float(upper_idx - lower_idx)
            interp = lv + (uv - lv) * ratio
            result.append(round(interp, 1))
        elif lower_idx is not None:
            lv = sampled_avg[lower_idx]
            assert lv is not None
            result.append(round(lv, 1))
        elif upper_idx is not None:
            uv = sampled_avg[upper_idx]
            assert uv is not None
            result.append(round(uv, 1))
        else:
            result.append(None)

    return result


def compute_category_breakdown(
    rows: Sequence[Tuple[str, int, float]],
) -> List[Dict[str, Any]]:
    """Aggregate tagged drive rows into ordered commute/personal/travel breakdown."""
    meta = [
        ("commute", "通勤"),
        ("personal", "个人"),
        ("travel", "旅游"),
    ]
    label_map = dict(meta)
    totals: Dict[str, List[float]] = {}  # key -> [trips, distance_km]

    for raw_cat, trips, dist_km in rows:
        key = "commute" if raw_cat == "business" else raw_cat
        if key not in label_map:
            continue
        t_val = int(trips or 0)
        d_val = max(0.0, float(dist_km or 0.0))
        if t_val <= 0 and d_val <= 0.0:
            continue
        if key not in totals:
            totals[key] = [0.0, 0.0]
        totals[key][0] += t_val
        totals[key][1] += d_val

    ordered_keys = [k for k, _ in meta if k in totals]
    if not ordered_keys:
        return []

    total_dist = sum(totals[k][1] for k in ordered_keys)
    if total_dist > 0:
        weights = [totals[k][1] for k in ordered_keys]
    else:
        weights = [totals[k][0] for k in ordered_keys]
    weight_sum = sum(weights)
    if weight_sum <= 0:
        return []

    raw_pcts = [w * 100.0 / weight_sum for w in weights]
    floors = [int(v) for v in raw_pcts]
    remainder = 100 - sum(floors)
    order = sorted(range(len(raw_pcts)), key=lambda i: raw_pcts[i] - floors[i], reverse=True)
    for i in range(remainder):
        floors[order[i]] += 1

    out: List[Dict[str, Any]] = []
    for idx, key in enumerate(ordered_keys):
        out.append(
            {
                "category": key,
                "label": label_map[key],
                "distance_km": round(totals[key][1], 1),
                "trips": int(totals[key][0]),
                "pct": floors[idx],
            }
        )
    return out


def compute_slow_charge_reminder(
    last_ac_full_charge_at: Optional[datetime],
    first_activity_at: Optional[datetime],
    now: datetime,
    threshold_days: int = 30,
) -> Dict[str, Any]:
    """Compute whether the user should be reminded to do an AC slow charge to >=95%."""
    if last_ac_full_charge_at is not None:
        days_since = max(0, int((now - last_ac_full_charge_at).total_seconds() // 86400))
        return {
            "should_remind": days_since >= threshold_days,
            "threshold_days": threshold_days,
            "days_since_last_ac": days_since,
            "last_ac_charge_date": last_ac_full_charge_at.isoformat(),
            "has_ac_history": True,
        }
    history_days = 0
    if first_activity_at is not None:
        history_days = max(0, int((now - first_activity_at).total_seconds() // 86400))
    return {
        "should_remind": history_days >= threshold_days,
        "threshold_days": threshold_days,
        "days_since_last_ac": None,
        "last_ac_charge_date": None,
        "has_ac_history": False,
    }
