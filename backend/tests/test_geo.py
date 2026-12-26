from __future__ import annotations

import unittest
from pathlib import Path

from app.services.geo import (
    CityIndex,
    gcj02_to_wgs84,
    has_cjk,
    haversine_meters,
    is_home_work_commute,
    is_valid_cached_address,
    match_charging_station_rule,
    match_saved_place,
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

    def test_saved_place_matching(self) -> None:
        places = [
            {"place_key": "home", "name": "家", "latitude": 31.2156, "longitude": 121.5533, "radius_m": 300},
            {"place_key": "work", "name": "公司", "latitude": 31.2397, "longitude": 121.4998, "radius_m": 300},
        ]
        # Inside home radius
        matched = match_saved_place(31.2160, 121.5535, places)
        self.assertIsNotNone(matched)
        self.assertEqual(matched["place_key"], "home")
        # Outside all radii
        self.assertIsNone(match_saved_place(31.2304, 121.4737, places))
        # None coords
        self.assertIsNone(match_saved_place(None, 121.5533, places))
        # Overlapping places pick the nearest
        overlapping = [
            {"place_key": "home", "name": "家", "latitude": 31.2156, "longitude": 121.5533, "radius_m": 500},
            {"place_key": "work", "name": "公司", "latitude": 31.2170, "longitude": 121.5533, "radius_m": 500},
        ]
        nearest = match_saved_place(31.2169, 121.5533, overlapping)
        self.assertEqual(nearest["place_key"], "work")

    def test_is_home_work_commute(self) -> None:
        places = [
            {"place_key": "home", "name": "家", "latitude": 31.2156, "longitude": 121.5533, "radius_m": 300},
            {"place_key": "work", "name": "公司", "latitude": 31.2397, "longitude": 121.4998, "radius_m": 300},
        ]
        # home -> work
        self.assertTrue(is_home_work_commute(31.2156, 121.5533, 31.2397, 121.4998, places))
        # work -> home
        self.assertTrue(is_home_work_commute(31.2397, 121.4998, 31.2156, 121.5533, places))
        # home -> home
        self.assertFalse(is_home_work_commute(31.2156, 121.5533, 31.2158, 121.5534, places))
        # home -> other
        self.assertFalse(is_home_work_commute(31.2156, 121.5533, 31.2304, 121.4737, places))
        # missing work
        self.assertFalse(is_home_work_commute(31.2156, 121.5533, 31.2397, 121.4998, [places[0]]))

    def test_has_cjk_and_valid_cached_address(self) -> None:
        self.assertTrue(has_cjk("陆家嘴金融城"))
        self.assertFalse(has_cjk("Century Avenue, Shanghai"))
        self.assertTrue(is_valid_cached_address(31.2304, 121.4737, "世纪大道, 上海市"))
        self.assertFalse(is_valid_cached_address(31.2304, 121.4737, "Century Avenue, Shanghai"))
        self.assertFalse(is_valid_cached_address(31.2304, 121.4737, "未知地点"))
        self.assertTrue(is_valid_cached_address(37.7749, -122.4194, "Market Street, San Francisco"))


    def test_match_charging_station_rule(self) -> None:
        rules = [
            {"id": 1, "name": "陆家嘴超充站", "latitude": 31.2397, "longitude": 121.4998, "radius_m": 200},
            {"id": 2, "name": "世纪公园快充站", "latitude": 31.2156, "longitude": 121.5533, "radius_m": 200},
        ]
        matched = match_charging_station_rule(31.2399, 121.5000, rules)
        self.assertIsNotNone(matched)
        self.assertEqual(matched["name"], "陆家嘴超充站")
        self.assertIsNone(match_charging_station_rule(31.2304, 121.4737, rules))
        self.assertIsNone(match_charging_station_rule(None, 121.4998, rules))


if __name__ == "__main__":
    unittest.main()
