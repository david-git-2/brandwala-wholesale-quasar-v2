#!/usr/bin/env python3
"""Export ELF stock Excel/CSV sheet to python/data/uk/out/elf_excel_data.json."""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import openpyxl

ROOT_DIR = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT_DIR / "python"))
from elf_excel_spec import (  # noqa: E402
    REQUIRED_ELF_COLUMNS,
    all_field_candidates,
    elf_status_is_available,
    normalize_barcode,
    sanitize_cell_text,
    strip_elf_model_prefix,
)

DEFAULT_XLSX = ROOT_DIR / "python" / "data" / "uk" / "elf_data.xlsx"
DEFAULT_CSV = ROOT_DIR / "python" / "data" / "uk" / "elf_data.csv"
DEFAULT_OUT_JSON = ROOT_DIR / "python" / "data" / "uk" / "out" / "elf_excel_data.json"
DEFAULT_HEADER_ROW = 5


def log(msg: str) -> None:
    print(msg, flush=True)


def normalize_header(h: str) -> str:
    text = str(h).strip().lower()
    text = re.sub(r"[^a-z0-9]+", "_", text)
    text = re.sub(r"_+", "_", text).strip("_")
    return text


def to_float_or_none(value: Any) -> float | None:
    if value is None:
        return None
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return float(value)
    text = sanitize_cell_text(value).replace(",", "")
    text = re.sub(r"[^0-9.\-]+", "", text)
    if text in ("", "-", ".", "-."):
        return None
    try:
        return float(text)
    except ValueError:
        return None


def to_int_or_none(value: Any) -> int | None:
    fval = to_float_or_none(value)
    if fval is None:
        return None
    ival = int(round(fval))
    return ival if ival > 0 else None


def resolve_input_path(explicit: str) -> Path:
    if explicit:
        path = Path(explicit).expanduser().resolve()
        if not path.exists():
            raise FileNotFoundError(f"ELF input file not found: {path}")
        return path
    for candidate in (DEFAULT_XLSX, DEFAULT_CSV):
        if candidate.exists():
            return candidate
    raise FileNotFoundError(
        f"Neither {DEFAULT_XLSX} nor {DEFAULT_CSV} exists. Pass --input or upload via elf:uploader."
    )


def read_sheet_rows(input_path: Path) -> list[list[Any]]:
    suffix = input_path.suffix.lower()
    if suffix == ".csv":
        with input_path.open("r", encoding="utf-8-sig", newline="") as handle:
            return [list(row) for row in csv.reader(handle)]
    wb = openpyxl.load_workbook(input_path, read_only=True, data_only=True)
    try:
        ws = wb[wb.sheetnames[0]]
        return [list(row) for row in ws.iter_rows(values_only=True)]
    finally:
        wb.close()


def resolve_column_map(headers: list[Any]) -> dict[str, int]:
    norm_to_idx: dict[str, int] = {}
    for idx, raw_name in enumerate(headers):
        name = sanitize_cell_text(raw_name)
        if not name:
            continue
        norm_to_idx.setdefault(normalize_header(name), idx)

    col_map: dict[str, int] = {}
    for key, aliases in all_field_candidates().items():
        for alias in aliases:
            idx = norm_to_idx.get(normalize_header(alias))
            if idx is not None:
                col_map[key] = idx
                break

    missing = [
        col["excel"]
        for col in REQUIRED_ELF_COLUMNS
        if col["key"] not in col_map
    ]
    if missing:
        raise ValueError(
            "Missing required ELF header(s): " + ", ".join(missing)
        )
    return col_map


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Export ELF Excel/CSV catalog to JSON.")
    parser.add_argument(
        "--input",
        default=os.getenv("PY_UK_ELF_INPUT_PATH", "").strip(),
        help="Input .xlsx or .csv path (defaults to elf_data.xlsx or elf_data.csv).",
    )
    parser.add_argument(
        "--outfile",
        default=str(DEFAULT_OUT_JSON),
        help="Output JSON path (default: python/data/uk/out/elf_excel_data.json).",
    )
    parser.add_argument(
        "--header-row",
        type=int,
        default=DEFAULT_HEADER_ROW,
        help=f"1-based header row number (default: {DEFAULT_HEADER_ROW}).",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    started = time.perf_counter()
    input_path = resolve_input_path(args.input)
    out_path = Path(args.outfile).expanduser().resolve()
    header_row = max(1, int(args.header_row))

    rows = read_sheet_rows(input_path)
    if len(rows) < header_row:
        raise ValueError(
            f"Header row {header_row} exceeds total rows ({len(rows)}) in {input_path.name}."
        )

    headers = rows[header_row - 1]
    col_map = resolve_column_map(headers)

    def cell(row: list[Any], key: str) -> Any:
        idx = col_map.get(key)
        if idx is None or idx >= len(row):
            return None
        return row[idx]

    products: list[dict[str, Any]] = []
    skipped_blank = 0
    for row in rows[header_row:]:
        model_number = sanitize_cell_text(cell(row, "model_number"))
        barcode_raw = sanitize_cell_text(cell(row, "barcode"))
        if not model_number and not barcode_raw:
            skipped_blank += 1
            continue

        status_raw = sanitize_cell_text(cell(row, "status"))
        price = to_float_or_none(cell(row, "price"))
        packing = to_int_or_none(cell(row, "packing"))
        norm_bc = normalize_barcode(barcode_raw)

        # Normalize Excel float-formatted barcode string if any
        if barcode_raw.endswith(".0") and barcode_raw[:-2].isdigit():
            barcode_raw = barcode_raw[:-2]

        products.append(
            {
                "model_number": model_number,
                "stripped_model_number": strip_elf_model_prefix(model_number),
                "barcode": barcode_raw,
                "normalized_barcode": norm_bc,
                "status": status_raw,
                "is_available": elf_status_is_available(status_raw),
                "price": price,
                "packing": packing,
                "brand": sanitize_cell_text(cell(row, "brand")),
                "description": sanitize_cell_text(cell(row, "description")),
            }
        )

    now = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    payload = {
        "meta": {
            "generatedAt": now,
            "sourceFile": input_path.name,
            "headerRow": header_row,
            "count": len(products),
            "skippedBlankRows": skipped_blank,
        },
        "products": products,
    }

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    elapsed = time.perf_counter() - started
    log(
        f"Exported {len(products)} ELF rows from {input_path.name} "
        f"(header_row={header_row}, skipped_blank={skipped_blank}) in {elapsed:.2f}s -> {out_path}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
