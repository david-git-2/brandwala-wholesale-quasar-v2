#!/usr/bin/env python3
"""Upsert Brand Factory OrderLink JSON into products (vendor 22 / BF)."""

from __future__ import annotations

import argparse
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from product_sync_lib import (
    ROOT_DIR,
    ROOT_ENV_FILE,
    WEB_ENV_FILE,
    SupabaseRestClient,
    assert_vendor_parent_scope,
    build_scope_params,
    chunked,
    ensure_lookup_rows_for_new_inserts,
    ensure_market_exists,
    fetch_all_scoped_products_full,
    get_vendor_by_id,
    hide_missing_after_sync,
    load_env_file,
    missing_scoped_product_ids,
    load_products,
    normalize_iso_country_code,
    normalize_market_code,
    normalize_nullable_text,
    print_progress,
    resolve_gbp_currency_id,
    run_with_retries,
    to_float_or_none,
    to_int_or_none,
    to_text,
)

DEFAULT_INPUT = ROOT_DIR / "python" / "data" / "uk" / "out" / "bf_data.json"
BF_VENDOR_CODE = "BF"
BF_VENDOR_ID = 22
ORIGIN = "https://orderlink.brandfactory.co.uk"


def parse_args() -> argparse.Namespace:
    books_default = (
        os.getenv("PY_PRODUCTS_TENANT_ID") or os.getenv("PY_PRODUCTS_PARENT_TENANT_ID") or "15"
    ).strip() or "15"
    p = argparse.ArgumentParser(description="Upsert BF OrderLink products into Supabase.")
    p.add_argument("--input", dest="input_path", default=str(DEFAULT_INPUT))
    p.add_argument("--vendor", dest="vendor_code", default=BF_VENDOR_CODE)
    p.add_argument("--market", dest="market_code", default="GB")
    p.add_argument("--tenant-id", dest="books_tenant_id", type=int, default=int(books_default))
    p.add_argument("--vendor-id", dest="vendor_id", default=str(BF_VENDOR_ID))
    p.add_argument("--chunk-size", type=int, default=int(os.getenv("PY_PRODUCTS_SYNC_CHUNK_SIZE", "250")))
    p.add_argument("--write-retries", type=int, default=3)
    p.add_argument("--update-workers", type=int, default=8)
    p.add_argument("--insert-workers", type=int, default=4)
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--no-scope-reset", action="store_true")
    return p.parse_args()


def absolute_image_url(pic: Any) -> str | None:
    text = to_text(pic)
    if not text:
        return None
    if text.startswith("http://") or text.startswith("https://"):
        return text
    if text.startswith("/"):
        return f"{ORIGIN}{text}"
    return f"{ORIGIN}/{text}"


def category_path(row: dict[str, Any]) -> str | None:
    parts = [
        to_text(row.get("category")),
        to_text(row.get("subcategory")),
        to_text(row.get("ssubcategory")),
    ]
    joined = " / ".join(p for p in parts if p)
    return joined or None


def extract_units_per_case(row: dict[str, Any]) -> int | None:
    units = to_int_or_none(row.get("unitsPerCase") or row.get("case_size"))
    return units if units is not None and units > 0 else None


def extract_pallet_qty(row: dict[str, Any]) -> int | None:
    pallet = to_int_or_none(row.get("palletQty"))
    return pallet if pallet is not None and pallet > 0 else None


def minimum_order_quantity(row: dict[str, Any]) -> int:
    min_qty = to_int_or_none(row.get("minQty") or row.get("minimum_quantity"))
    if min_qty is not None and min_qty > 0:
        return min_qty
    units = extract_units_per_case(row)
    if units is not None:
        return units
    return 1


def extract_case_and_unit_price(
    row: dict[str, Any],
    units_per_case: int | None,
) -> tuple[float | None, float | None]:
    case_price = to_float_or_none(
        row.get("price") if row.get("price") is not None else row.get("case_price")
    )
    unit_price = to_float_or_none(
        row.get("unitPrice") if row.get("unitPrice") is not None else row.get("list_price_amount")
    )
    if unit_price is None and case_price is not None:
        if units_per_case and units_per_case > 0:
            unit_price = round(case_price / units_per_case, 4)
        else:
            unit_price = case_price
    return case_price, unit_price


def _compact_dict(values: dict[str, Any]) -> dict[str, Any]:
    return {k: v for k, v in values.items() if v is not None and v != ""}


def build_product_meta(row: dict[str, Any], case_price: float | None) -> dict[str, Any]:
    meta: dict[str, Any] = {}
    packaging = _compact_dict(
        {
            "case_size": normalize_nullable_text(row.get("caseSize")),
            "case_price": case_price,
        }
    )
    if packaging:
        meta["packaging"] = packaging

    order_limits = _compact_dict(
        {
            "min_qty": to_int_or_none(row.get("minQty")),
            "max_qty": to_int_or_none(row.get("maxQty")),
        }
    )
    if order_limits:
        meta["order_limits"] = order_limits

    availability = _compact_dict(
        {
            "qty": to_int_or_none(row.get("qty")),
            "next": row.get("next"),
            "available_from": normalize_nullable_text(row.get("availableFrom")),
        }
    )
    if availability:
        meta["availability"] = availability

    vendor_extra = _compact_dict(
        {
            "remark": normalize_nullable_text(row.get("remark")),
            "has_info": bool(row.get("hasInfo")) if row.get("hasInfo") is not None else None,
            "subcategory": normalize_nullable_text(row.get("subcategory")),
            "ssubcategory": normalize_nullable_text(row.get("ssubcategory")),
        }
    )
    if vendor_extra:
        meta["vendor_extra"] = vendor_extra

    return meta


def normalize_source(raw_source: Any) -> str:
    text = to_text(raw_source).lower()
    return "excel" if text == "excel" else "website"


def map_orderlink_row(row: dict[str, Any]) -> dict[str, Any] | None:
    barcode = to_text(row.get("barcode"))
    product_code = to_text(row.get("product_code") or row.get("key"))
    if not barcode or not product_code:
        return None
    expired = row.get("expired") is True
    units_per_case = extract_units_per_case(row)
    case_price, unit_price = extract_case_and_unit_price(row, units_per_case)
    return {
        "barcode": barcode,
        "product_code": product_code,
        "name": row.get("name"),
        "brand": row.get("brand"),
        "category": category_path(row) or row.get("category"),
        "country_of_origin": row.get("country_of_origin") or row.get("origin"),
        "price": unit_price,
        "pallet_qty": extract_pallet_qty(row),
        "units_per_case": units_per_case,
        "meta": build_product_meta(row, case_price),
        "image_url": row.get("image_url") or absolute_image_url(row.get("picLarge") or row.get("pic")),
        "expire_date": row.get("expire_date") or row.get("expiry"),
        "minimum_quantity": minimum_order_quantity(row),
        "is_available": False if expired else True,
        "source": normalize_source(row.get("source")),
    }


def build_sync_payloads(
    row: dict[str, Any],
    vendor_code: str,
    vendor_id: int,
    market_code: str,
    tenant_id: int,
    inserted_by_tenant_id: int,
    gbp_currency_id: int,
) -> tuple[dict[str, Any], dict[str, Any]] | None:
    mapped = map_orderlink_row(row)
    if mapped is None:
        return None
    price = to_float_or_none(mapped.get("price"))
    insert_payload: dict[str, Any] = {
        "tenant_id": tenant_id,
        "inserted_by_tenant_id": inserted_by_tenant_id,
        "vendor_id": vendor_id,
        "vendor_code": vendor_code,
        "market_code": market_code,
        "barcode": mapped["barcode"],
        "product_code": mapped["product_code"],
        "name": normalize_nullable_text(mapped.get("name")),
        "list_price_amount": price,
        "list_price_currency_id": gbp_currency_id if price is not None else None,
        "country_of_origin": normalize_iso_country_code(mapped.get("country_of_origin")),
        "brand": normalize_nullable_text(mapped.get("brand")),
        "category": normalize_nullable_text(mapped.get("category")),
        "available_units": None,
        "expire_date": normalize_nullable_text(mapped.get("expire_date")),
        "minimum_order_quantity": mapped["minimum_quantity"],
        "pallet_qty": mapped["pallet_qty"],
        "units_per_case": mapped["units_per_case"],
        "meta": mapped["meta"],
        "is_available": mapped["is_available"],
        "image_url": normalize_nullable_text(mapped.get("image_url")),
        "source": mapped["source"],
        "hazardous": None,
    }
    update_payload: dict[str, Any] = {}
    skip = {
        "tenant_id",
        "inserted_by_tenant_id",
        "vendor_id",
        "vendor_code",
        "market_code",
        "barcode",
        "product_code",
    }
    for key, value in insert_payload.items():
        if key in skip:
            continue
        if value is not None:
            update_payload[key] = value
    return insert_payload, update_payload


def apply_scope_reset(
    client: SupabaseRestClient,
    scope_params: dict[str, Any],
    product_ids: list[int],
    chunk_size: int,
    write_retries: int,
) -> None:
    payload = {"is_available": False}
    batches = [product_ids[i : i + chunk_size] for i in range(0, len(product_ids), chunk_size)]
    start = time.perf_counter()
    total = len(batches)
    for idx, batch in enumerate(batches, start=1):
        params = dict(scope_params)
        params["id"] = f"in.({','.join(str(item_id) for item_id in batch)})"
        run_with_retries(
            lambda p=params: client.update_rows("products", p, payload),
            retries=max(1, write_retries),
        )
        if idx % 5 == 0 or idx == total:
            print_progress("Scope reset batches", idx, total, start)


def main() -> int:
    load_env_file(WEB_ENV_FILE, overwrite=True)
    load_env_file(ROOT_ENV_FILE, overwrite=True)
    args = parse_args()
    tenant_id = int(args.books_tenant_id)
    inserted_by_tenant_id = tenant_id
    input_path = Path(args.input_path).expanduser().resolve()
    if not input_path.exists():
        raise FileNotFoundError(f"Input JSON not found: {input_path}")

    vendor_code = to_text(args.vendor_code).upper() or BF_VENDOR_CODE
    market_code = normalize_market_code(args.market_code, default="GB")
    resolved_vendor_id = int(args.vendor_id or BF_VENDOR_ID)

    supabase_url = to_text(os.getenv("SUPABASE_URL") or os.getenv("VITE_SUPABASE_URL"))
    supabase_admin_key = to_text(
        os.getenv("SUPABASE_SECRET_KEY") or os.getenv("SUPABASE_SERVICE_ROLE_KEY")
    )
    if not supabase_url or not supabase_admin_key:
        raise ValueError("Missing SUPABASE_URL / VITE_SUPABASE_URL or service role key in env.")

    client = SupabaseRestClient(supabase_url, supabase_admin_key)
    ensure_market_exists(client, market_code)
    gbp_currency_id = resolve_gbp_currency_id(client)
    vendor_row = get_vendor_by_id(client, resolved_vendor_id)
    resolved_vendor_code = to_text(vendor_row.get("code")).upper() or vendor_code
    if resolved_vendor_code != vendor_code:
        print(
            f"Vendor id={resolved_vendor_id} code={resolved_vendor_code} "
            f"(requested {vendor_code})",
            flush=True,
        )
    vendor_market = to_text(vendor_row.get("market_code")).upper()
    if vendor_market and vendor_market != market_code:
        raise ValueError(
            f"Vendor market={vendor_market} does not match {market_code}."
        )
    assert_vendor_parent_scope(vendor_row, tenant_id, resolved_vendor_id)

    rows = load_products(input_path)
    skipped_missing_key = 0
    deduped_inserts: dict[tuple[str, str], dict[str, Any]] = {}
    deduped_updates: dict[tuple[str, str], dict[str, Any]] = {}
    for row in rows:
        payloads = build_sync_payloads(
            row,
            resolved_vendor_code,
            resolved_vendor_id,
            market_code,
            tenant_id,
            inserted_by_tenant_id,
            gbp_currency_id,
        )
        if payloads is None:
            skipped_missing_key += 1
            continue
        insert_payload, update_payload = payloads
        key = (
            to_text(insert_payload["barcode"]).upper(),
            to_text(insert_payload["product_code"]).upper(),
        )
        deduped_inserts[key] = insert_payload
        deduped_updates[key] = update_payload

    existing_rows_full = fetch_all_scoped_products_full(
        client, resolved_vendor_id, market_code, tenant_id
    )
    existing_by_key: dict[tuple[str, str], list[dict[str, Any]]] = {}
    for item in existing_rows_full:
        key = (to_text(item.get("barcode")).upper(), to_text(item.get("product_code")).upper())
        if not key[0]:
            continue
        existing_by_key.setdefault(key, []).append(item)

    updates: list[tuple[int, dict[str, Any]]] = []
    inserts: list[dict[str, Any]] = []
    for key, insert_payload in deduped_inserts.items():
        existing_items = existing_by_key.get(key) or existing_by_key.get((key[0], ""), [])
        if existing_items:
            update_payload = dict(deduped_updates.get(key, {}))
            for existing_item in existing_items:
                row_id = existing_item["id"]
                final_update = dict(update_payload)
                if not to_text(existing_item.get("product_code")):
                    final_update["product_code"] = insert_payload["product_code"]
                updates.append((int(row_id), final_update))
        else:
            inserts.append(insert_payload)

    print(f"Input rows: {len(rows)}")
    print(f"Deduped rows: {len(deduped_inserts)}")
    print(f"Skipped missing barcode/key: {skipped_missing_key}")
    print(f"Existing scoped products: {len(existing_rows_full)}")
    print(f"Planned updates: {len(updates)}")
    print(f"Planned inserts: {len(inserts)}")
    print(
        f"Scope: vendor_code={resolved_vendor_code} vendor_id={resolved_vendor_id} "
        f"market={market_code} tenant_id={tenant_id}"
    )

    if args.dry_run:
        ensure_lookup_rows_for_new_inserts(
            client=client,
            vendor_id=resolved_vendor_id,
            vendor_code=resolved_vendor_code,
            inserts=inserts,
            chunk_size=max(1, args.chunk_size),
            dry_run=True,
            write_retries=max(1, args.write_retries),
            tenant_id=tenant_id,
        )
        print("Dry run complete. No DB writes.")
        return 0

    ensure_lookup_rows_for_new_inserts(
        client=client,
        vendor_id=resolved_vendor_id,
        vendor_code=resolved_vendor_code,
        inserts=inserts,
        chunk_size=max(1, args.chunk_size),
        dry_run=False,
        write_retries=max(1, args.write_retries),
        tenant_id=tenant_id,
    )

    update_failures = 0
    if updates:
        print("Applying row updates...", flush=True)
        start = time.perf_counter()

        def run_update(row_id: int, payload: dict[str, Any]) -> None:
            run_with_retries(
                lambda: client.update_row_by_id("products", row_id, payload),
                retries=max(1, args.write_retries),
            )

        with ThreadPoolExecutor(max_workers=max(1, args.update_workers)) as executor:
            futures = [executor.submit(run_update, row_id, payload) for row_id, payload in updates]
            done = 0
            for future in as_completed(futures):
                done += 1
                try:
                    future.result()
                except Exception as exc:
                    update_failures += 1
                    print(f"Update failed: {exc}", flush=True)
                if done % 25 == 0 or done == len(updates):
                    print_progress("Updates", done, len(updates), start)

    insert_failures = 0
    insert_batches = chunked(inserts, max(1, args.chunk_size))
    if insert_batches:
        print("Applying inserts...", flush=True)
        start = time.perf_counter()

        def run_insert_batch(batch: list[dict[str, Any]]) -> None:
            run_with_retries(
                lambda: client.insert_rows("products", batch),
                retries=max(1, args.write_retries),
            )

        with ThreadPoolExecutor(max_workers=max(1, args.insert_workers)) as executor:
            futures = [executor.submit(run_insert_batch, batch) for batch in insert_batches]
            done = 0
            for future in as_completed(futures):
                done += 1
                try:
                    future.result()
                except Exception as exc:
                    insert_failures += 1
                    print(f"Insert batch failed: {exc}", flush=True)
                if done % 5 == 0 or done == len(insert_batches):
                    print_progress("Insert batches", done, len(insert_batches), start)

    print(
        f"Done. update_failures={update_failures} insert_failures={insert_failures}",
        flush=True,
    )
    if not args.no_scope_reset and hide_missing_after_sync(update_failures, insert_failures):
        updated_ids = {row_id for row_id, _payload in updates}
        existing_ids = [int(item["id"]) for item in existing_rows_full if item.get("id") is not None]
        missing_ids = missing_scoped_product_ids(existing_ids, updated_ids)
        print(f"Marking {len(missing_ids)} products missing from this file unavailable...", flush=True)
        apply_scope_reset(
            client=client,
            scope_params=build_scope_params(resolved_vendor_id, market_code, tenant_id),
            product_ids=missing_ids,
            chunk_size=max(1, args.chunk_size),
            write_retries=max(1, args.write_retries),
        )
    elif not args.no_scope_reset:
        print("Skipping missing-SKU reset because writes failed.", flush=True)
    if update_failures or insert_failures:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
