#!/usr/bin/env python3
"""Validate and pack universal timetable extraction JS engines for XATune."""

import argparse
import json
import os
import re
import subprocess
import sys
import zlib


ENGINE_SPECS = [
    ("zf_new", "新正方教务", "新正方"),
    ("qiangzhi", "强智教务", "强智"),
    ("wisedu", "金智教务（今日校园）", "金智"),
    ("eams_old", "树维教务（经典版）", "树维"),
    ("eams_new", "新树维教务", "新树维"),
    ("ly", "联奕教务", "联奕"),
    ("urp", "URP 综合教务", "URP"),
    ("kingosoft", "青果教务", "青果"),
    ("chaoxing", "超星教务", "超星"),
    ("zf_old", "旧正方教务（WebForms）", "旧正方"),
]

FORBIDDEN_PATTERNS = [
    (re.compile(r"\bAndroidBridge(?:Promise)?\b"), "forbidden AndroidBridge reference"),
    (re.compile(r"\beval\s*\("), "forbidden eval() call"),
    (re.compile(r"\bnew\s+Function\b"), "forbidden new Function() call"),
    (re.compile(r"https?://"), "forbidden hardcoded external URL"),
]


def raw_deflate(data: bytes) -> bytes:
    compressor = zlib.compressobj(level=9, wbits=-15)
    return compressor.compress(data) + compressor.flush()


def audit_js_file(path: str, text: str, allow_bridge_shim: bool = False) -> None:
    try:
        subprocess.run(["node", "--check", path], check=True, capture_output=True, text=True)
    except subprocess.CalledProcessError as exc:
        raise RuntimeError(f"Syntax check failed for {path}:\n{exc.stderr}") from exc

    for pattern, reason in FORBIDDEN_PATTERNS:
        if allow_bridge_shim and "AndroidBridge" in reason:
            continue
        m = pattern.search(text)
        if m:
            raise RuntimeError(f"Security audit failed for {path}: {reason} ({m.group(0)})")


def main() -> int:
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    parser = argparse.ArgumentParser(description="Pack universal JS engines into raw-deflate JSON.")
    parser.add_argument("--engines-dir", default=os.path.join(repo_root, "UniversalEngines"))
    parser.add_argument("--out", default=os.path.join(repo_root, "XatuHelper/Resources/universal-engines.json.zlib"))
    args = parser.parse_args()

    common_path = os.path.join(args.engines_dir, "common.js")
    if not os.path.exists(common_path):
        print(f"ERROR: missing {common_path}", file=sys.stderr)
        return 1

    with open(common_path, "r", encoding="utf-8") as cf:
        common_js = cf.read()
    audit_js_file(common_path, common_js)

    shim_path = os.path.join(args.engines_dir, "shiguang_shim.js")
    if not os.path.exists(shim_path):
        print(f"ERROR: missing {shim_path}", file=sys.stderr)
        return 1

    with open(shim_path, "r", encoding="utf-8") as sf:
        shiguang_shim_js = sf.read()
    audit_js_file(shim_path, shiguang_shim_js, allow_bridge_shim=True)
    if "__XATUNE_SHIGUANG_RUN__" not in shiguang_shim_js:
        print(f"ERROR: {shim_path} does not define __XATUNE_SHIGUANG_RUN__", file=sys.stderr)
        return 1

    engines = []
    for engine_id, display_name, short_name in ENGINE_SPECS:
        js_path = os.path.join(args.engines_dir, f"{engine_id}.js")
        if not os.path.exists(js_path):
            print(f"ERROR: missing engine {js_path}", file=sys.stderr)
            return 1
        with open(js_path, "r", encoding="utf-8") as ef:
            script = ef.read()
        audit_js_file(js_path, script)
        if "__XATUNE_EXTRACT__" not in script:
            print(f"ERROR: {js_path} does not define __XATUNE_EXTRACT__", file=sys.stderr)
            return 1
        engines.append({
            "id": engine_id,
            "displayName": display_name,
            "shortName": short_name,
            "script": script,
        })

    bundle = {
        "schemaVersion": 2,
        "common": common_js,
        "shiguangShim": shiguang_shim_js,
        "engines": engines,
    }
    raw_json = json.dumps(bundle, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    compressed = raw_deflate(raw_json)

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "wb") as out_f:
        out_f.write(compressed)

    print(
        f"Packed {args.out}: {len(engines)} engines "
        f"(raw={len(raw_json)}B, zlib={len(compressed)}B)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
