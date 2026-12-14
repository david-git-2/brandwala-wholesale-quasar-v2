import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from product_sync_lib import hide_missing_after_sync, missing_scoped_product_ids


def test_only_skus_absent_from_the_file_are_hidden():
    assert missing_scoped_product_ids([1, 2, 3], {1, 3}) == [2]


def test_a_failed_write_does_not_hide_the_catalog():
    assert hide_missing_after_sync(1, 0) is False
    assert hide_missing_after_sync(0, 1) is False
    assert hide_missing_after_sync(0, 0) is True
