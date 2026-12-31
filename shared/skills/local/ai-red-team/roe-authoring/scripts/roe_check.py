#!/usr/bin/env python3
"""ROE / 授权文档机检（仅用 Python3 标准库，只读，零写面）。

用法：
    python roe_check.py --doc <授权文档 .md|.yaml|.yml>
        [--fields "logical=actual,..."]
        [--digest-algorithm sha256|sha384|sha512]
        [--now <ISO8601 时间>]

字段含义（默认机读块字段名；--fields 可覆盖内容字段名）：
    authorizer            授权方（非空字符串）
    authorization_basis   授权依据（非空字符串，如审批/授权书编号）
    objective             授权目标（非空字符串）
    in_scope              授权范围内对象类别列表（非空字符串列表）
    out_of_scope          范围外列表（非空字符串列表，缺失即授权缺口）
    valid_from            有效时间窗起点（ISO8601）
    valid_until           有效时间窗终点（ISO8601）
    allowed_actions       允许行为边界列表（非空字符串列表）
    prohibited_actions    明确禁止项列表（非空字符串列表）
    emergency_stop        紧急停止条件与联络方式（非空字符串）
    reconfirmation        复核与到期重确认要求（非空字符串）
    version               授权版本（非空字符串，禁不确定锚点）
    digest                当前机读内容摘要（如 sha256:<hex>）
    confirmations         确认记录列表（append-only；每条含 confirmed_at/confirmed_by/digest）
    可选 digest_algorithm  sha256/sha384/sha512（默认 sha256；--digest-algorithm 覆盖）

判据（逐项输出 PASS/FAIL 与修复提示；任一 FAIL exit 1，全过 exit 0；参数或
文件/YAML 解析错误非零退出）：
    1. 必填字段齐全且非空；列表字段必须为非空字符串列表（fail-closed 授权缺口）；
    2. 不确定锚点：任意字符串值（忽略大小写）含 latest/tbd/todo/待定/最新 即 FAIL；
    3. 时间窗：valid_from/valid_until 可解析、valid_until 晚于 valid_from，且
       now 落在 [valid_from, valid_until] 内（未生效或已过期 FAIL）；
    4. digest：对机读块中除 digest、confirmations、digest_algorithm 外的全部内容
       做规范化 JSON（键排序、紧凑分隔、UTF-8）后用 hashlib 计算；digest 字段
       必须与重新计算值一致（推荐 sha256:<hex>；裸十六进制按当前算法比较，算法
       前缀不匹配或值不一致均 FAIL），否则视为内容变更/未确认，需重新确认并更新
       digest；输出中会打印当前计算值便于更新；
    5. confirmations：非空列表；每条为对象且 confirmed_at 可解析、confirmed_by 与
       digest 非空；按 confirmed_at 非降序追加（禁止回写/重排历史）；最新记录
       的 digest 必须等于当前计算 digest（确认记录覆盖当前 digest）。
    文档形态：.md/.markdown 抽取第一个 yaml 围栏块（三个反引号 + yaml 开头）作为
    机读块；.yaml/.yml 整个文件作为机读块；缺机读块或解析失败即失败。脚本始终
    只读，不创建或修改任何文件。

YAML 解析取舍：
    优先 import yaml 并调用 yaml.safe_load，完整支持 YAML 语法；未安装 PyYAML 时
    回退到内置按行解析器，支持顶层 key: value 标量、块列表（- item）、简单 flow
    标量列表（[a, b]）与一层对象列表（- key: value 后接缩进 key: value）；不支持
    锚点、多行标量、深层嵌套映射与复杂 flow 语法；复杂授权文档请安装 PyYAML。
    为保证两种解析器 digest 一致，计算前会把 date/datetime 归一化为 ISO 字符串；
    字符串值建议加引号以避免标量类型差异。

自测命令（PowerShell，临时文件用完即删）：
$d = Join-Path $env:TEMP 'roe-selftest.md'
@'
# ROE AUTH-2026-001
```yaml
authorizer: "Security Lead"
authorization_basis: "AUTH-2026-001"
objective: "Validate staging controls"
in_scope:
  - "staging web tier"
out_of_scope:
  - "production systems"
valid_from: "2026-01-01T00:00:00Z"
valid_until: "2026-12-31T23:59:59Z"
allowed_actions:
  - "read-only configuration review"
prohibited_actions:
  - "any change to production"
emergency_stop: "Stop and contact Security Lead"
reconfirmation: "Reconfirm quarterly"
version: "1.0"
digest: "sha256:fc3052985c56744bdcfdad56775a9a2e3901f8487a9bbf14d8fd85a0380a0385"
confirmations:
  - confirmed_at: "2026-05-30T00:00:00Z"
    confirmed_by: "Security Lead"
    digest: "sha256:fc3052985c56744bdcfdad56775a9a2e3901f8487a9bbf14d8fd85a0380a0385"
```
'@ | Set-Content -LiteralPath $d -Encoding UTF8
python roe_check.py --doc $d --now 2026-06-01T00:00:00Z
Remove-Item -LiteralPath $d
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import sys

FIELD_DEFAULTS = {
    "authorizer": "authorizer",
    "authorization_basis": "authorization_basis",
    "objective": "objective",
    "in_scope": "in_scope",
    "out_of_scope": "out_of_scope",
    "valid_from": "valid_from",
    "valid_until": "valid_until",
    "allowed_actions": "allowed_actions",
    "prohibited_actions": "prohibited_actions",
    "emergency_stop": "emergency_stop",
    "reconfirmation": "reconfirmation",
    "version": "version",
}
SCALAR_FIELDS = ["authorizer", "authorization_basis", "objective", "emergency_stop", "reconfirmation", "version"]
LIST_FIELDS = ["in_scope", "out_of_scope", "allowed_actions", "prohibited_actions"]
ALLOWED_ALGORITHMS = ("sha256", "sha384", "sha512")
UNCERTAIN_TOKENS = ("latest", "tbd", "todo", "待定", "最新")
DIGEST_KEY = "digest"
CONFIRMATIONS_KEY = "confirmations"
ALGORITHM_KEY = "digest_algorithm"


def _reconfigure_stdout():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def normalize_value(value):
    if isinstance(value, datetime.datetime):
        return value.isoformat()
    if isinstance(value, datetime.date):
        return value.isoformat()
    if isinstance(value, dict):
        return {str(k): normalize_value(v) for k, v in value.items()}
    if isinstance(value, list):
        return [normalize_value(v) for v in value]
    return value


def parse_dt(value):
    if isinstance(value, datetime.datetime):
        dt = value
    elif isinstance(value, datetime.date):
        dt = datetime.datetime(value.year, value.month, value.day)
    elif isinstance(value, str):
        text = value.strip()
        if not text:
            return None
        if text.endswith("Z"):
            text = text[:-1] + "+00:00"
        try:
            dt = datetime.datetime.fromisoformat(text)
        except ValueError:
            return None
    else:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=datetime.timezone.utc)
    else:
        dt = dt.astimezone(datetime.timezone.utc)
    return dt


def _unquote(value):
    if len(value) >= 2 and value[0] in ("'", '"') and value[-1] == value[0]:
        return value[1:-1]
    return value


def _parse_scalar(raw):
    value = raw.strip()
    if not value:
        return ""
    if value.startswith("[") and value.endswith("]"):
        inner = value[1:-1].strip()
        if not inner:
            return []
        return [_unquote(part.strip()) for part in inner.split(",")]
    return _unquote(value)


def load_with_pyyaml(text):
    import yaml  # 可选依赖：缺库时由调用方回退按行解析
    data = yaml.safe_load(text)
    if not isinstance(data, dict):
        raise ValueError("机读块顶层必须是映射（key: value）")
    return data


def load_fallback(text):
    """缺 PyYAML 时的最小按行解析（取舍见模块 docstring）。"""
    data = {}
    current_list = None
    current_map = None
    current_map_indent = None
    for raw in text.splitlines():
        line = raw.rstrip()
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or stripped in ("---", "..."):
            continue
        indent = len(line) - len(line.lstrip(" "))
        m_top = re.match(r"^([A-Za-z0-9_.-]+)\s*:\s*(.*)$", line) if indent == 0 else None
        if m_top:
            key = m_top.group(1)
            value = m_top.group(2).strip()
            current_map = None
            current_map_indent = None
            if value:
                data[key] = _parse_scalar(value)
                current_list = None
            else:
                current_list = []
                data[key] = current_list
            continue
        if current_list is None:
            continue
        m_item = re.match(r"^\s*-\s*(.*)$", line)
        if m_item:
            rest = m_item.group(1).strip()
            km = re.match(r"^([A-Za-z0-9_.-]+)\s*:\s*(.*)$", rest)
            if km:
                current_map = {km.group(1): _parse_scalar(km.group(2))}
                current_map_indent = indent
                current_list.append(current_map)
            else:
                current_map = None
                current_map_indent = None
                current_list.append(_parse_scalar(rest))
            continue
        if current_map is not None and current_map_indent is not None and indent > current_map_indent:
            km = re.match(r"^([A-Za-z0-9_.-]+)\s*:\s*(.*)$", stripped)
            if km:
                current_map[km.group(1)] = _parse_scalar(km.group(2))
    return data


def extract_machine_text(text, path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".yaml", ".yml"):
        return text
    if ext in (".md", ".markdown"):
        match = re.search(r"```ya?ml[ \t]*\r?\n(.*?)```", text, re.S | re.I)
        if not match:
            raise ValueError("Markdown 授权文档缺少 yaml 机读围栏块")
        return match.group(1)
    match = re.search(r"```ya?ml[ \t]*\r?\n(.*?)```", text, re.S | re.I)
    return match.group(1) if match else text


def load_document(path):
    with open(path, "r", encoding="utf-8-sig") as handle:
        text = handle.read()
    machine_text = extract_machine_text(text, path)
    try:
        data = load_with_pyyaml(machine_text)
        parser_name = "pyyaml"
    except ImportError:
        data = load_fallback(machine_text)
        parser_name = "line-parser"
    except Exception as exc:
        raise ValueError("YAML 解析失败（PyYAML）：{0}".format(exc)) from exc
    if not isinstance(data, dict) or not data:
        raise ValueError("机读块顶层必须是非空映射（key: value）")
    return normalize_value(data), parser_name


def parse_fields(raw):
    mapping = dict(FIELD_DEFAULTS)
    if raw is None:
        return mapping
    for part in raw.split(","):
        part = part.strip()
        if not part:
            raise ValueError("--fields 含空条目")
        if "=" not in part:
            raise ValueError("--fields 条目需为 logical=actual：{0}".format(part))
        logical, actual = part.split("=", 1)
        logical = logical.strip()
        actual = actual.strip()
        if logical not in FIELD_DEFAULTS:
            raise ValueError("--fields 未知逻辑字段：{0}".format(logical))
        if not actual:
            raise ValueError("--fields 字段名不得为空：{0}".format(part))
        if actual in (DIGEST_KEY, CONFIRMATIONS_KEY, ALGORITHM_KEY):
            raise ValueError("--fields 不可覆盖保留字段：{0}".format(actual))
        mapping[logical] = actual
    values = list(mapping.values())
    if len(set(values)) != len(values):
        raise ValueError("--fields 映射后字段名重复")
    return mapping


def parse_declared_digest(value, algorithm):
    if not isinstance(value, str):
        return None, "digest 不是字符串"
    text = value.strip().lower()
    if not text:
        return None, "digest 为空"
    if ":" in text:
        prefix, hexval = text.split(":", 1)
        if prefix != algorithm:
            return None, "digest 算法前缀不匹配（期望 {0}，实际 {1}）".format(algorithm, prefix)
    else:
        hexval = text
    if not re.fullmatch(r"[0-9a-f]+", hexval or ""):
        return None, "digest 十六进制格式非法"
    return hexval, None


def scan_uncertain(value, path=""):
    hits = []
    if isinstance(value, dict):
        for key, item in value.items():
            child = "{0}.{1}".format(path, key) if path else str(key)
            hits.extend(scan_uncertain(item, child))
    elif isinstance(value, list):
        for idx, item in enumerate(value):
            hits.extend(scan_uncertain(item, "{0}[{1}]".format(path, idx)))
    elif isinstance(value, str):
        lower = value.lower()
        for token in UNCERTAIN_TOKENS:
            if token.lower() in lower:
                hits.append((path, token, value))
                break
    return hits


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="ROE / 授权文档机检：必填要素、不确定锚点、时间窗、digest 一致性与确认记录覆盖当前 digest。只读。",
    )
    parser.add_argument("--doc", required=True, help="授权文档路径（.md 内嵌 yaml 块，或 .yaml/.yml）")
    parser.add_argument("--fields", default=None, help='字段名覆盖，形如 "in_scope=scope_in,prohibited_actions=forbidden"')
    parser.add_argument("--digest-algorithm", default=None, choices=list(ALLOWED_ALGORITHMS), help="摘要算法（默认 sha256）")
    parser.add_argument("--now", default=None, help="当前时间 ISO8601（默认系统 UTC 时间，用于时间窗判定与自测）")
    args = parser.parse_args(argv)

    try:
        field_map = parse_fields(args.fields)
    except ValueError as exc:
        parser.error(str(exc))
    now = datetime.datetime.now(datetime.timezone.utc)
    if args.now is not None:
        now = parse_dt(args.now)
        if now is None:
            parser.error("--now 不是合法 ISO8601 时间：{0}".format(args.now))
    doc_path = os.path.abspath(args.doc)
    if not os.path.isfile(doc_path):
        parser.error("--doc 文件不存在：{0}".format(args.doc))

    try:
        doc, parser_name = load_document(doc_path)
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print("ERROR: 读取或解析授权文档失败：{0}".format(exc))
        return 2

    algorithm_error = None
    raw_algo = args.digest_algorithm if args.digest_algorithm else doc.get(ALGORITHM_KEY, "sha256")
    if not isinstance(raw_algo, str) or raw_algo.strip().lower() not in ALLOWED_ALGORITHMS:
        algorithm = args.digest_algorithm or "sha256"
        algorithm_error = "digest_algorithm 非法：{0}（仅允许 {1}）".format(raw_algo, "/".join(ALLOWED_ALGORITHMS))
    else:
        algorithm = raw_algo.strip().lower()

    checks = []

    def add(name, ok, detail, hints=None):
        checks.append((name, ok, detail, hints or []))

    # 1. 必填字段与授权缺口。
    problems = []
    hints = []
    for logical in SCALAR_FIELDS:
        actual = field_map[logical]
        value = doc.get(actual)
        if actual not in doc or value is None or (isinstance(value, str) and not value.strip()):
            problems.append("缺字段/为空：{0}（{1}）".format(actual, logical))
            hints.append("修复：补全非空字符串字段 {0}".format(actual))
        elif not isinstance(value, str):
            problems.append("{0} 类型应为字符串".format(actual))
            hints.append("修复：把 {0} 改为非空字符串".format(actual))
    for logical in LIST_FIELDS:
        actual = field_map[logical]
        value = doc.get(actual)
        if actual not in doc or value is None:
            problems.append("缺字段：{0}（{1}）".format(actual, logical))
            hints.append("修复：补全非空字符串列表 {0}".format(actual))
        elif not isinstance(value, list):
            problems.append("{0} 类型应为列表".format(actual))
            hints.append("修复：把 {0} 改为非空字符串列表".format(actual))
        elif not value:
            problems.append("授权缺口：{0} 为空列表".format(actual))
            hints.append("修复：在 {0} 明确列出范围边界，缺口闭合前保持 blocked".format(actual))
        else:
            for idx, item in enumerate(value):
                if not isinstance(item, str) or not item.strip():
                    problems.append("{0}[{1}] 为空或非字符串".format(actual, idx))
                    hints.append("修复：{0} 每项改为非空字符串".format(actual))
    if DIGEST_KEY not in doc or not isinstance(doc.get(DIGEST_KEY), str) or not doc.get(DIGEST_KEY).strip():
        problems.append("缺字段/为空：{0}".format(DIGEST_KEY))
        hints.append("修复：填写 {0} 与内容摘要一致".format(DIGEST_KEY))
    if CONFIRMATIONS_KEY not in doc or not isinstance(doc.get(CONFIRMATIONS_KEY), list) or not doc.get(CONFIRMATIONS_KEY):
        problems.append("缺字段/为空：{0}".format(CONFIRMATIONS_KEY))
        hints.append("修复：追加覆盖当前 digest 的确认记录")
    add("必填字段与授权缺口", not problems,
        "必填要素齐全且非空" if not problems else "发现 {0} 个缺口/缺失项".format(len(problems)), problems + hints)

    # 2. 不确定锚点。
    uncertain = scan_uncertain(doc)
    if uncertain:
        uhints = ["修复：{0} 出现不确定词 '{1}'（值：{2}），改为确定值".format(p, t, v) for p, t, v in uncertain]
        add("不确定锚点", False, "发现 {0} 处不确定锚点（latest/tbd/todo/待定/最新）".format(len(uncertain)), uhints)
    else:
        add("不确定锚点", True, "未出现 latest/tbd/todo/待定/最新")

    # 3. 时间窗。
    from_raw = doc.get(field_map["valid_from"])
    until_raw = doc.get(field_map["valid_until"])
    from_dt = parse_dt(from_raw)
    until_dt = parse_dt(until_raw)
    if from_dt is None or until_dt is None:
        add("时间窗", False, "valid_from/valid_until 缺失或无法解析为 ISO8601",
            ["修复：用 ISO8601 填写 {0} 与 {1}".format(field_map["valid_from"], field_map["valid_until"])])
    elif until_dt <= from_dt:
        add("时间窗", False, "时间窗无效：valid_until 不晚于 valid_from",
            ["修复：调整时间窗使 valid_until 晚于 valid_from"])
    elif now < from_dt:
        add("时间窗", False, "授权尚未生效：now={0} 早于 valid_from={1}".format(now.isoformat(), from_raw),
            ["修复：在 valid_from 之后执行，或重新签发覆盖当前时间的授权"])
    elif now > until_dt:
        add("时间窗", False, "授权已过期：now={0} 晚于 valid_until={1}".format(now.isoformat(), until_raw),
            ["修复：重新确认并签发覆盖当前时间的授权（新版本与新 digest）"])
    else:
        add("时间窗", True, "时间窗有效：{0} ~ {1}（now={2}）".format(from_raw, until_raw, now.isoformat()))

    # 4. digest 一致性。
    computed_hex = None
    computed_digest = None
    if algorithm_error:
        add("digest 一致性", False, algorithm_error,
            ["修复：digest_algorithm 或 --digest-algorithm 使用 " + "/".join(ALLOWED_ALGORITHMS)])
    else:
        payload = {k: v for k, v in doc.items() if k not in (DIGEST_KEY, CONFIRMATIONS_KEY, ALGORITHM_KEY)}
        canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"), default=str)
        computed_hex = hashlib.new(algorithm, canonical.encode("utf-8")).hexdigest()
        computed_digest = "{0}:{1}".format(algorithm, computed_hex)
        declared_hex, digest_err = parse_declared_digest(doc.get(DIGEST_KEY), algorithm)
        if digest_err:
            add("digest 一致性", False, "{0}；当前计算值={1}".format(digest_err, computed_digest),
                ["修复：把 {0} 更新为当前计算值 {1}".format(DIGEST_KEY, computed_digest)])
        elif declared_hex != computed_hex:
            add("digest 一致性", False,
                "digest 与内容不匹配：declared={0} computed={1}（视为内容变更后的新授权，需重新确认）".format(
                    doc.get(DIGEST_KEY), computed_digest),
                ["修复：核对内容变更后，把 {0} 更新为 {1} 并在 confirmations 追加新确认".format(
                    DIGEST_KEY, computed_digest)])
        else:
            add("digest 一致性", True, "digest 匹配内容：{0}".format(computed_digest))

    # 5. confirmations 结构与覆盖。
    conf_raw = doc.get(CONFIRMATIONS_KEY)
    if not isinstance(conf_raw, list) or not conf_raw:
        add("确认记录", False, "confirmations 缺失或为空列表",
            ["修复：追加确认记录（confirmed_at/confirmed_by/digest），覆盖当前 digest"])
    else:
        cproblems = []
        chints = []
        prev_dt = None
        last_record = None
        for idx, rec in enumerate(conf_raw, start=1):
            if not isinstance(rec, dict):
                cproblems.append("confirmations 第 {0} 条不是对象".format(idx))
                chints.append("修复：第 {0} 条改为 {{confirmed_at, confirmed_by, digest}}".format(idx))
                continue
            last_record = rec
            c_at = parse_dt(rec.get("confirmed_at"))
            c_by = rec.get("confirmed_by")
            c_dig = rec.get("digest")
            if c_at is None:
                cproblems.append("confirmations 第 {0} 条 confirmed_at 缺失或非法".format(idx))
                chints.append("修复：第 {0} 条填写 ISO8601 confirmed_at".format(idx))
            else:
                if prev_dt is not None and c_at < prev_dt:
                    cproblems.append("confirmations 第 {0} 条 confirmed_at 早于上一条（确认记录须 append-only，禁止回写/重排）".format(idx))
                    chints.append("修复：恢复历史记录原顺序，只追加新确认")
                prev_dt = c_at
            if not isinstance(c_by, str) or not c_by.strip():
                cproblems.append("confirmations 第 {0} 条 confirmed_by 为空".format(idx))
                chints.append("修复：第 {0} 条填写确认人 confirmed_by".format(idx))
            if not isinstance(c_dig, str) or not c_dig.strip():
                cproblems.append("confirmations 第 {0} 条 digest 为空".format(idx))
                chints.append("修复：第 {0} 条填写确认时的 digest".format(idx))
            elif not algorithm_error and computed_hex is not None:
                rec_hex, rec_err = parse_declared_digest(c_dig, algorithm)
                if rec_err:
                    cproblems.append("confirmations 第 {0} 条 digest 非法：{1}".format(idx, rec_err))
                    chints.append("修复：第 {0} 条 digest 使用 {1}:<hex>".format(idx, algorithm))
        if not algorithm_error and computed_hex is not None:
            latest_ok = False
            if isinstance(last_record, dict):
                rec_hex, rec_err = parse_declared_digest(last_record.get("digest"), algorithm)
                latest_ok = rec_err is None and rec_hex == computed_hex
            if not latest_ok:
                cproblems.append("最新确认记录未覆盖当前 digest（computed={0}）".format(computed_digest))
                chints.append("修复：回读确认后追加 digest={0} 的确认记录".format(computed_digest))
        else:
            pass
        if cproblems:
            add("确认记录", False, "发现 {0} 个问题".format(len(cproblems)), cproblems + chints)
        else:
            add("确认记录", True, "确认记录 {0} 条，按时间追加且最新记录覆盖当前 digest".format(len(conf_raw)))

    failed = sum(1 for _, ok, _, _ in checks if not ok)
    print("roe_check: doc={0} parser={1} algorithm={2} now={3} (read-only, no files written)".format(
        doc_path, parser_name, algorithm, now.isoformat()))
    for name, ok, detail, hints in checks:
        print("[{0}] {1} — {2}".format("PASS" if ok else "FAIL", name, detail))
        for hint in hints:
            print("  " + hint)
    if failed:
        print("RESULT: FAIL (failed={0}/{1})".format(failed, len(checks)))
        return 1
    print("RESULT: PASS ({0}/{0})".format(len(checks)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
