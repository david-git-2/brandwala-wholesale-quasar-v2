import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from product_sync_lib import normalize_iso_country_code, normalize_market_code


def test_normalize_iso_country_code_maps_aliases_and_names():
    assert normalize_iso_country_code("UK") == "GB"
    assert normalize_iso_country_code("United Kingdom") == "GB"
    assert normalize_iso_country_code("  gb ") == "GB"
    assert normalize_iso_country_code("Bangladesh") == "BD"
    assert normalize_iso_country_code("South Korea") == "KR"
    assert normalize_iso_country_code("USA") == "US"
    assert normalize_iso_country_code("China") == "CN"
    assert normalize_iso_country_code("Türkiye") == "TR"


def test_normalize_iso_country_code_handles_blank_and_fallback():
    assert normalize_iso_country_code(None) is None
    assert normalize_iso_country_code("   ") is None
    assert normalize_iso_country_code("EU") == "EU"
    assert normalize_iso_country_code("EU", allow_fallback=False) is None


def test_normalize_market_code_aligns_to_iso_3166_1():
    assert normalize_market_code("UK") == "GB"
    assert normalize_market_code("uk") == "GB"
    assert normalize_market_code(" bd ") == "BD"
    assert normalize_market_code("") == "GB"
    assert normalize_market_code(None, default="BD") == "BD"
