"""Pure stdlib geospatial utilities: WGS-84 <-> GCJ-02, Haversine, City GeoJSON index."""

from __future__ import annotations

import json
import math
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

_A = 6378245.0
_EE = 0.00669342162296594323
_EARTH_RADIUS_M = 6371000.0


def out_of_china(lat: float, lon: float) -> bool:
    """Rough bounding box check matching standard GCJ-02 transformation rules."""
    return lon < 72.004 or lon > 137.8347 or lat < 0.8293 or lat > 55.8271


def _transform_lat(x: float, y: float) -> float:
    ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * math.sqrt(abs(x))
    ret += (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) * 2.0 / 3.0
    ret += (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) * 2.0 / 3.0
    ret += (160.0 * math.sin(y / 12.0 * math.pi) + 320.0 * math.sin(y * math.pi / 30.0)) * 2.0 / 3.0
    return ret


def _transform_lon(x: float, y: float) -> float:
    ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * math.sqrt(abs(x))
    ret += (20.0 * math.sin(6.0 * x * math.pi) + 20.0 * math.sin(2.0 * x * math.pi)) * 2.0 / 3.0
    ret += (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) * 2.0 / 3.0
    ret += (150.0 * math.sin(x / 12.0 * math.pi) + 300.0 * math.sin(x / 30.0 * math.pi)) * 2.0 / 3.0
    return ret


def _delta(lat: float, lon: float) -> Tuple[float, float]:
    dlat = _transform_lat(lon - 105.0, lat - 35.0)
    dlon = _transform_lon(lon - 105.0, lat - 35.0)
    rad_lat = lat / 180.0 * math.pi
    magic = math.sin(rad_lat)
    magic = 1.0 - _EE * magic * magic
    sqrt_magic = math.sqrt(magic)
    dlat = (dlat * 180.0) / ((_A * (1.0 - _EE)) / (magic * sqrt_magic) * math.pi)
    dlon = (dlon * 180.0) / (_A / sqrt_magic * math.cos(rad_lat) * math.pi)
    return dlat, dlon


def wgs84_to_gcj02(lat: float, lon: float) -> Tuple[float, float]:
    """Convert raw GPS WGS-84 coordinate to China GCJ-02 (Amap/Apple Maps China)."""
    if out_of_china(lat, lon):
        return lat, lon
    dlat, dlon = _delta(lat, lon)
    return lat + dlat, lon + dlon


def gcj02_to_wgs84(lat: float, lon: float, iterations: int = 4) -> Tuple[float, float]:
    """High-precision iterative inverse conversion from GCJ-02 back to WGS-84 (<0.1m error)."""
    if out_of_china(lat, lon):
        return lat, lon
    cur_lat, cur_lon = lat, lon
    for _ in range(iterations):
        glat, glon = wgs84_to_gcj02(cur_lat, cur_lon)
        cur_lat += lat - glat
        cur_lon += lon - glon
    return cur_lat, cur_lon


def haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Calculate great-circle distance in meters between two WGS-84 coordinates."""
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lon2 - lon1)
    a = math.sin(dphi / 2.0) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2.0) ** 2
    return 2.0 * _EARTH_RADIUS_M * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))


def geo_cache_key(lat: float, lon: float) -> str:
    """Round WGS-84 coordinate to 4 decimal places (~11m grid) for address caching."""
    return f"{lat:.4f},{lon:.4f}"


def has_cjk(text: Optional[str]) -> bool:
    """Return True if text contains at least one CJK Unified Ideograph."""
    if not text:
        return False
    return any("\u4e00" <= ch <= "\u9fff" for ch in text)


def is_valid_cached_address(
    lat: Optional[float],
    lon: Optional[float],
    short_name: Optional[str],
) -> bool:
    """Reject empty/placeholder names and non-Chinese names for mainland China coordinates."""
    cleaned = (short_name or "").strip()
    if not cleaned or cleaned == "未知地点":
        return False
    if lat is not None and lon is not None and not out_of_china(lat, lon):
        return has_cjk(cleaned)
    return True


_RE_POSTCODE = re.compile(r"^\d{5,6}$")
_RE_DIGITS = re.compile(r"^\d+[A-Za-z]?号?$")
_RE_PROVINCE = re.compile(r"^[\u4e00-\u9fff]{2,5}(?:省|自治区|特别行政区)$")
_RE_CITY = re.compile(r"^[\u4e00-\u9fff]{2,6}(?:市|自治州|地区|盟)$")
_RE_DISTRICT = re.compile(r"^[\u4e00-\u9fff]{2,6}(?:区|县|旗)$")
_RE_TOWN = re.compile(r"^[\u4e00-\u9fff]{2,8}(?:街道|镇|乡|苏木)$")
_RE_LEAD_PREFIXES = (
    re.compile(r"^中国\s*"),
    re.compile(r"^[\u4e00-\u9fff]{2,5}(?:省|自治区|特别行政区)"),
    re.compile(r"^([\u4e00-\u9fff]{2,5}市)"),
    re.compile(r"^[\u4e00-\u9fff]{2,5}(?:区|县)"),
    re.compile(r"^[\u4e00-\u9fff]{2,6}(?:街道|镇|乡)"),
)
_RE_TRAILING_PAREN = re.compile(r"[（(][^（）()]{2,}[）)]$")


def normalize_city_stem(city: Optional[str]) -> Optional[str]:
    """Normalize Chinese city name for home vs out-of-town comparison ('杭州市' == '杭州')."""
    if not city:
        return None
    s = city.strip()
    if not s:
        return None
    for suffix in ("特别行政区", "自治州", "地区", "市", "盟"):
        if len(s) > len(suffix) and s.endswith(suffix):
            return s[: -len(suffix)]
    return s


def shorten_cn_address(
    raw: Optional[str],
    city: Optional[str] = None,
    home_city: Optional[str] = None,
) -> str:
    """Shorten verbose Chinese map addresses while keeping city suffix for out-of-town trips."""
    text = (raw or "").strip()
    if not text or text == "未知地点":
        return "未知地点"

    detected_city: Optional[str] = None
    body = text

    # Normalize comma-separated formats (Apple 'POI, 城市' or OSM Nominatim long chains)
    parts = [p.strip() for p in re.split(r"[,，]", text) if p.strip()]
    if len(parts) >= 3:
        useful: List[str] = []
        admin_fallback: List[str] = []
        for p in parts:
            if p == "中国" or _RE_POSTCODE.match(p):
                continue
            if _RE_PROVINCE.match(p):
                continue
            if _RE_CITY.match(p):
                if detected_city is None:
                    detected_city = p
                continue
            if _RE_DISTRICT.match(p) or _RE_TOWN.match(p):
                admin_fallback.append(p)
                continue
            if _RE_DIGITS.match(p):
                continue
            useful.append(p)
        if useful:
            body = useful[0]
        elif admin_fallback:
            body = admin_fallback[0]
        else:
            body = parts[0]
    elif len(parts) == 2:
        p0, p1 = parts[0], parts[1]
        if p1 == "中国":
            body = p0
        elif _RE_CITY.match(p1) or (city and normalize_city_stem(p1) == normalize_city_stem(city)):
            detected_city = p1
            body = p0
        else:
            body = p0

    # Progressively strip leading Chinese administrative prefixes only if >=2 chars remain
    for idx, pat in enumerate(_RE_LEAD_PREFIXES):
        m = pat.match(body)
        if not m:
            continue
        if idx == 2 and detected_city is None and m.lastindex:
            detected_city = m.group(1)
        remainder = body[m.end() :].lstrip(" ,，·-")
        if len(remainder) >= 2:
            body = remainder

    # Trim long trailing parenthetical notes like "(地下停车场东出口)"
    if len(body) > 10:
        trimmed = _RE_TRAILING_PAREN.sub("", body).strip()
        if len(trimmed) >= 2:
            body = trimmed

    eff_city = (city or detected_city or "").strip() or None
    if home_city and eff_city:
        home_stem = normalize_city_stem(home_city)
        eff_stem = normalize_city_stem(eff_city)
        if home_stem and eff_stem and home_stem != eff_stem:
            if eff_stem not in body:
                return f"{body}, {eff_city}"
    return body


def match_saved_place(
    lat: Optional[float],
    lon: Optional[float],
    places: Sequence[Dict[str, Any]],
) -> Optional[Dict[str, Any]]:
    """Return nearest saved place ('home' or 'work') containing (lat, lon) in WGS-84."""
    if lat is None or lon is None or not places:
        return None
    best: Optional[Dict[str, Any]] = None
    best_dist = float("inf")
    for place in places:
        dist = haversine_meters(lat, lon, float(place["latitude"]), float(place["longitude"]))
        if dist <= float(place["radius_m"]) and dist < best_dist:
            best_dist = dist
            best = place
    return best


def match_charging_station_rule(
    lat: Optional[float],
    lon: Optional[float],
    rules: Sequence[Dict[str, Any]],
) -> Optional[Dict[str, Any]]:
    """Return nearest active charging station rule containing (lat, lon) in WGS-84."""
    if lat is None or lon is None or not rules:
        return None
    best: Optional[Dict[str, Any]] = None
    best_dist = float("inf")
    for rule in rules:
        dist = haversine_meters(lat, lon, float(rule["latitude"]), float(rule["longitude"]))
        if dist <= float(rule["radius_m"]) and dist < best_dist:
            best_dist = dist
            best = rule
    return best


def is_home_work_commute(
    start_lat: Optional[float],
    start_lon: Optional[float],
    end_lat: Optional[float],
    end_lon: Optional[float],
    places: Sequence[Dict[str, Any]],
) -> bool:
    """Return True iff both 'home' and 'work' exist and the drive connects home <-> work."""
    if None in (start_lat, start_lon, end_lat, end_lon):
        return False
    keys = {p.get("place_key") for p in places}
    if not {"home", "work"}.issubset(keys):
        return False
    s_place = match_saved_place(start_lat, start_lon, places)
    e_place = match_saved_place(end_lat, end_lon, places)
    if s_place is None or e_place is None:
        return False
    return {s_place.get("place_key"), e_place.get("place_key")} == {"home", "work"}


def classify_drive_default(
    start_lat: Optional[float],
    start_lon: Optional[float],
    end_lat: Optional[float],
    end_lon: Optional[float],
    places: Sequence[Dict[str, Any]],
) -> str:
    """Return 'commute' for home <-> work drives, otherwise default to 'personal'."""
    if is_home_work_commute(start_lat, start_lon, end_lat, end_lon, places):
        return "commute"
    return "personal"


def point_in_ring(lon: float, lat: float, ring: Sequence[Sequence[float]]) -> bool:
    """Ray-casting point-in-ring test. Coordinates are GeoJSON [lon, lat]."""
    inside = False
    n = len(ring)
    if n < 3:
        return False
    j = n - 1
    for i in range(n):
        xi, yi = ring[i][0], ring[i][1]
        xj, yj = ring[j][0], ring[j][1]
        intersects = ((yi > lat) != (yj > lat)) and (
            lon < (xj - xi) * (lat - yi) / ((yj - yi) or 1e-12) + xi
        )
        if intersects:
            inside = not inside
        j = i
    return inside


def point_in_polygon(lon: float, lat: float, polygon_coords: Sequence[Sequence[Sequence[float]]]) -> bool:
    """Check if point is inside GeoJSON Polygon (outer ring minus optional holes)."""
    if not polygon_coords or not point_in_ring(lon, lat, polygon_coords[0]):
        return False
    for hole in polygon_coords[1:]:
        if point_in_ring(lon, lat, hole):
            return False
    return True


@dataclass(frozen=True)
class CityFeature:
    name: str
    adcode: str
    bbox: Tuple[float, float, float, float]  # (min_lon, min_lat, max_lon, max_lat)
    polygons: List[List[List[List[float]]]]  # list of Polygon coordinates (WGS-84)


def _compute_bbox(polygons: Sequence[Sequence[Sequence[Sequence[float]]]]) -> Tuple[float, float, float, float]:
    min_lon = float("inf")
    min_lat = float("inf")
    max_lon = float("-inf")
    max_lat = float("-inf")
    for poly in polygons:
        if not poly:
            continue
        for pt in poly[0]:
            lon, lat = pt[0], pt[1]
            if lon < min_lon:
                min_lon = lon
            if lon > max_lon:
                max_lon = lon
            if lat < min_lat:
                min_lat = lat
            if lat > max_lat:
                max_lat = lat
    return min_lon, min_lat, max_lon, max_lat


class CityIndex:
    """In-memory BBox-accelerated city polygon index loaded from GeoJSON."""

    def __init__(self, features: List[CityFeature], source_name: str = "") -> None:
        self._features = features
        self._by_name = {f.name: f for f in features}
        self.source_name = source_name

    @property
    def city_count(self) -> int:
        return len(self._features)

    @classmethod
    def from_geojson_file(cls, path: Path) -> "CityIndex":
        with path.open("r", encoding="utf-8") as fh:
            data: dict[str, Any] = json.load(fh)
        features: List[CityFeature] = []
        for raw in data.get("features", []):
            props = raw.get("properties") or {}
            geom = raw.get("geometry") or {}
            name = str(props.get("name") or "").strip()
            adcode = str(props.get("adcode") or "").strip()
            gtype = geom.get("type")
            coords = geom.get("coordinates") or []
            if not name or not coords:
                continue
            if gtype == "Polygon":
                polygons = [coords]
            elif gtype == "MultiPolygon":
                polygons = coords
            else:
                continue
            features.append(CityFeature(name=name, adcode=adcode, bbox=_compute_bbox(polygons), polygons=polygons))
        return cls(features=features, source_name=path.name)

    @classmethod
    def from_directory(cls, geojson_dir: str | Path) -> "CityIndex":
        base = Path(geojson_dir)
        full_path = base / "china_cities.geojson"
        sample_path = base / "china_cities_sample.geojson"
        if full_path.exists():
            return cls.from_geojson_file(full_path)
        if sample_path.exists():
            return cls.from_geojson_file(sample_path)
        return cls(features=[], source_name="empty")

    def match_city(self, lat: float, lon: float) -> Optional[str]:
        for feat in self._features:
            min_lon, min_lat, max_lon, max_lat = feat.bbox
            if lon < min_lon or lon > max_lon or lat < min_lat or lat > max_lat:
                continue
            for poly in feat.polygons:
                if point_in_polygon(lon, lat, poly):
                    return feat.name
        return None

    def get_city_feature(self, city_name: str) -> Optional[CityFeature]:
        return self._by_name.get(city_name)
