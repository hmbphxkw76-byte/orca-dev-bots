#!/usr/bin/env python3
"""异步 campaign 运行中巡检（仅用 Python3 标准库，只读，异常输出修复建议）。

用法：
    python doctor_check.py --repo <根目录> --ledger-file <账本 JSONL 路径>
        [--lock-file <锁 JSON 路径>] [--queue-file <队列 JSONL 路径>]
        [--now <ISO8601 时间>]

检查项：
    1. 锁/租约：--lock-file 存在时必须为合法 JSON，含非空 holder 与可解析 lease_until；
       lease_until <= now 判定租约过期（FAIL，提示按接管阈值做现势核查后接管）；
       锁文件不存在视为无锁（INFO，不失败）。
    2. 账本 JSONL 逐行完整性：每行（忽略空行）必须是 JSON 对象，含非空 task_id 与
       status；坏行、非对象、缺字段、重复 task_id 均 FAIL，并给出修复建议。
    3. 队列巡检（可选）：--queue-file 同账本格式校验；队列中 task_id 未出现在账本时
       输出 WARN 与修复建议。
    4. 残留任务分类：账本/队列中非终态任务逐项归类并给修复建议：
       - 可续（pending/queued/paused/retry/resumable）→ 建议恢复执行或重新入队；
       - 需人工（blocked/waiting/needs_human/failed/running 或未知状态）→ 建议人工核对；
       - 作废（void/obsolete/expired）→ 建议标记归档、不再执行；
       - 终态（done/completed/succeeded/cancelled/archived）不计残留。
    退出码：存在 FAIL 时 exit 1；仅 PASS/WARN/INFO 时 exit 0；参数/用法错误非零退出。

自测命令（PowerShell，临时目录用完即删）：
    $d = Join-Path $env:TEMP 'doctor-selftest'; New-Item -ItemType Directory -Force $d | Out-Null; Set-Content -LiteralPath (Join-Path $d 'ledger.jsonl') -Encoding UTF8 -Value '{"task_id":"t1","status":"done"}'; python doctor_check.py --repo $d --ledger-file ledger.jsonl; Remove-Item -Recurse -Force $d
"""

import argparse
import datetime
import json
import os
import sys

TERMINAL = {"done", "completed", "succeeded", "cancelled", "archived"}
RESUMABLE = {"pending", "queued", "paused", "retry", "resumable"}
VOID = {"void", "obsolete", "expired"}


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


def parse_jsonl(path, label):
    """返回 (entries, problems)；entries 为 [(line_no, obj)]。"""
    entries = []
    problems = []
    try:
        with open(path, "r", encoding="utf-8-sig") as handle:
            lines = handle.readlines()
    except (OSError, UnicodeDecodeError) as exc:
        return None, ["{0} 读取失败：{1}".format(label, exc)]
    seen = {}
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
        task_id = str(obj.get("task_id", "")).strip()
        status = str(obj.get("status", "")).strip()
        if not task_id or not status:
            problems.append("{0} 第 {1} 行缺非空 task_id/status".format(label, line_no))
            continue
        if task_id in seen:
            problems.append("{0} 第 {1} 行 task_id 重复：{2}（首见第 {3} 行）".format(
                label, line_no, task_id, seen[task_id]))
            continue
        seen[task_id] = line_no
        entries.append((line_no, obj))
    return entries, problems


def classify(status):
    key = status.strip().lower()
    if key in TERMINAL:
        return None
    if key in RESUMABLE:
        return ("可续", "建议恢复执行或重新入队，并确认幂等标记")
    if key in VOID:
        return ("作废", "建议标记归档并从队列/账本移除调度，不再执行")
    return ("需人工", "建议人工核对阻塞原因/失败日志，确认后再决定续跑或作废")


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="异步 campaign 运行中巡检：锁/租约过期、账本 JSONL 完整性、残留任务分类与修复建议。只读。",
    )
    parser.add_argument("--repo", required=True, help="campaign 根目录（必填）")
    parser.add_argument("--ledger-file", required=True, help="账本 JSONL 路径（必填）")
    parser.add_argument("--lock-file", default=None, help="锁 JSON 路径（可选）")
    parser.add_argument("--queue-file", default=None, help="队列 JSONL 路径（可选）")
    parser.add_argument("--now", default=None, help="当前时间 ISO8601（默认系统 UTC 时间）")
    args = parser.parse_args(argv)

    repo = os.path.abspath(args.repo)
    if not os.path.isdir(repo):
        parser.error("--repo 目录不存在：{0}".format(args.repo))
    now = datetime.datetime.now(datetime.timezone.utc)
    if args.now is not None:
        now = parse_dt(args.now)
        if now is None:
            parser.error("--now 不是合法 ISO8601 时间：{0}".format(args.now))

    findings = []
    fails = 0
    warns = 0

    def report(tag, name, detail, suggestions=None):
        nonlocal fails, warns
        findings.append((tag, name, detail, suggestions or []))
        if tag == "FAIL":
            fails += 1
        elif tag == "WARN":
            warns += 1

    # 1. 锁/租约。
    if args.lock_file:
        lock_path = resolve(repo, args.lock_file)
        if not os.path.exists(lock_path):
            report("INFO", "锁/租约", "锁文件不存在（无锁）")
        else:
            try:
                with open(lock_path, "r", encoding="utf-8-sig") as handle:
                    data = json.load(handle)
            except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
                report("FAIL", "锁/租约", "锁文件无法解析：{0}".format(exc),
                       ["确认锁文件为合法 JSON，含 holder/lease_until；坏锁先备份再按流程重置"])
            else:
                holder = str(data.get("holder", "")).strip() if isinstance(data, dict) else ""
                lease = parse_dt(data.get("lease_until")) if isinstance(data, dict) else None
                if not isinstance(data, dict) or not holder or lease is None:
                    report("FAIL", "锁/租约", "锁文件缺 holder 或 lease_until 非法",
                           ["补齐 holder 与 ISO8601 lease_until 后重跑巡检"])
                elif lease <= now:
                    report("FAIL", "锁/租约",
                           "租约已过期：holder={0} lease_until={1}".format(holder, data.get("lease_until")),
                           ["先完成现势核查（锁/队列/账本/后台任务），再按接管阈值原子接管并记录接管事件"])
                else:
                    report("PASS", "锁/租约",
                           "租约有效：holder={0} lease_until={1}".format(holder, data.get("lease_until")))
    else:
        report("INFO", "锁/租约", "--lock-file 未提供，跳过")

    # 2. 账本 JSONL。
    ledger_path = resolve(repo, args.ledger_file)
    ledger_entries = []
    if not os.path.isfile(ledger_path):
        report("FAIL", "账本完整性", "账本文件不存在：{0}".format(args.ledger_file),
               ["核对 --ledger-file 路径；初始化账本或从备份恢复后再巡检"])
    else:
        entries, problems = parse_jsonl(ledger_path, "账本")
        if entries is None:
            report("FAIL", "账本完整性", "账本读取失败", problems +
                   ["确认文件为 UTF-8 JSONL 且可读"])
        elif problems:
            report("FAIL", "账本完整性", "发现 {0} 个问题".format(len(problems)), problems + [
                "修复坏行（从备份恢复或人工补全），保留原行号与修复记录后再继续"])
        else:
            ledger_entries = entries
            report("PASS", "账本完整性", "JSONL 逐行完整且无重复 task_id（条目数={0}）".format(len(entries)))

    # 3. 队列（可选）。
    queue_entries = []
    if args.queue_file:
        queue_path = resolve(repo, args.queue_file)
        if not os.path.isfile(queue_path):
            report("FAIL", "队列完整性", "队列文件不存在：{0}".format(args.queue_file),
                   ["核对 --queue-file 路径或从备份恢复队列"])
        else:
            entries, problems = parse_jsonl(queue_path, "队列")
            if entries is None:
                report("FAIL", "队列完整性", "队列读取失败", problems +
                       ["确认文件为 UTF-8 JSONL 且可读"])
            elif problems:
                report("FAIL", "队列完整性", "发现 {0} 个问题".format(len(problems)), problems + [
                    "修复坏行/重复项后重跑巡检"])
            else:
                queue_entries = entries
                report("PASS", "队列完整性", "JSONL 逐行完整且无重复 task_id（条目数={0}）".format(len(entries)))
                ledger_ids = {str(obj.get("task_id")) for _, obj in ledger_entries}
                missing_ledger = [str(obj.get("task_id")) for _, obj in entries
                                  if str(obj.get("task_id")) not in ledger_ids]
                if missing_ledger:
                    report("WARN", "队列↔账本核对",
                           "队列有 {0} 项未入账：{1}".format(len(missing_ledger), ",".join(missing_ledger)),
                           ["为这些 task_id 补账本行（或从队列移除），再交接"])
                elif ledger_entries:
                    report("PASS", "队列↔账本核对", "队列 task_id 均能在账本中找到")
    else:
        report("INFO", "队列巡检", "--queue-file 未提供，跳过")

    # 4. 残留任务分类。
    seen_ids = set()
    combined = []
    for source, entries in (("账本", ledger_entries), ("队列", queue_entries)):
        for line_no, obj in entries:
            task_id = str(obj.get("task_id"))
            if task_id in seen_ids:
                continue
            seen_ids.add(task_id)
            combined.append((source, line_no, task_id, str(obj.get("status"))))
    residual = []
    for source, line_no, task_id, status in combined:
        verdict = classify(status)
        if verdict is None:
            continue
        residual.append((source, line_no, task_id, status, verdict))
    if residual:
        counts = {"可续": 0, "需人工": 0, "作废": 0}
        hints = []
        for source, line_no, task_id, status, (category, advice) in residual:
            counts[category] += 1
            hints.append("{0}:{1} task={2} status={3} -> {4}；修复建议：{5}".format(
                source, line_no, task_id, status, category, advice))
        report("WARN", "残留任务分类",
               "残留 {0} 项：可续={1} 需人工={2} 作废={3}".format(
                   len(residual), counts["可续"], counts["需人工"], counts["作废"]),
               hints)
    else:
        report("PASS", "残留任务分类", "无残留非终态任务")

    print("doctor_check: repo={0} now={1} (read-only)".format(repo, now.isoformat()))
    for tag, name, detail, hints in findings:
        print("[{0}] {1} — {2}".format(tag, name, detail))
        for hint in hints:
            print("  " + hint)
    if fails:
        print("RESULT: FAIL (fail={0} warn={1})".format(fails, warns))
        return 1
    print("RESULT: PASS (fail=0 warn={0})".format(warns))
    return 0


if __name__ == "__main__":
    sys.exit(main())
