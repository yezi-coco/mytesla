from __future__ import annotations

import unittest
from pathlib import Path

from app.services.geo import (
    CityIndex,
    gcj02_to_wgs84,
    haversine_meters,
    wgs84_to_gcj02,
)


class TestGeo(unittest.TestCase):
    def test_shanghai_round_trip(self) -> None:
        wgs_lat, wgs_lon = 31.2304, 121.4737  # Shanghai People's Square
        gcj_lat, gcj_lon = wgs84_to_gcj02(wgs_lat, wgs_lon)
        offset_m = haversine_meters(wgs_lat, wgs_lon, gcj_lat, gcj_lon)
        # China GCJ-02 offset is typically 300-700m
        self.assertGreater(offset_m, 150.0)
        self.assertLess(offset_m, 900.0)

        back_lat, back_lon = gcj02_to_wgs84(gcj_lat, gcj_lon)
        err_m = haversine_meters(wgs_lat, wgs_lon, back_lat, back_lon)
        self.assertLess(err_m, 0.5)

    def test_outside_china_unchanged(self) -> None:
        lat, lon = 37.7749, -122.4194  # San Francisco
        self.assertEqual(wgs84_to_gcj02(lat, lon), (lat, lon))
        self.assertEqual(gcj02_to_wgs84(lat, lon), (lat, lon))

    def test_haversine_known_distance(self) -> None:
        # ~1 degree latitude is ~111.19 km
        dist = haversine_meters(30.0, 120.0, 31.0, 120.0)
        self.assertAlmostEqual(dist / 1000.0, 111.19, delta=0.5)

    def test_city_index_matching(self) -> None:
        geo_dir = Path(__file__).resolve().parent.parent / "geo"
        idx = CityIndex.from_directory(geo_dir)
        self.assertGreaterEqual(idx.city_count, 10)
        self.assertEqual(idx.match_city(31.2304, 121.4737), "上海市")
        self.assertEqual(idx.match_city(39.9042, 116.4074), "北京市")
        self.assertIsNone(idx.match_city(25.0, 130.0))  # Open ocean


if __name__ == "__main__":
    unittest.main()
