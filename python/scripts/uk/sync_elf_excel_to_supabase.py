#!/usr/bin/env python3
"""Update-only sync for scoped UK ELF products in Supabase from elf_excel_data.json.

Rules:
- Scoped strictly to vendor_id=5 (ELF), market_code=GB, tenant_id=15 (by default).
- Never inserts new products from the uploaded file.
- Never modifies product_code, barcode, name, brand, or category in DB.
- Matches DB rows by normalized barcode first, then by stripped Model Number -> product_code.
- Updates list_price_amount, list_price_currency_id (GBP), is_available, minimum_order_quantity.
- Marks any scoped ELF DB product missing from the uploaded file as is_available=false.
"""

from __future__ import annotations

import argparse
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
ROOT_DIR = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(SCRIPT_DIR))
sys.path.insert(0, str(ROOT_DIR / "python"))

from catalog_refresh_lib import log_upload, resolve_catalog_source, resolve_upload_file_name  # noqa: E402
from elf_excel_spec import normalize_barcode, strip_elf_model_prefix  # noqa: E402
from product_sync_lib import (  # noqa: E402
    SupabaseRestClient,
    assert_vendor_parent_scope,
    ensure_market_exists,
    env_int,
    fetch_all_scoped_products_full,
    get_vendor_by_id,
    load_products,
    print_progress,
    resolve_gbp_currency_id,
    run_with_retries,
    to_float_or_none,
    to_int_or_none,
    to_text,
)

DEFAULT_INPUT = ROOT_DIR / "python" / "data" / "uk" / "out" / "elf_excel_data.json"
ELF_VENDOR_CODE = "ELF"
ELF_VENDOR_ID = 5


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Update-only sync of scoped UK ELF products in Supabase from elf_excel_data.json.",
    )
    parser.add_argument(
        "--input",
        dest="input_path",
        default=str(DEFAULT_INPUT),
        help="Input JSON path (default: python/data/uk/out/elf_excel_data.json).",
    )
    parser.add_argument(
        "--market",
        dest="market_code",
        default=os.getenv("PY_PRODUCTS_MARKET_CODE", "GB"),
        help="Market code scope (default: GB).",
    )
    tenant_default = (os.getenv("PY_PRODUCTS_TENANT_ID") or "15").strip() or "15"
    parser.add_argument(
        "--tenant-id",
        dest="tenant_id",
        type=int,
        default=int(tenant_default),
        help=f"Tenant id (default: {tenant_default}).",
    )
    parser.add_argument(
        "--vendor-id",
        dest="vendor_id",
        type=int,
        default=int((os.getenv("PY_PRODUCTS_VENDOR_ID") or str(ELF_VENDOR_ID)).strip() or str(ELF_VENDOR_ID)),
        help=f"Vendor id scope (default: {ELF_VENDOR_ID}).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print planned updates without writing to DB.",
    )
    parser.add_argument(
        "--update-workers",
        dest="update_workers",
        type=int,
        default=env_int("PY_PRODUCTS_UPDATE_WORKERS", 16),
        help="Parallel workers for row updates (default: 16).",
    )
    parser.add_argument(
        "--write-retries",
        dest="write_retries",
        type=int,
        default=env_int("PY_PRODUCTS_WRITE_RETRIES", 3),
        help="Retry attempts per write operation (default: 3).",
    )
    parser.add_argument(
        "--catalog-source",
        dest="catalog_source",
        default=os.getenv("CATALOG_REFRESH_SOURCE", "elf").strip() or "elf",
        help="catalog_refresh_log source key (default: elf).",
    )
    parser.add_argument(
        "--upload-file-name",
        dest="upload_file_name",
        default=os.getenv("CATALOG_UPLOAD_FILE_NAME", "").strip(),
        help="Original Excel/CSV file name for catalog_refresh_log.",
    )
    return parser.parse_args()


def index_file_rows(
    rows: list[dict[str, Any]],
) -> tuple[dict[str, dict[str, Any]], dict[str, dict[str, Any]]]:
    by_barcode: dict[str, dict[str, Any]] = {}
    by_model: dict[str, dict[str, Any]] = {}
    for row in rows:
        norm_bc = normalize_barcode(row.get("normalized_barcode") or row.get("barcode"))
        if norm_bc:
            by_barcode[norm_bc] = row
        model = to_text(row.get("model_number")).upper()
        if model:
            by_model[model] = row
        stripped = to_text(row.get("stripped_model_number") or strip_elf_model_prefix(model)).upper()
        if stripped:
            by_model[stripped] = row
    return by_barcode, by_model


def match_db_row(
    db_row: dict[str, Any],
    by_barcode: dict[str, dict[str, Any]],
    by_model: dict[str, dict[str, Any]],
) -> tuple[dict[str, Any] | None, str]:
    norm_bc = normalize_barcode(db_row.get("barcode"))
    if norm_bc and norm_bc in by_barcode:
        return by_barcode[norm_bc], "barcode"

    code = to_text(db_row.get("product_code")).upper()
    if code:
        if code in by_model:
            return by_model[code], "model_code"
        stripped = strip_elf_model_prefix(code)
        if stripped and stripped in by_model:
            return by_model[stripped], "model_code"

    return None, "unmatched"


def build_matched_patch(
    db_row: dict[str, Any],
    file_row: dict[str, Any],
    gbp_currency_id: int,
) -> dict[str, Any]:
    patch: dict[str, Any] = {}

    desired_available = bool(file_row.get("is_available", False))
    if db_row.get("is_available") is not desired_available:
        patch["is_available"] = desired_available

    price = to_float_or_none(file_row.get("price"))
    if price is not None:
        db_price = to_float_or_none(db_row.get("list_price_amount"))
        if db_price is None or round(db_price, 4) != round(price, 4):
            patch["list_price_amount"] = price
        if db_row.get("list_price_currency_id") != gbp_currency_id:
            patch["list_price_currency_id"] = gbp_currency_id

    packing = to_int_or_none(file_row.get("packing"))
    if packing is not None and packing > 0:
        db_moq = to_int_or_none(db_row.get("minimum_order_quantity"))
        if db_moq != packing:
            patch["minimum_order_quantity"] = packing

    return patch


def main() -> int:
    args = parse_args()
    started = time.perf_counter()

    tenant_id = int(args.tenant_id)
    vendor_id = int(args.vendor_id)
    market_code = to_text(args.market_code).upper()
    if not market_code:
        raise ValueError("Market code cannot be empty.")

    input_path = Path(args.input_path).expanduser().resolve()
    if not input_path.exists():
        raise FileNotFoundError(f"Input JSON not found: {input_path}")

    supabase_url = to_text(os.getenv("SUPABASE_URL") or os.getenv("VITE_SUPABASE_URL"))
    supabase_admin_key = to_text(
        os.getenv("SUPABASE_SECRET_KEY") or os.getenv("SUPABASE_SERVICE_ROLE_KEY")
    )
    if not supabase_url or not supabase_admin_key:
        raise ValueError("Missing SUPABASE_URL or SUPABASE_SECRET_KEY / SUPABASE_SERVICE_ROLE_KEY in env.")

    client = SupabaseRestClient(supabase_url, supabase_admin_key)
    ensure_market_exists(client, market_code)
    gbp_currency_id = resolve_gbp_currency_id(client)

    vendor_row = get_vendor_by_id(client, vendor_id)
    vendor_code = to_text(vendor_row.get("code")).upper() or ELF_VENDOR_CODE
    vendor_market = to_text(vendor_row.get("market_code")).upper()
    if vendor_market and vendor_market != market_code:
        raise ValueError(
            f"Vendor id {vendor_id} market mismatch: vendor={vendor_market}, input={market_code}."
        )
    assert_vendor_parent_scope(vendor_row, tenant_id, vendor_id)

    file_rows = load_products(input_path)
    by_barcode, by_model = index_file_rows(file_rows)

    db_rows = fetch_all_scoped_products_full(client, vendor_id, market_code, tenant_id)
    print(
        f"Scope: vendor={vendor_code} (id={vendor_id}), market={market_code}, tenant_id={tenant_id}. "
        f"DB products={len(db_rows)}, File rows={len(file_rows)}.",
        flush=True,
    )

    updates: list[tuple[int, str, str, dict[str, Any]]] = []
    matched_barcode = 0
    matched_model = 0
    matched_unchanged = 0
    missing_marked_unavailable = 0
    missing_already_unavailable = 0

    for db_row in db_rows:
        row_id = int(db_row["id"])
        code = to_text(db_row.get("product_code"))
        file_row, via = match_db_row(db_row, by_barcode, by_model)
        if file_row is not None:
            if via == "barcode":
                matched_barcode += 1
            else:
                matched_model += 1
            patch = build_matched_patch(db_row, file_row, gbp_currency_id)
            if patch:
                updates.append((row_id, code, f"matched:{via}", patch))
            else:
                matched_unchanged += 1
        else:
            if db_row.get("is_available") is not False:
                missing_marked_unavailable += 1
                updates.append((row_id, code, "missing_in_file", {"is_available": False}))
            else:
                missing_already_unavailable += 1

    print(
        f"Plan: matched_by_barcode={matched_barcode}, matched_by_model={matched_model}, "
        f"matched_unchanged={matched_unchanged}, missing_to_unavailable={missing_marked_unavailable}, "
        f"missing_already_unavailable={missing_already_unavailable}, total_updates={len(updates)}.",
        flush=True,
    )

    if args.dry_run:
        for row_id, code, reason, patch in updates:
            print(f"[DRY-RUN] id={row_id} product_code={code} ({reason}) -> {patch}", flush=True)
        return 0

    if updates:
        workers = max(1, int(args.update_workers))
        retries = max(1, int(args.write_retries))
        done = 0
        total = len(updates)
        write_start = time.perf_counter()

        def apply_patch(item: tuple[int, str, str, dict[str, Any]]) -> None:
            row_id, _, _, patch = item
            run_with_retries(
                lambda: client.update_row_by_id("products", row_id, patch),
                retries=retries,
            )

        with ThreadPoolExecutor(max_workers=workers) as pool:
            futures = [pool.submit(apply_patch, item) for item in updates]
            for fut in as_completed(futures):
                fut.result()
                done += 1
                if done == total or done % 10 == 0:
                    print_progress("ELF updates", done, total, write_start)

    duration_seconds = int(round(time.perf_counter() - started))
    log_upload(
        source=resolve_catalog_source(args.catalog_source, "elf"),
        tenant_id=tenant_id,
        file_name=resolve_upload_file_name(args.upload_file_name, input_path),
        products_updated=len(updates),
        duration_seconds=duration_seconds,
    )
    print(f"Done in {duration_seconds}s. Updated {len(updates)} ELF product(s).", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
