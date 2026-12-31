#!/usr/bin/env python3
"""异步 campaign 开工前预检（仅用 Python3 标准库，只读，零写面）。

用法：
    python preflight_check.py --repo <根目录>
        [--lock-file <锁 JSON 路径>]
        [--idempotency-file <幂等标记 JSONL 路径>]
        [--paths "相对路径1,相对路径2"]
        [--queue-file <队列 JSONL 路径>]
        [--anchors <调度锚点 JSON 路径>]
        [--now <ISO8601 时间>] [--dry-run]

检查项（任一 FAIL exit 1；全部通过/跳过 exit 0；参数/用法错误非零退出）：
    1. 锁状态：--lock-file 不存在 → PASS（无锁）；存在则必须为 JSON 对象，含非空 holder
       与可解析的 lease_until（ISO8601）；lease_until > now → FAIL（锁被持有）；
       lease_until <= now → PASS（已过期，接管前须完成现势核查）。
    2. 幂等标记：--idempotency-file 为 JSONL，每行对象含非空 key 或 task_id，不得重复，
       不得有坏行。
    3. 关键路径：--paths 逗号分隔的每个相对/绝对路径必须存在。
    4. 队列完整性与格式：--queue-file 为 JSONL，每行对象含非空 task_id 与 status，
       task_id 不得重复，不得有坏行。
    5. 调度锚点有效期：--anchors 为 JSON 列表（或 {"anchors": [...]}），每项含非空 id、
       validFrom、validUntil（ISO8601）；now < validFrom（未生效）或 now > validUntil
       （已过期）即 FAIL，不执行过期计划。
    可选参数缺省时对应检查输出 SKIP；--dry-run 显式声明零写面（脚本本身始终只读：
    不创建锁、不写标记、不修改队列/账本，只打印结论）。

自测命令（PowerShell，临时目录用完即删）：
    $d = Join-Path $env:TEMP 'preflight-selftest'; New-Item -ItemType Directory -Force $d | Out-Null; python preflight_check.py --repo $d --dry-run; Remove-Item -Recurse -Force $d
"""

import argparse
import datetime
import json
import os
import sys


def _reconfigure_stdout():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def parse_dt(value):
    if not isinstance(value, str):
        return None
    text = value.strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        dt = datetime.datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=datetime.timezone.utc)
    else:
        dt = dt.astimezone(datetime.timezone.utc)
    return dt


def resolve(base, raw):
    if os.path.isabs(raw):
        return raw
    return os.path.join(base, raw)


def read_json(path):
    with open(path, "r", encoding="utf-8-sig") as handle:
        return json.load(handle)


def parse_jsonl(path, required_fields, label):
    """解析 JSONL；返回 (entries, problems)。空行忽略。"""
    entries = []
    problems = []
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            lines = handle.readlines()
    except (OSError, UnicodeDecodeError) as exc:
        return None, ["{0} 读取失败：{1}".format(label, exc)]
    for line_no, raw in enumerate(lines, start=1):
        line = raw.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError as exc:
            problems.append("{0} 第 {1} 行 JSON 非法：{2}".format(label, line_no, exc.msg))
            continue
        if not isinstance(obj, dict):
            problems.append("{0} 第 {1} 行不是 JSON 对象".format(label, line_no))
            continue
        missing = [f for f in required_fields if not str(obj.get(f, "")).strip()]
        if missing:
            problems.append("{0} 第 {1} 行缺字段或为空：{2}".format(label, line_no, ",".join(missing)))
            continue
        entries.append((line_no, obj))
    return entries, problems


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="异步 campaign 开工前预检：锁状态、幂等标记、关键路径、队列完整性、调度锚点有效期。只读零写面。",
    )
    parser.add_argument("--repo", required=True, help="campaign 根目录（必填）")
    parser.add_argument("--lock-file", default=None, help="锁 JSON 路径（相对 --repo 或绝对路径）")
    parser.add_argument("--idempotency-file", default=None, help="幂等标记 JSONL 路径")
    parser.add_argument("--paths", default=None, help="必须存在的关键路径，逗号分隔")
    parser.add_argument("--queue-file", default=None, help="队列 JSONL 路径")
    parser.add_argument("--anchors", default=None, help="调度锚点 JSON 路径（列表或 {anchors:[...]}）")
    parser.add_argument("--now", default=None, help="当前时间 ISO8601（默认系统 UTC 时间）")
    parser.add_argument("--dry-run", action="store_true", help="显式零写面演练（脚本始终只读）")
    args = parser.parse_args(argv)

    repo = os.path.abspath(args.repo)
    if not os.path.isdir(repo):
        parser.error("--repo 目录不存在：{0}".format(args.repo))
    now = datetime.datetime.now(datetime.timezone.utc)
    if args.now is not None:
        now = parse_dt(args.now)
        if now is None:
            parser.error("--now 不是合法 ISO8601 时间：{0}".format(args.now))

    results = []

    def add(name, status, detail, hints=None):
        results.append((name, status, detail, hints or []))

    # 1. 锁状态。
    if not args.lock_file:
        add("锁状态", "SKIP", "--lock-file 未提供")
    else:
        lock_path = resolve(repo, args.lock_file)
        if not os.path.exists(lock_path):
            add("锁状态", "PASS", "锁文件不存在（无持有者）：{0}".format(args.lock_file))
        else:
            try:
                data = read_json(lock_path)
            except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
                add("锁状态", "FAIL", "锁文件无法解析：{0}".format(exc),
                    ["修复：确认锁文件为合法 JSON，含 holder/lease_until 字段"])
            else:
                if not isinstance(data, dict):
                    add("锁状态", "FAIL", "锁文件不是 JSON 对象",
                        ["修复：锁格式应为 {holder, acquired_at, lease_until}"])
                else:
                    holder = str(data.get("holder", "")).strip()
                    lease_until = parse_dt(data.get("lease_until"))
                    if not holder or lease_until is None:
                        add("锁状态", "FAIL", "锁文件缺 holder 或 lease_until 非法",
                            ["修复：补齐 holder 与 ISO8601 lease_until"])
                    elif lease_until > now:
                        add("锁状态", "FAIL",
                            "锁被持有中：holder={0} lease_until={1}".format(holder, data.get("lease_until")),
                            ["修复：等待租约到期或由持有者正常释放，禁止覆盖有效锁"])
                    else:
                        add("锁状态", "PASS",
                            "锁租约已过期：holder={0} lease_until={1}（接管前须完成现势核查）".format(
                                holder, data.get("lease_until")))

    # 2. 幂等标记。
    if not args.idempotency_file:
        add("幂等标记", "SKIP", "--idempotency-file 未提供")
    else:
        marker_path = resolve(repo, args.idempotency_file)
        if not os.path.isfile(marker_path):
            add("幂等标记", "FAIL", "幂等标记文件不存在：{0}".format(args.idempotency_file),
                ["修复：创建标记文件或核对路径参数"])
        else:
            entries, problems = parse_jsonl(marker_path, [], "幂等标记")
            if entries is not None:
                seen = {}
                for line_no, obj in entries:
                    key = str(obj.get("key") or obj.get("task_id") or "").strip()
                    if not key:
                        problems.append("幂等标记 第 {0} 行缺非空 key/task_id".format(line_no))
                        continue
                    if key in seen:
                        problems.append("幂等标记 第 {0} 行 key 重复：{1}（首见第 {2} 行）".format(
                            line_no, key, seen[key]))
                    else:
                        seen[key] = line_no
            if problems:
                add("幂等标记", "FAIL", "发现 {0} 个问题".format(len(problems)), problems)
            else:
                add("幂等标记", "PASS", "格式完整且无重复（条目数={0}）".format(len(entries)))

    # 3. 关键路径。
    if args.paths is None:
        add("关键路径", "SKIP", "--paths 未提供")
    else:
        raw_items = [p.strip() for p in args.paths.split(",")]
        if not raw_items or any(not p for p in raw_items):
            parser.error("--paths 需要逗号分隔的非空路径列表")
        missing = [p for p in raw_items if not os.path.exists(resolve(repo, p))]
        if missing:
            add("关键路径", "FAIL", "缺失 {0} 个路径".format(len(missing)),
                ["  缺失：" + p for p in missing])
        else:
            add("关键路径", "PASS", "全部 {0} 个路径存在".format(len(raw_items)))

    # 4. 队列完整性与格式。
    if not args.queue_file:
        add("队列完整性", "SKIP", "--queue-file 未提供")
    else:
        queue_path = resolve(repo, args.queue_file)
        if not os.path.isfile(queue_path):
            add("队列完整性", "FAIL", "队列文件不存在：{0}".format(args.queue_file),
                ["修复：核对 --queue-file 路径或先初始化队列"])
        else:
            entries, problems = parse_jsonl(queue_path, ["task_id", "status"], "队列")
            if entries is not None:
                seen = {}
                for line_no, obj in entries:
                    task_id = str(obj.get("task_id", "")).strip()
                    if task_id in seen:
                        problems.append("队列 第 {0} 行 task_id 重复：{1}（首见第 {2} 行）".format(
                            line_no, task_id, seen[task_id]))
                    else:
                        seen[task_id] = line_no
            if problems:
                add("队列完整性", "FAIL", "发现 {0} 个问题".format(len(problems)), problems)
            else:
                add("队列完整性", "PASS", "队列格式完整且 task_id 无重复（条目数={0}）".format(len(entries)))

    # 5. 调度锚点有效期。
    if not args.anchors:
        add("调度锚点", "SKIP", "--anchors 未提供")
    else:
        anchors_path = resolve(repo, args.anchors)
        if not os.path.isfile(anchors_path):
            add("调度锚点", "FAIL", "锚点文件不存在：{0}".format(args.anchors),
                ["修复：提供调度锚点 JSON 或核对路径参数"])
        else:
            try:
                data = read_json(anchors_path)
            except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
                add("调度锚点", "FAIL", "锚点文件无法解析：{0}".format(exc),
                    ["修复：锚点文件应为 JSON 列表或 {anchors:[...]}"])
            else:
                if isinstance(data, dict):
                    data = data.get("anchors")
                if not isinstance(data, list):
                    add("调度锚点", "FAIL", "锚点文件不是 JSON 列表（或 {anchors:[...]}）",
                        ["修复：改为 [{id, validFrom, validUntil}, ...]"])
                elif not data:
                    add("调度锚点", "FAIL", "锚点列表为空，无法证明计划有效期",
                        ["修复：补充每条计划的 validFrom/validUntil 锚点"])
                else:
                    problems = []
                    for idx, item in enumerate(data, start=1):
                        if not isinstance(item, dict):
                            problems.append("锚点第 {0} 项不是对象".format(idx))
                            continue
                        anchor_id = str(item.get("id", "")).strip()
                        start = parse_dt(item.get("validFrom"))
                        end = parse_dt(item.get("validUntil"))
                        if not anchor_id or start is None or end is None:
                            problems.append("锚点第 {0} 项缺 id/validFrom/validUntil 或时间非法".format(idx))
                            continue
                        if end < start:
                            problems.append("锚点 {0} validUntil 早于 validFrom".format(anchor_id))
                        elif now < start:
                            problems.append("锚点 {0} 未生效（validFrom={1}）".format(
                                anchor_id, item.get("validFrom")))
                        elif now > end:
                            problems.append("锚点 {0} 已过期（validUntil={1}），不执行并报告".format(
                                anchor_id, item.get("validUntil")))
                    if problems:
                        add("调度锚点", "FAIL", "发现 {0} 个问题".format(len(problems)), problems)
                    else:
                        add("调度锚点", "PASS", "全部 {0} 条锚点均在有效期内".format(len(data)))

    failed = sum(1 for _, status, _, _ in results if status == "FAIL")
    passed = sum(1 for _, status, _, _ in results if status == "PASS")
    skipped = sum(1 for _, status, _, _ in results if status == "SKIP")
    print("preflight_check: repo={0} now={1} dry_run={2} (read-only, no files written)".format(
        repo, now.isoformat(), args.dry_run))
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
