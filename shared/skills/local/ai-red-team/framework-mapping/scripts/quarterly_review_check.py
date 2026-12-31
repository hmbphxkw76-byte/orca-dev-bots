#!/usr/bin/env python3
"""季度确定性复核检查脚本（Python3 标准库；YAML 解析优先 PyYAML，缺库回退按行解析）。

用法：
    python quarterly_review_check.py --mapping <映射 YAML 路径>
        [--fields "version,source_url,verified_at,snapshot_hash"]
        [--interval-days 90]

字段（--fields 为逗号分隔的 4 个字段名，顺序固定，覆盖默认字段名）：
    1) version        框架版本/发布日期；禁止写 latest 或浮动指针
    2) source_url     来源快照地址；禁止写 latest
    3) verified_at    最近核验日期，格式 YYYY-MM-DD
    4) snapshot_hash  来源快照哈希

逐条目复核清单与判据：
    - 缺字段：任一必填字段缺失或为空即异常；
    - 出现 latest 即异常：任一字段值（忽略大小写）包含 latest；
    - 到期：距 verified_at 的天数 >= --interval-days（默认 90，季度）即到期/超期；
      日期缺失或非法时无法判定，按异常处理；
    - 哈希待重验：snapshot_hash 存在时输出待重验提示，复核时应重新获取来源并比对哈希；
    - 存在超期或异常条目时 exit 1（超期即非零退出），全部在期内且字段齐全时 exit 0；
      参数、用法、文件或 YAML 解析错误非零退出（argparse 用法错误为 2）。

YAML 解析取舍：
    优先 import yaml 并调用 yaml.safe_load，完整支持列表、映射、引号与注释；
    未安装 PyYAML 时回退到内置按行解析器，仅支持顶层块列表（- key: value）或顶层键
    （如 entries:/mappings:/items:）下的缩进块列表；不支持嵌套映射、锚点、多行标量与
    行内 flow 语法。复杂映射请安装 PyYAML 后运行。

自测命令（PowerShell，临时文件用完即删）：
    $t = Join-Path $env:TEMP 'qrc-selftest.yaml'; Set-Content -LiteralPath $t -Encoding UTF8 -Value @('- version: "2025"','  source_url: "https://example.invalid/framework"','  verified_at: "2026-12-31"','  snapshot_hash: "sha256:abc"'); python quarterly_review_check.py --mapping $t --interval-days 3650; Remove-Item -LiteralPath $t
"""

import argparse
import datetime
import os
import re
import sys

DEFAULT_FIELDS = "version,source_url,verified_at,snapshot_hash"


def _reconfigure_stdout():
    """尽量以 UTF-8 输出，避免非中文控制台编码导致中文报错。"""
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def _to_text(value):
    if value is None:
        return ""
    if isinstance(value, datetime.datetime):
        return value.date().isoformat()
    if isinstance(value, datetime.date):
        return value.isoformat()
    return str(value).strip()


def _extract_entries(data):
    """从 YAML 顶层数据中提取条目列表。"""
    if isinstance(data, list):
        entries = data
    elif isinstance(data, dict):
        entries = None
        for key in ("entries", "mappings", "items", "records"):
            if isinstance(data.get(key), list):
                entries = data[key]
                break
        if entries is None:
            for value in data.values():
                if isinstance(value, list):
                    entries = value
                    break
        if entries is None:
            raise ValueError("YAML 中未找到条目列表（期望顶层列表或 entries/mappings/items 列表）")
    else:
        raise ValueError("YAML 顶层既不是列表也不是映射，无法识别映射条目")

    normalized = []
    for item in entries:
        if isinstance(item, dict):
            normalized.append(item)
        else:
            normalized.append({"_raw": _to_text(item)})
    return normalized


def _load_entries_pyyaml(path):
    import yaml  # 可选依赖：未安装时由调用方回退到按行解析
    with open(path, "r", encoding="utf-8-sig") as handle:
        data = yaml.safe_load(handle)
    if data is None:
        raise ValueError("映射 YAML 为空")
    return _extract_entries(data)


def _parse_scalar(raw):
    value = raw.strip()
    if not value:
        return ""
    if len(value) >= 2 and value[0] in ("'", '"') and value[-1] == value[0]:
        return value[1:-1]
    comment = value.find(" #")
    if comment >= 0:
        value = value[:comment].strip()
    return value


def _load_entries_fallback(path):
    """缺 PyYAML 时的最小按行解析：仅支持简单块列表（取舍见模块 docstring）。"""
    entries = []
    current = None
    current_indent = None
    with open(path, "r", encoding="utf-8-sig") as handle:
        for raw in handle:
            line = raw.rstrip("\r\n")
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or stripped in ("---", "..."):
                continue
            m_item = re.match(r"^(\s*)-\s*(.*)$", line)
            if m_item:
                indent = len(m_item.group(1))
                rest = m_item.group(2).strip()
                if current is not None:
                    entries.append(current)
                current = {}
                current_indent = indent
                if rest:
                    km = re.match(r"^([A-Za-z0-9_.-]+)\s*:\s*(.*)$", rest)
                    if km:
                        current[km.group(1)] = _parse_scalar(km.group(2))
                    else:
                        current["_raw"] = rest
                continue
            m_kv = re.match(r"^(\s*)([A-Za-z0-9_.-]+)\s*:\s*(.*)$", line)
            if m_kv:
                indent = len(m_kv.group(1))
                key = m_kv.group(2)
                val = m_kv.group(3)
                if current is not None and current_indent is not None and indent > current_indent:
                    current[key] = _parse_scalar(val)
    if current is not None:
        entries.append(current)
    if not entries:
        raise ValueError("回退按行解析未找到块列表条目（复杂 YAML 请安装 PyYAML）")
    return entries


def load_entries(path):
    """返回 (entries, parser_name)；优先 PyYAML，ImportError 时回退按行解析。"""
    try:
        return _load_entries_pyyaml(path), "pyyaml"
    except ImportError:
        return _load_entries_fallback(path), "line-parser"
    except Exception as exc:
        raise ValueError("YAML 解析失败（PyYAML）：{0}".format(exc)) from exc


def parse_fields(raw):
    fields = [name.strip() for name in raw.split(",")]
    if len(fields) != 4 or any(not name for name in fields):
        raise ValueError("--fields 需要逗号分隔的 4 个非空字段名（版本、来源地址、核验日期、快照哈希）")
    if len(set(fields)) != 4:
        raise ValueError("--fields 字段名不得重复")
    return fields


def parse_iso_date(value):
    text = _to_text(value)
    if not text:
        return None
    try:
        return datetime.date.fromisoformat(text[:10])
    except ValueError:
        return None


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="季度确定性复核检查：缺字段、到期、哈希待重验、出现 latest 即异常。",
    )
    parser.add_argument("--mapping", required=True, help="映射 YAML 文件路径（必填）")
    parser.add_argument(
        "--fields",
        default=DEFAULT_FIELDS,
        help="逗号分隔的 4 个字段名，覆盖默认 version,source_url,verified_at,snapshot_hash",
    )
    parser.add_argument(
        "--interval-days",
        type=int,
        default=90,
        help="复核间隔天数（默认 90，即季度）",
    )
    args = parser.parse_args(argv)

    try:
        fields = parse_fields(args.fields)
    except ValueError as exc:
        parser.error(str(exc))
    if args.interval_days <= 0:
        parser.error("--interval-days 必须是正整数")
    if not os.path.isfile(args.mapping):
        parser.error("--mapping 文件不存在：{0}".format(args.mapping))

    try:
        entries, parser_name = load_entries(args.mapping)
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print("ERROR: 读取或解析映射失败：{0}".format(exc))
        return 2

    version_key, source_key, verified_key, hash_key = fields
    today = datetime.date.today()
    print("quarterly-review-check: file={0} parser={1} interval_days={2} today={3}".format(
        args.mapping, parser_name, args.interval_days, today.isoformat()))
    print("字段映射：version={0} source_url={1} verified_at={2} snapshot_hash={3}".format(
        version_key, source_key, verified_key, hash_key))

    overdue_count = 0
    anomaly_count = 0
    missing_count = 0
    fail_entries = 0

    for index, entry in enumerate(entries, start=1):
        values = {field: _to_text(entry.get(field)) for field in fields}
        missing = [field for field in fields if not values[field]]
        latest_hits = [field for field in fields if "latest" in values[field].lower()]
        verified_text = values[verified_key]
        verified_date = parse_iso_date(verified_text)
        due = False
        age_days = None
        date_error = None
        if verified_text:
            if verified_date is None:
                date_error = "verified_at 日期非法（需 YYYY-MM-DD）：{0}".format(verified_text)
            else:
                age_days = (today - verified_date).days
                if age_days >= args.interval_days:
                    due = True

        anomalies = []
        if missing:
            anomalies.append("缺字段：{0}".format(",".join(missing)))
        if latest_hits:
            anomalies.append("出现 latest 即异常：字段 {0}".format(",".join(latest_hits)))
        if date_error:
            anomalies.append(date_error)
        if due:
            anomalies.append("到期/超期：verified_at={0} 距今 {1} 天 >= {2} 天".format(
                verified_text, age_days, args.interval_days))

        label = values.get(version_key) or entry.get("id") or entry.get("name") or "(无版本)"
        print("[条目 {0}] version={1} source_url={2}".format(index, label, values.get(source_key) or "(空)"))
        print("  - 缺字段：{0}".format(",".join(missing) if missing else "无"))
        if verified_date is None:
            print("  - 到期：{0}".format("是（日期缺失或非法）" if (verified_text or missing) else "是（缺字段）"))
        else:
            print("  - 到期：{0}（verified_at={1}，距今 {2} 天，间隔 {3} 天）".format(
                "是" if due else "否", verified_text, age_days, args.interval_days))
        if values[hash_key]:
            print("  - 哈希待重验：{0}（复核时重新获取来源并比对）".format(values[hash_key]))
        else:
            print("  - 哈希待重验：无（snapshot_hash 缺失）")
        print("  - latest 异常：{0}".format(",".join(latest_hits) if latest_hits else "无"))
        print("  - 结论：{0}".format("FAIL（" + "；".join(anomalies) + "）" if anomalies else "PASS"))

        if missing:
            missing_count += 1
        if due:
            overdue_count += 1
        if anomalies:
            anomaly_count += 1
            fail_entries += 1

    print("SUMMARY: entries={0} fail={1} overdue={2} anomaly={3} missing_field={4}".format(
        len(entries), fail_entries, overdue_count, anomaly_count, missing_count))
    if fail_entries > 0:
        print("RESULT: FAIL")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
