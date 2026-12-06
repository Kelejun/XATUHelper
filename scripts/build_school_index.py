#!/usr/bin/env python3
"""Offline school index builder for XATune from ShiGuangSchedule/shiguang_warehouse.

Uses only Python 3 standard library (+ macOS CoreFoundation pinyin transform when available).
Outputs:
  1. Raw-deflate compressed JSON index (`school-index.json.zlib`)
  2. Verbatim upstream MIT LICENSE (`shiguang-warehouse-LICENSE.txt`)
  3. Repo-root attribution notice (`THIRD_PARTY_NOTICES.md`)
  4. Optional filtering report (`--out-report`)
"""

import argparse
import ctypes
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import zlib
from collections import Counter


GENERIC_FOLDERS = {
    "zhengfang_jiaowu": "zf_new",
    "chaoxing_jiaowu": "chaoxing",
    "qingguo_jiaowu": "kingosoft",
    "urp_jiaowu": "urp",
}

SKIP_FOLDERS = {"GLOBAL_TOOLS"}

CUSTOM_SCHOOLS = [
    {
        "id": "ZCST",
        "name": "珠海科技学院",
        "initial": "Z",
        "pinyin": "zhuhaikejixueyuan",
        "initials": "zhkjxy",
        "adapters": [
            {
                "adapterId": "ZCST_01",
                "name": "珠海科技学院正方教务",
                "category": "bachelor",
                "url": "https://jw.zcst.edu.cn/xtgl/login_slogin.html",
                "engine": "zf_new",
                "hasDedicatedScript": False,
                "maintainer": "linpigeon",
                "sourcePath": "",
                "description": "适配珠海科技学院新版正方教务系统（根路径部署，无 /jwglxt 前缀）。登录后进入「学生个人课表」或直接在课表查询页点击导入，支持 JSON 接口、列表视图与网格视图。",
            }
        ],
    }
]


def clean_yaml_value(raw: str) -> str:
    val = raw.strip()
    if not val:
        return ""
    if val[0] in ('"', "'"):
        quote = val[0]
        out = []
        escaped = False
        for ch in val[1:]:
            if escaped:
                out.append(ch)
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                return "".join(out)
            else:
                out.append(ch)
        return "".join(out)
    return re.split(r"\s+#", val, maxsplit=1)[0].strip()


def parse_yaml_list(path: str, list_key: str) -> list[dict[str, str]]:
    items: list[dict[str, str]] = []
    current: dict[str, str] | None = None
    in_list = False
    with open(path, "r", encoding="utf-8-sig") as handle:
        for raw_line in handle:
            line = raw_line.rstrip("\r\n")
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            if re.match(rf"^{re.escape(list_key)}\s*:", stripped):
                in_list = True
                continue
            if not in_list:
                continue
            m_item = re.match(r"^\s*-\s*([A-Za-z0-9_]+)\s*:\s*(.*)$", line)
            if m_item:
                if current is not None:
                    items.append(current)
                current = {m_item.group(1): clean_yaml_value(m_item.group(2))}
                continue
            m_kv = re.match(r"^\s+([A-Za-z0-9_]+)\s*:\s*(.*)$", line)
            if m_kv and current is not None:
                current[m_kv.group(1)] = clean_yaml_value(m_kv.group(2))
    if current is not None:
        items.append(current)
    return items


class PinyinConverter:
    def __init__(self) -> None:
        self._cf = None
        self._t_latin = None
        cf_path = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
        try:
            cf = ctypes.CDLL(cf_path)
            cf.CFStringCreateMutableCopy.restype = ctypes.c_void_p
            cf.CFStringCreateMutableCopy.argtypes = [ctypes.c_void_p, ctypes.c_long, ctypes.c_void_p]
            cf.CFStringCreateWithCString.restype = ctypes.c_void_p
            cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
            cf.CFStringTransform.restype = ctypes.c_bool
            cf.CFStringTransform.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_bool]
            cf.CFStringGetCString.restype = ctypes.c_bool
            cf.CFStringGetCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
            cf.CFRelease.argtypes = [ctypes.c_void_p]
            k_utf8 = 0x08000100
            t_latin = cf.CFStringCreateWithCString(None, b"Any-Latin; Latin-ASCII; Lower", k_utf8)
            self._cf = cf
            self._t_latin = t_latin
            self._k_utf8 = k_utf8
        except OSError:
            self._cf = None

    def convert(self, text: str) -> tuple[str, str]:
        if self._cf and self._t_latin:
            s = self._cf.CFStringCreateWithCString(None, text.encode("utf-8"), self._k_utf8)
            m = self._cf.CFStringCreateMutableCopy(None, 0, s)
            self._cf.CFStringTransform(m, None, self._t_latin, False)
            buf = ctypes.create_string_buffer(max(256, len(text) * 16))
            self._cf.CFStringGetCString(m, buf, len(buf), self._k_utf8)
            self._cf.CFRelease(m)
            self._cf.CFRelease(s)
            latin = buf.value.decode("utf-8", errors="ignore")
            tokens = re.findall(r"[a-z0-9]+", latin)
            return "".join(tokens), "".join(tok[0] for tok in tokens if tok)

        ascii_tokens = re.findall(r"[a-z0-9]+", text.lower())
        joined = "".join(ascii_tokens)
        return joined, "".join(tok[0] for tok in ascii_tokens if tok)


def classify_engine(import_url: str, js_text: str, folder: str) -> str | None:
    if folder in GENERIC_FOLDERS:
        return GENERIC_FOLDERS[folder]

    u = (import_url or "").lower()
    jl = (js_text or "").lower()

    # 1. Chaoxing
    if "querykbforxsd" in jl or "sdpkkblist" in jl or "chaoxing" in jl or "chaoxing" in u or "fanya" in jl:
        return "chaoxing"
    # 2. Kingosoft
    if (
        "kingosoft" in jl
        or "kingo" in u
        or "znpk" in jl
        or "jwweb" in jl
        or "jwweb" in u
        or "showlessonscheduledetail" in jl
        or "wsxk" in jl
    ):
        return "kingosoft"
    # 3. New Shuwei / EAMS
    if "for-std/course-table" in jl or "for-std/course-table" in u or "schedule-table/datum" in jl or "course-table/get-data" in jl:
        return "eams_new"
    # 4. Classic Shuwei / EAMS
    if "coursetableforstd" in jl or "taskactivity" in jl or "eams" in jl or "eams" in u:
        return "eams_old"
    # 5. Old Zhengfang ASP.NET
    if "xskbcx.aspx" in jl or "default2.aspx" in u or ("__viewstate" in jl and ("table1" in jl or "xs_main" in jl)):
        return "zf_old"
    # 6. New Zhengfang
    if (
        "kbcx/xskbcx" in jl
        or "xskbcx_cxxskb" in jl
        or "jwglxt" in jl
        or "jwglxt" in u
        or ("kblist" in jl and ("xnm" in jl or "jcs" in jl or "xqj" in jl))
    ):
        return "zf_new"
    # 7. Qiangzhi
    if "jsxsd" in jl or "jsxsd" in u or "xskb_list.do" in jl or ("kbtable" in jl and ("kbcontent" in jl or "强智" in js_text or "qz" in jl)):
        return "qiangzhi"
    # 8. Wisedu
    if "jwapp" in jl or "jwapp" in u or "wisedu" in jl or "xskcb" in jl or "wdkb" in jl or "cxxszhxqkb" in jl:
        return "wisedu"
    # 9. URP (new + old)
    if (
        "thissemestercurriculum" in jl
        or ("datelist" in jl and "timeandplacelist" in jl)
        or "xkaction.do" in jl
        or "syxkaction.do" in jl
    ):
        return "urp"
    # 10. LY / Lianyi
    if "xsgrkbcx" in jl or "getcalendarweekdatas" in jl or "/new/student/xsgrkb" in jl or "jxfw" in jl:
        return "ly"

    return None


def map_category(raw_cat: str) -> str:
    upper = (raw_cat or "").strip().upper()
    if upper == "BACHELOR_AND_ASSOCIATE":
        return "bachelor"
    if upper == "POSTGRADUATE":
        return "postgraduate"
    return "general"


def raw_deflate(data: bytes) -> bytes:
    compressor = zlib.compressobj(level=9, wbits=-15)
    return compressor.compress(data) + compressor.flush()


def git_commit_sha(repo_path: str) -> str:
    try:
        out = subprocess.check_output(["git", "-C", repo_path, "rev-parse", "HEAD"], stderr=subprocess.DEVNULL)
        return out.decode("utf-8").strip()
    except Exception:
        return "unknown"


def main() -> int:
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    parser = argparse.ArgumentParser(description="Build compressed school index and dedicated scripts from shiguang_warehouse.")
    parser.add_argument("--warehouse", required=True, help="Path to local shiguang_warehouse checkout")
    parser.add_argument("--out-index", default=os.path.join(repo_root, "XatuHelper/Resources/school-index.json.zlib"))
    parser.add_argument("--out-scripts", default=os.path.join(repo_root, "XatuHelper/Resources/school-scripts.json.zlib"))
    parser.add_argument("--out-license", default=os.path.join(repo_root, "XatuHelper/Resources/shiguang-warehouse-LICENSE.txt"))
    parser.add_argument("--out-notices", default=os.path.join(repo_root, "THIRD_PARTY_NOTICES.md"))
    parser.add_argument("--out-report", default=None)
    parser.add_argument("--skip-syntax-check", action="store_true", help="Skip node --check on school scripts")
    args = parser.parse_args()

    warehouse = os.path.abspath(args.warehouse)
    root_index_path = os.path.join(warehouse, "index/root_index.yaml")
    license_path = os.path.join(warehouse, "LICENSE")
    if not os.path.exists(root_index_path):
        print(f"ERROR: missing {root_index_path}", file=sys.stderr)
        return 1
    if not os.path.exists(license_path):
        print(f"ERROR: missing {license_path}", file=sys.stderr)
        return 1

    pinyin_conv = PinyinConverter()
    schools_raw = parse_yaml_list(root_index_path, "schools")

    generic_templates = []
    schools_out = []
    skipped_items = []
    dedicated_scripts: dict[str, str] = {}
    engine_counts: Counter[str] = Counter()
    total_adapters_scanned = 0

    for s in schools_raw:
        school_id = s.get("id", "").strip()
        school_name = s.get("name", "").strip()
        initial = (s.get("initial", "") or "").strip().upper()[:1]
        folder = s.get("resource_folder", "").strip()
        if not school_id or not folder or folder in SKIP_FOLDERS:
            continue

        adapters_yaml = os.path.join(warehouse, "resources", folder, "adapters.yaml")
        if not os.path.exists(adapters_yaml):
            skipped_items.append((school_id, school_name, "-", "missing adapters.yaml"))
            continue

        adapters_raw = parse_yaml_list(adapters_yaml, "adapters")
        if folder in GENERIC_FOLDERS:
            engine = GENERIC_FOLDERS[folder]
            for a in adapters_raw:
                total_adapters_scanned += 1
                js_rel = a.get("asset_js_path", "").strip()
                generic_templates.append({
                    "engine": engine,
                    "name": a.get("adapter_name", "").strip() or school_name,
                    "maintainer": a.get("maintainer", "").strip() or "社区贡献者",
                    "sourcePath": f"resources/{folder}/{js_rel}" if js_rel else f"resources/{folder}",
                })
            continue

        matched_adapters = []
        for a in adapters_raw:
            total_adapters_scanned += 1
            adapter_id = a.get("adapter_id", "").strip()
            adapter_name = a.get("adapter_name", "").strip()
            import_url = a.get("import_url", "").strip()
            js_rel = a.get("asset_js_path", "").strip()
            maintainer = a.get("maintainer", "").strip() or "社区贡献者"
            description = a.get("description", "").strip()

            if not (import_url.startswith("http://") or import_url.startswith("https://")):
                skipped_items.append((school_id, school_name, adapter_id, "invalid or empty import_url"))
                continue

            js_path = os.path.join(warehouse, "resources", folder, js_rel) if js_rel else ""
            if not js_path or not os.path.exists(js_path):
                skipped_items.append((school_id, school_name, adapter_id, f"missing js file ({js_rel})"))
                continue

            with open(js_path, "r", encoding="utf-8", errors="replace") as jf:
                js_text = jf.read()

            source_path = f"resources/{folder}/{js_rel}"
            if source_path not in dedicated_scripts:
                if not args.skip_syntax_check:
                    check = subprocess.run(["node", "--check", js_path], capture_output=True, text=True)
                    if check.returncode != 0:
                        skipped_items.append((school_id, school_name, adapter_id, f"js syntax error: {check.stderr.strip()[:120]}"))
                        continue
                dedicated_scripts[source_path] = js_text

            engine = classify_engine(import_url, js_text, folder)
            engine_counts[engine or "custom"] += 1
            matched_adapters.append({
                "adapterId": adapter_id,
                "name": adapter_name or "默认教务",
                "category": map_category(a.get("category", "")),
                "url": import_url,
                "engine": engine,
                "hasDedicatedScript": True,
                "maintainer": maintainer,
                "sourcePath": source_path,
                "description": description,
            })

        if matched_adapters:
            py_full, py_initials = pinyin_conv.convert(school_name)
            if not initial:
                initial = (py_initials[:1] or "#").upper()
            schools_out.append({
                "id": school_id,
                "name": school_name,
                "initial": initial,
                "pinyin": py_full,
                "initials": py_initials,
                "adapters": matched_adapters,
            })

    existing_ids = {s["id"] for s in schools_out}
    for custom_school in CUSTOM_SCHOOLS:
        if custom_school["id"] not in existing_ids:
            schools_out.append(custom_school)

    schools_out.sort(key=lambda item: (item["initial"], item["pinyin"], item["name"]))
    total_included_adapters = sum(len(s["adapters"]) for s in schools_out)
    commit_sha = git_commit_sha(warehouse)
    generated_at = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    doc = {
        "metadata": {
            "schemaVersion": 2,
            "sourceRepository": "https://github.com/ShiGuangSchedule/shiguang_warehouse",
            "sourceCommit": commit_sha,
            "sourceLicense": "MIT",
            "generatedAt": generated_at,
            "schoolCount": len(schools_out),
            "adapterCount": total_included_adapters,
        },
        "genericTemplates": generic_templates,
        "schools": schools_out,
    }

    raw_json = json.dumps(doc, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    compressed = raw_deflate(raw_json)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_index)), exist_ok=True)
    with open(args.out_index, "wb") as out_f:
        out_f.write(compressed)

    scripts_doc = {
        "schemaVersion": 1,
        "sourceRepository": "https://github.com/ShiGuangSchedule/shiguang_warehouse",
        "sourceCommit": commit_sha,
        "generatedAt": generated_at,
        "scriptCount": len(dedicated_scripts),
        "scripts": dedicated_scripts,
    }
    scripts_raw_json = json.dumps(scripts_doc, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    scripts_compressed = raw_deflate(scripts_raw_json)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_scripts)), exist_ok=True)
    with open(args.out_scripts, "wb") as out_sf:
        out_sf.write(scripts_compressed)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_license)), exist_ok=True)
    shutil.copyfile(license_path, args.out_license)

    with open(license_path, "r", encoding="utf-8") as lf:
        license_text = lf.read().strip()

    notices_md = f"""# Third-Party Notices

## ShiGuangSchedule/shiguang_warehouse

XATune 的高校教务入口索引、各高校专属适配脚本及通用教务适配参考了开源项目 [ShiGuangSchedule/shiguang_warehouse](https://github.com/ShiGuangSchedule/shiguang_warehouse)（基于提交 `{commit_sha}`），并遵循其 **MIT License**：

- 原始仓库：<https://github.com/ShiGuangSchedule/shiguang_warehouse>
- 协议全文备份：`XatuHelper/Resources/shiguang-warehouse-LICENSE.txt`
- 每所高校适配条目的原始贡献者（`maintainer`）与来源路径（`sourcePath`）均完整保留于 `XatuHelper/Resources/school-index.json.zlib`，对应高校专属适配脚本完整打包于 `XatuHelper/Resources/school-scripts.json.zlib`，并在应用内的选校界面、导入菜单及「开源许可与致谢」页面中公开署名。

```text
{license_text}
```
"""
    with open(args.out_notices, "w", encoding="utf-8") as nf:
        nf.write(notices_md)

    if args.out_report:
        lines = [
            "# School Index Filtering Report",
            "",
            f"- Source commit: `{commit_sha}`",
            f"- Generated at: `{generated_at}`",
            f"- Total adapters scanned: {total_adapters_scanned}",
            f"- Included schools: **{len(schools_out)}**",
            f"- Included adapters: **{total_included_adapters}**",
            f"- Generic templates preserved: **{len(generic_templates)}**",
            f"- Excluded adapters: **{len(skipped_items)}**",
            "",
            "## Included Engine Distribution",
            "",
        ]
        for eng, cnt in engine_counts.most_common():
            lines.append(f"- `{eng}`: {cnt}")
        lines.extend(["", "## Excluded Adapters", ""])
        for sid, sname, aid, reason in skipped_items:
            lines.append(f"- `{sid}` ({sname}) / `{aid}`: {reason}")
        os.makedirs(os.path.dirname(os.path.abspath(args.out_report)), exist_ok=True)
        with open(args.out_report, "w", encoding="utf-8") as rf:
            rf.write("\n".join(lines) + "\n")

    print(
        f"Built {args.out_index}: {len(schools_out)} schools, {total_included_adapters} adapters, "
        f"{len(generic_templates)} generic templates "
        f"(raw={len(raw_json)}B, zlib={len(compressed)}B, excluded={len(skipped_items)})\n"
        f"Built {args.out_scripts}: {len(dedicated_scripts)} unique scripts "
        f"(raw={len(scripts_raw_json)}B, zlib={len(scripts_compressed)}B)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
