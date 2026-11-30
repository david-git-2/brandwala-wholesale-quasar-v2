import csv
import json
import os
import re
import subprocess
import sys
from datetime import datetime
from io import BytesIO, StringIO
from pathlib import Path

import openpyxl
import streamlit as st

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT_DIR / "python"))
from elf_excel_spec import REQUIRED_ELF_COLUMNS

ELF_DATA_DIR = ROOT_DIR / "python" / "data" / "uk"
ELF_JSON = ROOT_DIR / "python" / "data" / "uk" / "out" / "elf_excel_data.json"

DEFAULT_HEADER_ROW = 5
DEFAULT_TENANT_ID = 15


def env_positive_int(name: str) -> int:
    raw = (os.getenv(name) or "").strip()
    if raw.isdigit() and int(raw) > 0:
        return int(raw)
    return 0


def excel_col_index_to_letters(index: int) -> str:
    if index <= 0:
        return "A"
    letters = []
    n = index
    while n > 0:
        n, rem = divmod(n - 1, 26)
        letters.append(chr(ord("A") + rem))
    return "".join(reversed(letters))


def normalize_header(h: str) -> str:
    text = str(h).strip().lower()
    text = re.sub(r"[^a-z0-9]+", "_", text)
    text = re.sub(r"_+", "_", text).strip("_")
    return text


def read_header_preview(file_bytes: bytes, file_name: str, header_row: int) -> list[tuple[str, str]]:
    if file_name.lower().endswith(".csv"):
        text = file_bytes.decode("utf-8-sig", errors="replace")
        reader = csv.reader(StringIO(text))
        for idx, row in enumerate(reader, start=1):
            if idx == header_row:
                return [
                    (excel_col_index_to_letters(col_idx), str(val).strip() or "(empty)")
                    for col_idx, val in enumerate(row, start=1)
                ]
        return []

    wb = openpyxl.load_workbook(BytesIO(file_bytes), read_only=True, data_only=True)
    try:
        ws = wb[wb.sheetnames[0]]
        for row in ws.iter_rows(min_row=header_row, max_row=header_row):
            out = []
            for col_idx, cell in enumerate(row, start=1):
                column = getattr(cell, "column", None) or col_idx
                value = "" if getattr(cell, "value", None) is None else str(cell.value).strip()
                if getattr(cell, "column", None) is None and not value:
                    continue
                letter = excel_col_index_to_letters(column)
                out.append((letter, value or "(empty)"))
            return out
        return []
    finally:
        wb.close()


def match_required_headers(preview: list[tuple[str, str]]) -> dict[str, str]:
    by_norm: dict[str, str] = {}
    for letter, name in preview:
        if name == "(empty)":
            continue
        by_norm.setdefault(normalize_header(name), letter)
    found: dict[str, str] = {}
    for col in REQUIRED_ELF_COLUMNS:
        for alias in col["aliases"]:
            letter = by_norm.get(normalize_header(alias))
            if letter:
                found[col["key"]] = letter
                break
    return found


def backup_existing_file(target: Path) -> Path | None:
    if not target.exists():
        return None
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    dest = target.with_name(f"{target.stem}.{stamp}{target.suffix}")
    suffix = 2
    while dest.exists():
        dest = target.with_name(f"{target.stem}.{stamp}-{suffix}{target.suffix}")
        suffix += 1
    target.rename(dest)
    return dest


def read_row_count() -> int | None:
    if not ELF_JSON.exists():
        return None
    try:
        payload = json.loads(ELF_JSON.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    meta = payload.get("meta") if isinstance(payload, dict) else None
    if not isinstance(meta, dict):
        return None
    count = meta.get("count")
    return count if isinstance(count, int) else None


def markdown_table(headers: list[str], rows: list[list[str]]) -> str:
    def cell(value: str) -> str:
        return str(value).replace("|", "\\|").replace("\n", " ")

    head = "| " + " | ".join(cell(h) for h in headers) + " |"
    sep = "| " + " | ".join("---" for _ in headers) + " |"
    body = ["| " + " | ".join(cell(c) for c in row) + " |" for row in rows]
    return "\n".join([head, sep, *body])


st.set_page_config(page_title="ELF Stock uploader", layout="centered")
st.title("ELF Stock uploader")
st.write(
    "Drop the ELF International stock list (`.xlsx` or `.csv`), then verify the **header row** "
    "(default **5**). **Update-only**: only existing ELF products (`vendor_id=5`, `market_code=GB`) "
    "are updated; no new products are inserted, and `product_code`, `barcode`, `name`, `brand`, and `category` "
    "are never modified. Any scoped ELF product missing from the file is marked unavailable (`is_available = false`)."
)

uploaded = st.file_uploader("Drop an ELF stock file", type=["xlsx", "csv"])
header_row = st.number_input(
    "Header row (row with column names)",
    min_value=1,
    step=1,
    value=DEFAULT_HEADER_ROW,
    help="Row number that contains Model Number, Status, Barcode, Price Ex VAT, and Packing.",
)

st.subheader("Required headers")
st.markdown(
    markdown_table(
        ["File header", "Goes to", "Meaning"],
        [
            [
                col["excel"],
                col["db"].replace("products.", ""),
                col.get("note") or "Required",
            ]
            for col in REQUIRED_ELF_COLUMNS
        ],
    )
)

preview = None
found_headers: dict[str, str] = {}
if uploaded is not None:
    try:
        preview = read_header_preview(uploaded.getvalue(), uploaded.name or "", int(header_row))
    except Exception as exc:
        st.error(f"Could not read headers: {exc}")
        preview = None
    if preview:
        found_headers = match_required_headers(preview)
        st.subheader("This file")
        st.markdown(
            markdown_table(
                ["File header", "Column", "Status"],
                [
                    [
                        col["excel"],
                        found_headers.get(col["key"]) or "—",
                        "Found" if col["key"] in found_headers else "Missing",
                    ]
                    for col in REQUIRED_ELF_COLUMNS
                ],
            )
        )
        missing = [col["excel"] for col in REQUIRED_ELF_COLUMNS if col["key"] not in found_headers]
        if missing:
            st.error("Missing required header(s): " + ", ".join(missing))

tenant_id = st.number_input(
    "Tenant id",
    min_value=1,
    step=1,
    value=env_positive_int("PY_PRODUCTS_TENANT_ID") or DEFAULT_TENANT_ID,
    help="Tenant for ELF vendor scope. Default 15.",
)

run = st.button(
    "Save and run",
    type="primary",
    disabled=uploaded is None or st.session_state.get("running", False),
)
log_box = st.empty()

if run and uploaded is not None:
    missing = [col["excel"] for col in REQUIRED_ELF_COLUMNS if col["key"] not in found_headers]
    if int(tenant_id) < 1:
        st.error("Tenant id is required.")
    elif missing:
        st.error("Missing required header(s): " + ", ".join(missing))
    else:
        st.session_state["running"] = True
        ext = ".csv" if (uploaded.name or "").lower().endswith(".csv") else ".xlsx"
        target_file = ELF_DATA_DIR / f"elf_data{ext}"
        ELF_DATA_DIR.mkdir(parents=True, exist_ok=True)
        backup_path = backup_existing_file(target_file)
        target_file.write_bytes(uploaded.getvalue())

        export_flags = f"--input {target_file} --header-row {int(header_row)}"
        sync_flags = f"--tenant-id {int(tenant_id)} --vendor-id 5"
        env = os.environ.copy()
        env["PYTHONUNBUFFERED"] = "1"
        env["PY_PRODUCTS_TENANT_ID"] = str(int(tenant_id))
        env["CATALOG_REFRESH_SOURCE"] = "elf"
        env["CATALOG_UPLOAD_FILE_NAME"] = uploaded.name or target_file.name
        lines: list[str] = []
        if backup_path:
            lines.append(f"Backed up previous file to {backup_path.name}\n")
        lines.append(f"Saved {target_file.name}\n")
        lines.append(
            f'Running: make -C python elf-excel ELF_EXPORT_FLAGS="{export_flags}" '
            f'ELF_SYNC_FLAGS="{sync_flags}"\n\n'
        )
        log_box.code("".join(lines))

        proc = subprocess.Popen(
            [
                "make",
                "-C",
                str(ROOT_DIR / "python"),
                "elf-excel",
                f"ELF_EXPORT_FLAGS={export_flags}",
                f"ELF_SYNC_FLAGS={sync_flags}",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            env=env,
        )
        assert proc.stdout is not None
        for line in proc.stdout:
            lines.append(line)
            log_box.code("".join(lines[-400:]))
        code = proc.wait()
        st.session_state["running"] = False
        if code == 0:
            count = read_row_count()
            if count is not None:
                st.success(f"Done. Parsed {count} file rows and updated scoped ELF products.")
            else:
                st.success("Done.")
        else:
            st.error(f"Pipeline failed (exit {code}).")
