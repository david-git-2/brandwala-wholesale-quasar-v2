"""Required ELF Excel/CSV headers, status mapping, and matching helpers."""

import re

FORMULA_TEXT_RE = re.compile(
    r"^=|_xlfn\.|\b(?:XLOOKUP|VLOOKUP|HLOOKUP|INDEX|MATCH)\s*\(",
    re.IGNORECASE,
)

# Common ELF vendor SKU prefixes on Model Number (used only for in-memory matching)
ELF_PREFIX_RE = re.compile(
    r"^(RE|REV|BRN|WA|FIRE|KE|PH|BA|OM|RH|SAL|PAN|DE|GE|GO|GR|HO|MOR|PRO|RU|SO|SON|TEF|TEL|TOMY|TO|TRE|VICK|AND|AMP|BI|CON)[-_]+",
    re.IGNORECASE,
)


def sanitize_cell_text(value) -> str:
    """Return cell text; empty when missing or an unresolved Excel formula."""
    if value is None:
        return ""
    text = str(value).strip()
    if not text:
        return ""
    if FORMULA_TEXT_RE.search(text):
        return ""
    return text


def normalize_barcode(value) -> str:
    """Normalize barcode text for matching (handles Excel float strings and leading zeros)."""
    text = sanitize_cell_text(value)
    if not text:
        return ""
    # Handle Excel numeric strings like "5038061142426.0"
    if text.endswith(".0") and text[:-2].isdigit():
        text = text[:-2]
    digits = re.sub(r"\s+", "", text)
    stripped = digits.lstrip("0")
    return stripped or digits


def strip_elf_model_prefix(model: str) -> str:
    """Strip ELF brand prefix (e.g. RE-, REV-) in memory for matching against DB product_code."""
    text = sanitize_cell_text(model).upper()
    if not text:
        return ""
    return ELF_PREFIX_RE.sub("", text).strip()


def elf_status_is_available(status: str) -> bool:
    """Map ELF Status column to boolean is_available."""
    text = sanitize_cell_text(status).upper()
    if not text:
        return False
    if text.startswith("NO") or text.startswith("NEXT"):
        return False
    return True


REQUIRED_ELF_COLUMNS = [
    {
        "key": "model_number",
        "excel": "Model Number",
        "db": "match key (product_code)",
        "aliases": ["model number", "model_number", "model", "product_code", "product code", "sku"],
        "row_required": True,
        "note": "Fallback match key against DB product_code (never overwrites DB).",
    },
    {
        "key": "status",
        "excel": "Status",
        "db": "products.is_available",
        "aliases": ["status", "availability", "stock status"],
        "row_required": True,
        "note": "NO* / NEXT-PRICE -> false; IN* / LAST* -> true.",
    },
    {
        "key": "barcode",
        "excel": "Barcode",
        "db": "match key (barcode)",
        "aliases": ["barcode", "bar code", "ean", "ean13", "upc"],
        "row_required": False,
        "note": "Primary match key against DB barcode (leading zeros normalized).",
    },
    {
        "key": "price",
        "excel": "Price Ex VAT",
        "db": "products.list_price_amount",
        "aliases": ["price ex vat", "price_ex_vat", "price", "unit_price", "unit price", "each"],
        "row_required": True,
        "note": "Unit price in GBP (list_price_currency_id = GBP).",
    },
    {
        "key": "packing",
        "excel": "Packing",
        "db": "products.minimum_order_quantity",
        "aliases": ["packing", "pack", "case_size", "case size", "carton qty", "moq"],
        "row_required": False,
        "note": "Updates minimum_order_quantity when positive.",
    },
]

OPTIONAL_ELF_COLUMNS = [
    {
        "key": "brand",
        "excel": "Brand",
        "aliases": ["brand"],
        "note": "Informational only (not synced).",
    },
    {
        "key": "description",
        "excel": "Description",
        "aliases": ["description", "product description", "name"],
        "note": "Informational only (not synced).",
    },
]


def required_field_candidates() -> dict[str, list[str]]:
    return {col["key"]: list(col["aliases"]) for col in REQUIRED_ELF_COLUMNS}


def optional_field_candidates() -> dict[str, list[str]]:
    return {col["key"]: list(col["aliases"]) for col in OPTIONAL_ELF_COLUMNS}


def all_field_candidates() -> dict[str, list[str]]:
    out = required_field_candidates()
    out.update(optional_field_candidates())
    return out
