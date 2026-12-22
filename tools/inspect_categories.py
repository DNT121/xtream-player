#!/usr/bin/env python3
"""
Xtream Codes Category & Structure Inspector
-------------------------------------------
Connects to your Xtream Codes server locally and exports a SANITIZED summary
of categories, counts, metadata availability, and naming patterns to JSON.

Privacy:
- Zero external dependencies (Python standard library only).
- Credentials and server URL are NEVER written to the output JSON.
- Output is saved next to this script as `categories_report.json`.
"""

from __future__ import annotations

import argparse
import getpass
import json
import os
import re
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


USER_AGENT = "XtreamInspector/1.0"
TIMEOUT_SECONDS = 45

COUNTRY_OR_LANG_TOKENS = {
    "AF", "AL", "AR", "AT", "AU", "BE", "BG", "BR", "CA", "CH", "CL", "CN",
    "CO", "CZ", "DE", "DK", "DZ", "EG", "EN", "ES", "EU", "FI", "FR", "GB",
    "GR", "HR", "HU", "IE", "IL", "IN", "IR", "IT", "JP", "KR", "LAT", "LB",
    "MA", "MX", "NL", "NO", "NZ", "PL", "PT", "RO", "RS", "RU", "SA", "SE",
    "SG", "SK", "TN", "TR", "UA", "UK", "US", "USA", "VIP", "VO", "VOSTFR",
    "MULTI", "INT", "WORLD", "ARAB", "ARABIC", "FRENCH", "ENGLISH", "SPANISH",
    "GERMAN", "ITALIAN", "DUTCH", "PORTUGUESE", "TURKISH", "KIDS", "SPORT",
    "SPORTS", "MUSIC", "NEWS", "MOVIES", "CINEMA", "SERIES", "DOCS", "DOCU",
    "DOCUMENTARY", "4K", "UHD", "FHD", "HD", "SD", "HEVC", "RAW", "PPV", "XXX",
}


def normalize_server_input(raw_url: str, username: str, password: str) -> tuple[str, str, str]:
    raw_url = raw_url.strip()
    if not raw_url:
        raise ValueError("Server URL cannot be empty.")

    if not re.match(r"^https?://", raw_url, re.IGNORECASE):
        raw_url = "http://" + raw_url

    parsed = urllib.parse.urlparse(raw_url)
    qs = urllib.parse.parse_qs(parsed.query)

    # Allow pasting a full get.php / player_api.php URL
    if not username and "username" in qs:
        username = qs["username"][0]
    if not password and "password" in qs:
        password = qs["password"][0]

    base = f"{parsed.scheme}://{parsed.netloc}"
    path = parsed.path.rstrip("/")
    for suffix in ("/player_api.php", "/get.php", "/xmltv.php"):
        if path.lower().endswith(suffix):
            path = path[: -len(suffix)]
            break
    base_url = (base + path).rstrip("/")

    if not username.strip():
        raise ValueError("Username cannot be empty.")
    if not password:
        raise ValueError("Password cannot be empty.")

    return base_url, username.strip(), password


def build_api_url(base_url: str, username: str, password: str, action: str | None = None) -> str:
    params = {"username": username, "password": password}
    if action:
        params["action"] = action
    return f"{base_url}/player_api.php?{urllib.parse.urlencode(params)}"


def fetch_json(url: str, allow_insecure_ssl: bool = False) -> Any:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    context = None
    if allow_insecure_ssl and url.lower().startswith("https://"):
        context = ssl._create_unverified_context()

    with urllib.request.urlopen(req, timeout=TIMEOUT_SECONDS, context=context) as resp:
        raw = resp.read()
        encoding = resp.headers.get_content_charset() or "utf-8"
        text = raw.decode(encoding, errors="replace")
        return json.loads(text)


def check_xmltv(base_url: str, username: str, password: str, allow_insecure_ssl: bool = False) -> dict[str, Any]:
    params = urllib.parse.urlencode({"username": username, "password": password})
    url = f"{base_url}/xmltv.php?{params}"
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    context = None
    if allow_insecure_ssl and url.lower().startswith("https://"):
        context = ssl._create_unverified_context()

    try:
        with urllib.request.urlopen(req, timeout=20, context=context) as resp:
            sample = resp.read(512).decode("utf-8", errors="replace")
            content_length = resp.headers.get("Content-Length")
            return {
                "reachable": True,
                "status_code": resp.status,
                "content_type": resp.headers.get("Content-Type"),
                "content_length_bytes": int(content_length) if content_length and content_length.isdigit() else None,
                "looks_like_xmltv": "<tv" in sample.lower() or "<?xml" in sample.lower(),
            }
    except Exception as exc:
        return {"reachable": False, "error": type(exc).__name__}


def format_timestamp(ts: Any) -> str | None:
    if ts is None or str(ts).strip() in ("", "0", "null"):
        return None
    try:
        return datetime.fromtimestamp(int(str(ts)), tz=timezone.utc).strftime("%Y-%m-%d")
    except Exception:
        return None


def detect_prefix(name: str) -> tuple[str | None, str | None]:
    """Detect common IPTV category prefix and separator patterns."""
    s = name.strip()
    if not s:
        return None, None

    # Bracketed prefix: [FR] Movies, (US) News, 【AR】 Live
    m = re.match(r"^[\[\(\{【]([^\]\)\}】]{1,12})[\]\)\}】]\s*(.*)$", s)
    if m:
        return m.group(1).strip().upper(), "brackets"

    # Pipe / colon / slash / arrow / dash separator near the start
    m = re.match(r"^([^|:/\\>–—\-]{1,16})\s*(\|\||[|:/\\>–—\-]+)\s*(.*)$", s)
    if m:
        token = m.group(1).strip()
        sep = m.group(2).strip()
        return token.upper(), sep

    # Leading short uppercase code followed by space
    m = re.match(r"^([A-Z]{2,5})\s+(.+)$", s)
    if m and m.group(1) in COUNTRY_OR_LANG_TOKENS:
        return m.group(1), "space"

    return None, None


def analyze_category_patterns(categories: list[dict[str, Any]]) -> dict[str, Any]:
    prefix_counts: Counter[str] = Counter()
    sep_counts: Counter[str] = Counter()
    keyword_hits: Counter[str] = Counter()

    for cat in categories:
        name = str(cat.get("category_name") or "")
        prefix, sep = detect_prefix(name)
        if prefix:
            prefix_counts[prefix] += 1
        if sep:
            sep_counts[sep] += 1

        tokens = re.findall(r"[A-Za-z0-9]+", name.upper())
        for tok in set(tokens):
            if tok in COUNTRY_OR_LANG_TOKENS:
                keyword_hits[tok] += 1

    return {
        "total_categories": len(categories),
        "top_prefixes": prefix_counts.most_common(40),
        "separators": sep_counts.most_common(15),
        "common_keywords": keyword_hits.most_common(40),
    }


def summarize_section(
    section_name: str,
    categories: list[dict[str, Any]],
    items: list[dict[str, Any]],
    include_samples: bool = True,
) -> dict[str, Any]:
    cat_items: dict[str, list[dict[str, Any]]] = defaultdict(list)
    multi_cat_count = 0
    uncategorized = 0

    for item in items:
        cat_ids = item.get("category_ids")
        cid = str(item.get("category_id") or "").strip()

        if isinstance(cat_ids, list) and len(cat_ids) > 1:
            multi_cat_count += 1

        if cid:
            cat_items[cid].append(item)
        elif isinstance(cat_ids, list) and cat_ids:
            cat_items[str(cat_ids[0])].append(item)
        else:
            uncategorized += 1

    # Metadata stats
    ext_counts: Counter[str] = Counter()
    genre_counts: Counter[str] = Counter()
    has_icon = 0
    has_epg = 0
    has_archive = 0
    has_rating = 0
    has_tmdb = 0
    has_year = 0
    has_added = 0
    year_re = re.compile(r"\b(19|20)\d{2}\b")

    for item in items:
        if item.get("stream_icon") or item.get("cover"):
            has_icon += 1
        if item.get("epg_channel_id"):
            has_epg += 1
        if str(item.get("tv_archive") or "0") == "1":
            has_archive += 1
        if item.get("rating") not in (None, "", "0", 0):
            has_rating += 1
        if item.get("tmdb") not in (None, "", "0", 0):
            has_tmdb += 1
        if item.get("added") or item.get("last_modified"):
            has_added += 1

        name = str(item.get("name") or "")
        if item.get("year") or item.get("releaseDate") or year_re.search(name):
            has_year += 1

        ext = str(item.get("container_extension") or "").strip().lower()
        if ext:
            ext_counts[ext] += 1

        genre_raw = str(item.get("genre") or "").strip()
        if genre_raw:
            for g in re.split(r"[,/|]+", genre_raw):
                g_clean = g.strip()
                if g_clean:
                    genre_counts[g_clean] += 1

    known_cat_ids = {str(c.get("category_id") or "") for c in categories}
    orphan_counts = {cid: len(lst) for cid, lst in cat_items.items() if cid not in known_cat_ids}

    category_rows = []
    for cat in categories:
        cid = str(cat.get("category_id") or "")
        name = str(cat.get("category_name") or "").strip()
        grouped = cat_items.get(cid, [])
        row: dict[str, Any] = {
            "category_id": cid,
            "category_name": name,
            "parent_id": cat.get("parent_id"),
            "item_count": len(grouped),
        }
        prefix, sep = detect_prefix(name)
        if prefix:
            row["detected_prefix"] = prefix
            row["detected_separator"] = sep

        if section_name == "live" and grouped:
            row["with_epg_count"] = sum(1 for x in grouped if x.get("epg_channel_id"))
            row["with_archive_count"] = sum(1 for x in grouped if str(x.get("tv_archive") or "0") == "1")

        if section_name == "vod" and grouped:
            row_exts = Counter(str(x.get("container_extension") or "unknown").lower() for x in grouped)
            row["extensions"] = dict(row_exts.most_common(6))

        if include_samples and grouped:
            row["sample_names"] = [str(x.get("name") or "").strip() for x in grouped[:3]]

        category_rows.append(row)

    total = len(items)
    stats: dict[str, Any] = {
        "total_items": total,
        "total_categories": len(categories),
        "empty_categories": sum(1 for r in category_rows if r["item_count"] == 0),
        "uncategorized_items": uncategorized,
        "orphan_category_ids": orphan_counts,
        "items_in_multiple_categories": multi_cat_count,
        "has_poster_or_icon": has_icon,
        "has_rating": has_rating,
        "has_year_or_release_date": has_year,
        "has_added_or_modified_ts": has_added,
        "has_tmdb_id": has_tmdb,
    }
    if section_name == "live":
        stats["has_epg_id"] = has_epg
        stats["has_catchup_archive"] = has_archive
    if ext_counts:
        stats["container_extensions"] = dict(ext_counts.most_common(15))
    if genre_counts:
        stats["top_genres"] = genre_counts.most_common(30)

    return {
        "stats": stats,
        "patterns": analyze_category_patterns(categories),
        "categories": category_rows,
    }


def scrub_secrets(obj: Any, secrets: list[str]) -> Any:
    """Recursively replace any accidental occurrence of sensitive strings."""
    if isinstance(obj, str):
        cleaned = obj
        for s in secrets:
            if s and len(s) >= 3:
                cleaned = re.sub(re.escape(s), "[REDACTED]", cleaned, flags=re.IGNORECASE)
        return cleaned
    if isinstance(obj, list):
        return [scrub_secrets(v, secrets) for v in obj]
    if isinstance(obj, dict):
        return {k: scrub_secrets(v, secrets) for k, v in obj.items()}
    return obj


def safe_fetch_list(
    label: str,
    base_url: str,
    username: str,
    password: str,
    action: str,
    allow_insecure_ssl: bool,
) -> list[dict[str, Any]]:
    print(f"  -> Fetching {label}...", end=" ", flush=True)
    try:
        data = fetch_json(build_api_url(base_url, username, password, action), allow_insecure_ssl)
        if isinstance(data, list):
            print(f"{len(data)} entries")
            return data
        print("unexpected response format (expected list)")
        return []
    except Exception as exc:
        print(f"failed ({type(exc).__name__}: {exc})")
        return []


def main() -> int:
    parser = argparse.ArgumentParser(description="Export sanitized Xtream category structure to JSON.")
    parser.add_argument("--url", help="Server base URL (or full M3U/player_api URL)")
    parser.add_argument("--username", help="Xtream username")
    parser.add_argument("--password", help="Xtream password (omit to be prompted securely)")
    parser.add_argument(
        "--out",
        default=str(Path(__file__).resolve().parent / "categories_report.json"),
        help="Output JSON file path",
    )
    parser.add_argument("--no-samples", action="store_true", help="Do not include 3 sample stream names per category")
    parser.add_argument("--insecure", action="store_true", help="Ignore SSL certificate errors")
    args = parser.parse_args()

    print("=== Xtream Category & Structure Inspector ===")
    print("Credentials are only used locally to query the API and are NEVER saved.\n")

    raw_url = args.url or input("Server URL (e.g. http://provider.com:8080): ").strip()
    raw_user = args.username or os.environ.get("XTREAM_USERNAME") or input("Username: ").strip()
    raw_pass = args.password or os.environ.get("XTREAM_PASSWORD") or getpass.getpass("Password (hidden): ")

    try:
        base_url, username, password = normalize_server_input(raw_url, raw_user, raw_pass)
    except ValueError as exc:
        print(f"\nError: {exc}")
        return 1

    print("\nConnecting to Xtream API...")
    try:
        auth_data = fetch_json(build_api_url(base_url, username, password), allow_insecure_ssl=args.insecure)
    except urllib.error.HTTPError as exc:
        print(f"HTTP error while authenticating: {exc.code} {exc.reason}")
        return 1
    except Exception as exc:
        print(f"Connection failed: {type(exc).__name__}: {exc}")
        if "CERTIFICATE_VERIFY_FAILED" in str(exc):
            print("Tip: retry with --insecure if the server uses a self-signed certificate.")
        return 1

    user_info = auth_data.get("user_info") or {}
    server_info = auth_data.get("server_info") or {}
    if str(user_info.get("auth") or "0") != "1":
        print(f"Authentication rejected (status: {user_info.get('status')}). Please check your credentials.")
        return 1

    print("Authenticated! Account status:", user_info.get("status"))

    sanitized_account = {
        "status": user_info.get("status"),
        "is_trial": user_info.get("is_trial"),
        "active_connections": user_info.get("active_cons"),
        "max_connections": user_info.get("max_connections"),
        "allowed_output_formats": user_info.get("allowed_output_formats") or [],
        "expires_at": format_timestamp(user_info.get("exp_date")),
        "created_at": format_timestamp(user_info.get("created_at")),
        "server_timezone": server_info.get("timezone"),
        "server_protocol": server_info.get("server_protocol"),
    }

    print("\nFetching categories and library metadata (this may take 10-30s on large servers)...")
    live_cats = safe_fetch_list("live categories", base_url, username, password, "get_live_categories", args.insecure)
    live_streams = safe_fetch_list("live streams", base_url, username, password, "get_live_streams", args.insecure)

    vod_cats = safe_fetch_list("VOD categories", base_url, username, password, "get_vod_categories", args.insecure)
    vod_streams = safe_fetch_list("VOD movies", base_url, username, password, "get_vod_streams", args.insecure)

    series_cats = safe_fetch_list("series categories", base_url, username, password, "get_series_categories", args.insecure)
    series_list = safe_fetch_list("series list", base_url, username, password, "get_series", args.insecure)

    print("  -> Checking XMLTV EPG endpoint...", end=" ", flush=True)
    xmltv_info = check_xmltv(base_url, username, password, allow_insecure_ssl=args.insecure)
    print("reachable" if xmltv_info.get("reachable") else f"unavailable ({xmltv_info.get('error')})")

    include_samples = not args.no_samples
    report = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "account_summary": sanitized_account,
        "xmltv_epg": xmltv_info,
        "live": summarize_section("live", live_cats, live_streams, include_samples),
        "vod": summarize_section("vod", vod_cats, vod_streams, include_samples),
        "series": summarize_section("series", series_cats, series_list, include_samples),
    }

    # Extra safety: scrub host, username, and password from every field before saving
    parsed_base = urllib.parse.urlparse(base_url)
    secrets = [base_url, parsed_base.netloc, parsed_base.hostname or "", username, password]
    report = scrub_secrets(report, secrets)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")

    print("\n=== Summary ===")
    print(f"Live TV : {report['live']['stats']['total_categories']:4d} categories | {report['live']['stats']['total_items']:6d} channels | EPG IDs: {report['live']['stats']['has_epg_id']}")
    print(f"VOD     : {report['vod']['stats']['total_categories']:4d} categories | {report['vod']['stats']['total_items']:6d} movies   | Formats: {report['vod']['stats'].get('container_extensions', {})}")
    print(f"Series  : {report['series']['stats']['total_categories']:4d} categories | {report['series']['stats']['total_items']:6d} series")
    print(f"Formats : allowed output formats = {sanitized_account['allowed_output_formats']}")
    print(f"\nSaved sanitized report to:\n  {out_path}")
    print("You can inspect it before sharing — it contains zero credentials or server URLs.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
