#!/usr/bin/env python3
"""自主派发的文档联动（linkage-map）与决策日志校验（仅用 Python3 标准库，只读）。

用法：
    python linkage_check.py --repo <根目录> --linkage-map <linkage JSON>
        [--changed "相对路径1,相对路径2"]
        [--decision-log <事件 JSONL>]
        [--previous-decision-log <旧事件 JSONL>]

判据（任一 FAIL exit 1；全部 PASS/SKIP exit 0；参数/用法错误非零退出）：
    1. linkage-map 结构：JSON 列表或 {"entries": [...]}；每项含非空 changes 列表
       （或 change 字符串）与非空 docs 列表；changes/docs 均为仓库内相对路径。
    2. 映射文档存在：每个 docs 路径在 --repo 下必须存在且为文件（非空路径）。
    3. 改动联动（--changed 提供时）：每个改动文件至少命中一条 changes 映射
       （精确匹配、目录前缀或通配符 fnmatch）；漏登记即 FAIL。
    4. 决策事件日志（--decision-log 提供时）：JSONL 逐行对象，必填非空字段
       event_id / timestamp / type / actor / decision / basis / fallback_path
       （order_id 可选）；type 仅允许 decision 或 concurrency_change；timestamp 为 ISO8601；
       event_id 唯一；不得有坏行。
    5. append-only（--previous-decision-log 提供时）：旧日志的每个非空行必须原样
       出现在新日志开头（前缀匹配）；历史行被改写、删除或重排即 FAIL。
       该参数必须与 --decision-log 同时提供。

自测命令（PowerShell，临时目录用完即删）：
    $d = Join-Path $env:TEMP 'linkage-selftest'; New-Item -ItemType Directory -Force $d | Out-Null; Set-Content -LiteralPath (Join-Path $d 'doc.md') -Value 'x'; Set-Content -LiteralPath (Join-Path $d 'map.json') -Encoding UTF8 -Value '[{"changes":["src/"],"docs":["doc.md"]}]'; python linkage_check.py --repo $d --linkage-map map.json --changed "src/a.py"; Remove-Item -Recurse -Force $d
"""

import argparse
import datetime
import fnmatch
import json
import os
import sys


def _reconfigure_stdout():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def resolve(base, raw):
    if os.path.isabs(raw):
        return raw
    return os.path.join(base, raw)


def normalize_rel(raw):
    text = raw.replace("\\", "/").strip()
    while text.startswith("./"):
        text = text[2:]
    return text.rstrip("/")


def is_safe_rel(text):
    if not text or text.startswith("/") or ":" in text:
        return False
    parts = text.split("/")
    return ".." not in parts


def parse_dt(value):
    if not isinstance(value, str):
        return None
    text = value.strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        datetime.datetime.fromisoformat(text)
    except ValueError:
        return None
    return True


def change_matches(change, path):
    change = normalize_rel(change)
    path = normalize_rel(path)
    if not change or not path:
        return False
    if any(ch in change for ch in "*?["):
        return fnmatch.fnmatchcase(path, change)
    if path == change:
        return True
    if path.startswith(change + "/"):
        return True
    return False


def read_jsonl_lines(path):
    # 保留非空行原文（仅去换行），用于 append-only 前缀逐行原样比对。
    with open(path, "r", encoding="utf-8-sig") as handle:
        return [raw.rstrip("\r\n") for raw in handle.readlines() if raw.strip()]


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="文档联动 linkage-map 与决策/并发事件日志校验：结构、文档存在、改动命中、事件字段与 append-only。",
    )
    parser.add_argument("--repo", required=True, help="仓库根目录（必填）")
    parser.add_argument("--linkage-map", required=True, help="linkage-map JSON 路径（必填）")
    parser.add_argument("--changed", default=None, help="改动文件相对路径列表，逗号分隔（可选）")
    parser.add_argument("--decision-log", default=None, help="决策/并发事件 JSONL 路径（可选）")
    parser.add_argument("--previous-decision-log", default=None, help="旧事件 JSONL 路径（可选，校验 append-only 前缀）")
    args = parser.parse_args(argv)

    repo = os.path.abspath(args.repo)
    if not os.path.isdir(repo):
        parser.error("--repo 目录不存在：{0}".format(args.repo))
    if args.previous_decision_log and not args.decision_log:
        parser.error("--previous-decision-log 必须与 --decision-log 同时提供")
    changed = []
    if args.changed is not None:
        changed = [normalize_rel(p) for p in args.changed.split(",")]
        if not changed or any(not p for p in changed):
            parser.error("--changed 需要逗号分隔的非空相对路径列表")
        if any(not is_safe_rel(p) for p in changed):
            parser.error("--changed 路径必须是仓库内相对路径")

    results = []

    def add(name, status, detail, hints=None):
        results.append((name, status, detail, hints or []))

    # 读取 linkage-map。
    map_path = resolve(repo, args.linkage_map)
    entries = None
    map_problems = []
    if not os.path.isfile(map_path):
        add("linkage-map 结构", "FAIL", "linkage-map 文件不存在：{0}".format(args.linkage_map),
            ["修复：提供 linkage-map JSON 或核对 --linkage-map 路径"])
    else:
        try:
            with open(map_path, "r", encoding="utf-8-sig") as handle:
                data = json.load(handle)
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            add("linkage-map 结构", "FAIL", "linkage-map 无法解析：{0}".format(exc),
                ["修复：提供合法 JSON 列表 [{changes:[...], docs:[...]}]"])
        else:
            if isinstance(data, dict):
                data = data.get("entries")
            if not isinstance(data, list) or not data:
                add("linkage-map 结构", "FAIL", "linkage-map 必须是非空 JSON 列表（或 {entries:[...]}）",
                    ["格式：[{changes: [相对路径/前缀], docs: [相对路径]}]"])
            else:
                entries = []
                for idx, item in enumerate(data, start=1):
                    if not isinstance(item, dict):
                        map_problems.append("第 {0} 项不是对象".format(idx))
                        continue
                    raw_changes = item.get("changes")
                    if isinstance(raw_changes, str):
                        raw_changes = [raw_changes]
                    if raw_changes is None and isinstance(item.get("change"), str):
                        raw_changes = [item.get("change")]
                    raw_docs = item.get("docs")
                    if isinstance(raw_docs, str):
                        raw_docs = [raw_docs]
                    if not isinstance(raw_changes, list) or not raw_changes:
                        map_problems.append("第 {0} 项缺非空 changes 列表".format(idx))
                        continue
                    if not isinstance(raw_docs, list) or not raw_docs:
                        map_problems.append("第 {0} 项缺非空 docs 列表".format(idx))
                        continue
                    changes = [normalize_rel(str(c)) for c in raw_changes]
                    docs = [normalize_rel(str(d)) for d in raw_docs]
                    if any(not is_safe_rel(c) for c in changes):
                        map_problems.append("第 {0} 项 changes 含非相对路径".format(idx))
                        continue
                    if any(not is_safe_rel(d) for d in docs):
                        map_problems.append("第 {0} 项 docs 含非相对路径".format(idx))
                        continue
                    entries.append({"changes": changes, "docs": docs})
                if map_problems:
                    add("linkage-map 结构", "FAIL",
                        "发现 {0} 个结构问题".format(len(map_problems)), map_problems)
                    entries = None
                else:
                    add("linkage-map 结构", "PASS", "映射条目 {0} 条，字段齐全".format(len(entries)))

    # 映射文档存在。
    if entries is not None:
        missing_docs = []
        for entry in entries:
            for doc in entry["docs"]:
                doc_path = resolve(repo, doc)
                if not os.path.isfile(doc_path):
                    missing_docs.append("映射文档不存在：{0}".format(doc))
        if missing_docs:
            add("映射文档存在", "FAIL", "缺失 {0} 个映射文档".format(len(missing_docs)), missing_docs)
        else:
            add("映射文档存在", "PASS", "全部映射文档存在")
    else:
        add("映射文档存在", "SKIP", "linkage-map 结构无效，跳过")

    # 改动联动。
    if not changed:
        add("改动联动", "SKIP", "--changed 未提供")
    elif entries is None:
        add("改动联动", "FAIL", "linkage-map 不可用，无法核对改动联动",
            ["先修复 linkage-map 结构问题"])
    else:
        uncovered = []
        for path in changed:
            hit = False
            for entry in entries:
                if any(change_matches(c, path) for c in entry["changes"]):
                    hit = True
                    break
            if not hit:
                uncovered.append("改动未登记联动：{0}".format(path))
        if uncovered:
            add("改动联动", "FAIL", "发现 {0} 个未登记改动".format(len(uncovered)), uncovered)
        else:
            add("改动联动", "PASS", "全部 {0} 个改动文件均命中 linkage-map".format(len(changed)))

    # 决策日志。
    if not args.decision_log:
        add("决策日志", "SKIP", "--decision-log 未提供")
        add("append-only 历史", "SKIP", "--previous-decision-log 未提供")
    else:
        log_path = resolve(repo, args.decision_log)
        if not os.path.isfile(log_path):
            add("决策日志", "FAIL", "决策日志不存在：{0}".format(args.decision_log),
                ["修复：核对 --decision-log 路径或初始化事件日志"])
            add("append-only 历史", "FAIL" if args.previous_decision_log else "SKIP",
                "决策日志缺失，无法校验前缀" if args.previous_decision_log else "--previous-decision-log 未提供")
        else:
            required = ["event_id", "timestamp", "type", "actor", "decision", "basis", "fallback_path"]
            problems = []
            seen = {}
            try:
                lines = read_jsonl_lines(log_path)
            except (OSError, UnicodeDecodeError) as exc:
                lines = []
                problems.append("决策日志读取失败：{0}".format(exc))
            for line_no, line in enumerate(lines, start=1):
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError as exc:
                    problems.append("决策日志第 {0} 行 JSON 非法：{1}".format(line_no, exc.msg))
                    continue
                if not isinstance(obj, dict):
                    problems.append("决策日志第 {0} 行不是 JSON 对象".format(line_no))
                    continue
                missing = [f for f in required if not str(obj.get(f, "")).strip()]
                if missing:
                    problems.append("决策日志第 {0} 行缺字段或为空：{1}".format(line_no, ",".join(missing)))
                    continue
                if obj.get("type") not in ("decision", "concurrency_change"):
                    problems.append("决策日志第 {0} 行 type 非法：{1}（仅 decision/concurrency_change）".format(
                        line_no, obj.get("type")))
                if parse_dt(obj.get("timestamp")) is None:
                    problems.append("决策日志第 {0} 行 timestamp 不是合法 ISO8601".format(line_no))
                event_id = str(obj.get("event_id")).strip()
                if event_id in seen:
                    problems.append("决策日志第 {0} 行 event_id 重复：{1}（首见第 {2} 行）".format(
                        line_no, event_id, seen[event_id]))
                else:
                    seen[event_id] = line_no
            if problems:
                add("决策日志", "FAIL", "发现 {0} 个问题".format(len(problems)), problems)
            else:
                add("决策日志", "PASS", "事件 {0} 条，字段齐全且 event_id 唯一".format(len(lines)))

            if args.previous_decision_log:
                prev_path = resolve(repo, args.previous_decision_log)
                if not os.path.isfile(prev_path):
                    add("append-only 历史", "FAIL", "旧事件日志不存在：{0}".format(args.previous_decision_log),
                        ["修复：核对 --previous-decision-log 路径"])
                else:
                    try:
                        prev_lines = read_jsonl_lines(prev_path)
                    except (OSError, UnicodeDecodeError) as exc:
                        add("append-only 历史", "FAIL", "旧事件日志读取失败：{0}".format(exc))
                    else:
                        if len(lines) < len(prev_lines) or lines[:len(prev_lines)] != prev_lines:
                            add("append-only 历史", "FAIL",
                                "历史行被改写/删除/重排：旧日志 {0} 行不是新日志逐行前缀".format(len(prev_lines)),
                                ["修复：恢复旧事件行原样，只追加新事件"])
                        else:
                            add("append-only 历史", "PASS",
                                "旧日志 {0} 行为新日志逐行前缀（仅追加）".format(len(prev_lines)))
            else:
                add("append-only 历史", "SKIP", "--previous-decision-log 未提供")

    failed = sum(1 for _, status, _, _ in results if status == "FAIL")
    passed = sum(1 for _, status, _, _ in results if status == "PASS")
    skipped = sum(1 for _, status, _, _ in results if status == "SKIP")
    print("linkage_check: repo={0} (read-only)".format(repo))
    for name, status, detail, hints in results:
        print("[{0}] {1} — {2}".format(status, name, detail))
        for hint in hints:
            print("  " + hint)
    if failed:
        print("RESULT: FAIL (passed={0} failed={1} skipped={2})".format(passed, failed, skipped))
        return 1
    print("RESULT: PASS (passed={0} failed=0 skipped={1})".format(passed, skipped))
    return 0


if __name__ == "__main__":
    sys.exit(main())
