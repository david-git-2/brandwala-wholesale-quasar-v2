#!/usr/bin/env python3
"""Dump Brand Factory OrderLink catalog JSON (password-gated /api/c/<token>)."""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http.cookiejar import CookieJar
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from catalog_refresh_lib import add_tenant_argument, log_scrape, tenant_id_from_args

ROOT_DIR = SCRIPT_DIR.parents[2]
DEFAULT_OUT = ROOT_DIR / "python" / "data" / "uk" / "out" / "bf_data.json"
WEB_ENV_FILE = ROOT_DIR / "web" / ".env"
ROOT_ENV_FILE = ROOT_DIR / ".env"
DEFAULT_LINK = "https://orderlink.brandfactory.co.uk/c/SxiH0Gozq1tLxx8ftaP0XwiB"
TOKEN_RE = re.compile(r"/c/([A-Za-z0-9_-]+)")
PER_PAGE = 60


def load_env_file(path: Path) -> None:
    if not path.exists():
        return
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[7:].strip()
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if len(value) >= 2 and (
            (value.startswith('"') and value.endswith('"'))
            or (value.startswith("'") and value.endswith("'"))
        ):
            value = value[1:-1]
        if key:
            os.environ[key] = value


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Scrape Brand Factory OrderLink products to JSON.")
    p.add_argument("--url", default=os.environ.get("BF_ORDERLINK_URL", DEFAULT_LINK))
    p.add_argument("--password", default=os.environ.get("BF_PASSWORD", ""))
    p.add_argument("--outfile", default=str(DEFAULT_OUT))
    p.add_argument("--per", type=int, default=PER_PAGE)
    p.add_argument("--delay", type=float, default=0.15)
    p.add_argument("--limit", type=int, default=0, help="Stop after N products (0 = all).")
    p.add_argument("--skip-sync", action="store_true", help="Write JSON only; do not upsert products.")
    p.add_argument("--dry-run", action="store_true", help="After scrape, run product sync as dry-run.")
    add_tenant_argument(p, 15)
    return p.parse_args()


def token_from_url(url: str) -> str:
    m = TOKEN_RE.search(url)
    if not m:
        raise SystemExit("BF_ORDERLINK_URL must look like https://orderlink.brandfactory.co.uk/c/<token>")
    return m.group(1)


class OcClient:
    def __init__(self, origin: str, token: str) -> None:
        self.base = f"{origin}/api/c/{urllib.parse.quote(token)}"
        self.origin = origin
        self._opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(CookieJar()),
        )

    def request(self, method: str, path: str, payload: dict[str, Any] | None = None) -> Any:
        url = self.base if path == "" else f"{self.base}{path}"
        headers = {
            "accept": "application/json",
            "origin": self.origin,
        }
        body = None
        if payload is not None:
            headers["content-type"] = "application/json"
            headers["x-oc"] = "1"
            body = json.dumps(payload).encode()
        for attempt in range(4):
            req = urllib.request.Request(url, data=body, headers=headers, method=method)
            try:
                with self._opener.open(req, timeout=20) as resp:
                    raw = resp.read().decode()
                return json.loads(raw) if raw else None
            except urllib.error.HTTPError as e:
                raw = e.read().decode()
                try:
                    err = json.loads(raw)
                except json.JSONDecodeError:
                    err = {"raw": raw[:500]}
                msg = err.get("error", err) if isinstance(err, dict) else err
                if e.code >= 500 and attempt < 3:
                    time.sleep(1.0 * (attempt + 1))
                    continue
                raise SystemExit(f"{method} {path} -> HTTP {e.code}: {msg}") from None
            except (urllib.error.URLError, TimeoutError, OSError) as e:
                if attempt < 3:
                    time.sleep(1.0 * (attempt + 1))
                    continue
                raise SystemExit(f"{method} {path} -> network error: {e}") from None
        return None


def main() -> None:
    load_env_file(WEB_ENV_FILE)
    load_env_file(ROOT_ENV_FILE)
    args = parse_args()
    if not args.password:
        raise SystemExit("Set BF_PASSWORD in .env or pass --password")

    started = time.perf_counter()
    tenant_id = tenant_id_from_args(args, 15)

    parsed = urllib.parse.urlparse(args.url)
    origin = f"{parsed.scheme}://{parsed.netloc}"
    client = OcClient(origin, token_from_url(args.url))
    enter = client.request("POST", "/enter", {"password": args.password})
    if not (isinstance(enter, dict) and enter.get("ok") is True):
        raise SystemExit(f"enter failed: {enter}")

    shop = client.request("GET", "/shop")
    total_hint = None
    if isinstance(shop, dict):
        products_meta = shop.get("products")
        if isinstance(products_meta, dict):
            total_hint = products_meta.get("total")
        print(
            f"shop {shop.get('title')} {shop.get('currency')} "
            f"brands={len(shop.get('brands') or [])} products~{total_hint}",
            file=sys.stderr,
        )

    per = max(1, min(60, args.per))
    rows: list[dict[str, Any]] = []
    page = 1
    pages = 1
    while page <= pages:
        data = client.request("GET", f"/products?page={page}&per={per}")
        if not isinstance(data, dict):
            raise SystemExit(f"unexpected products payload: {data!r}")
        pages = int(data.get("pages") or 1)
        batch = list(data.get("rows") or [])
        rows.extend(batch)
        print(
            f"page {data.get('page')}/{pages} +{len(batch)} total={len(rows)}/{data.get('total')}",
            file=sys.stderr,
        )
        if args.limit and len(rows) >= args.limit:
            rows = rows[: args.limit]
            break
        if page >= pages:
            break
        page += 1
        if args.delay:
            time.sleep(args.delay)

    out = {
        "scraped_at": datetime.now(timezone.utc).isoformat(),
        "source": args.url.split("?")[0],
        "shop": shop,
        "products": rows,
    }
    outfile = Path(args.outfile)
    outfile.parent.mkdir(parents=True, exist_ok=True)
    outfile.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {len(rows)} products -> {outfile}")

    if args.skip_sync:
        return

    sync = SCRIPT_DIR / "sync_bf_products_to_supabase.py"
    cmd = [sys.executable, str(sync), "--input", str(outfile), "--tenant-id", str(tenant_id)]
    if args.dry_run:
        cmd.append("--dry-run")
    if args.limit:
        cmd.append("--no-scope-reset")
    print("syncing products vendor_id=22 vendor_code=BF ...", file=sys.stderr)
    rc = subprocess.call(cmd)
    if rc == 0 and not args.dry_run and not args.limit:
        log_scrape(
            source="bf",
            tenant_id=tenant_id,
            products_updated=len(rows),
            duration_seconds=max(1, round(time.perf_counter() - started)),
            source_url=origin,
        )
    raise SystemExit(rc)


if __name__ == "__main__":
    main()
