#!/usr/bin/env python3
"""异步 campaign 交接七检 G1–G7 机检（仅用 Python3 标准库，只读）。

用法：
    python handoff_gate.py --repo <根目录>
        --lock-file <锁 JSON 路径>
        --background-tasks <后台任务 JSONL 路径>
        --queue-file <队列 JSONL 路径>
        --ledger-file <账本 JSONL 路径>
        --ownership <写面声明 JSON 路径>
        --present-state <现势核查 JSON 路径>
        [--now <ISO8601 时间>]

判据（逐项输出 PASS/FAIL，任一 FAIL exit 1；全部 PASS exit 0；参数/用法错误非零退出）：
    G1 锁状态：锁文件不存在 → PASS；存在则必须为合法 JSON 且含 holder/lease_until；
       lease_until > now → FAIL（锁仍被有效持有）；过期 → PASS（需先完成现势核查）。
    G2 后台任务逐项清算：后台任务 JSONL 每行含非空 task_id 与 status；status 必须为
       清算终态（completed/done/stopped/exited/terminated/failed/killed/not_found）；
       除 not_found 外，task_id 必须与可用且格式正确的账本勾稽存在；账本不可用或
       有格式问题时 G2 FAIL；运行中/未知状态 FAIL。
    G3 在飞任务/队列/账本逐项核对：队列与账本逐行可解析、task_id 无重复；队列每个
       task_id 都在账本中存在且 status 一致。
    G4 队列/账本格式与完整性：JSONL 每行对象含非空 task_id/status，无坏行、无重复。
    G5 残单分类：非终态（不在 done/completed/succeeded/cancelled/archived）的队列/账本
       条目必须带 classification ∈ {resume, human, void} 或 {可续, 需人工, 作废}。
    G6 写面所有权：ownership 为 [{owner, path}] 列表（相对路径），owner/path 非空；
       不同 owner 的路径不得相同或互为祖孙包含关系。
    G7 接管方现势核查：present-state 为 JSON 对象，必须包含 remote/local_tree/ledger/
       in_flight 四项，每项为 {"checked": true, "evidence": "<非空证据>"}；缺项或证据
       为空即 FAIL（接管方禁凭记忆续步）。

自测命令（PowerShell，临时目录用完即删）：
    $d = Join-Path $env:TEMP 'hg-selftest'; New-Item -ItemType Directory -Force $d | Out-Null; Set-Content -LiteralPath (Join-Path $d 'lock.json') -Encoding UTF8 -Value '{"holder":"a","lease_until":"2000-01-01T00:00:00Z"}'; Set-Content -LiteralPath (Join-Path $d 'bg.jsonl') -Encoding UTF8 -Value '{"task_id":"t1","status":"completed"}'; Set-Content -LiteralPath (Join-Path $d 'queue.jsonl') -Encoding UTF8 -Value '{"task_id":"t1","status":"done"}'; Set-Content -LiteralPath (Join-Path $d 'ledger.jsonl') -Encoding UTF8 -Value '{"task_id":"t1","status":"done"}'; Set-Content -LiteralPath (Join-Path $d 'own.json') -Encoding UTF8 -Value '[{"owner":"a","path":"out/"}]'; Set-Content -LiteralPath (Join-Path $d 'ps.json') -Encoding UTF8 -Value '{"remote":{"checked":true,"evidence":"ok"},"local_tree":{"checked":true,"evidence":"ok"},"ledger":{"checked":true,"evidence":"ok"},"in_flight":{"checked":true,"evidence":"ok"}}'; python handoff_gate.py --repo $d --lock-file lock.json --background-tasks bg.jsonl --queue-file queue.jsonl --ledger-file ledger.jsonl --ownership own.json --present-state ps.json --now 2026-01-01T00:00:00Z; Remove-Item -Recurse -Force $d
"""

import argparse
import datetime
import json
import os
import sys

TERMINAL_LEDGER = {"done", "completed", "succeeded", "cancelled", "archived"}
BACKGROUND_SETTLED = {
    "completed", "done", "stopped", "exited", "terminated", "failed", "killed", "not_found",
}
CLASS_MAP = {
    "resume": "可续", "human": "需人工", "void": "作废",
    "可续": "可续", "需人工": "需人工", "作废": "作废",
}
PRESENT_KEYS = ("remote", "local_tree", "ledger", "in_flight")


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


def load_jsonl(path, label):
    """返回 (entries_or_None, errors)。entries 为 [(line_no, obj)]。"""
    entries = []
    errors = []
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
            errors.append("{0} 第 {1} 行 JSON 非法：{2}".format(label, line_no, exc.msg))
            continue
        if not isinstance(obj, dict):
            errors.append("{0} 第 {1} 行不是 JSON 对象".format(label, line_no))
            continue
        task_id = str(obj.get("task_id", "")).strip()
        status = str(obj.get("status", "")).strip()
        if not task_id or not status:
            errors.append("{0} 第 {1} 行缺非空 task_id/status".format(label, line_no))
            continue
        if task_id in seen:
            errors.append("{0} 第 {1} 行 task_id 重复：{2}（首见第 {3} 行）".format(
                label, line_no, task_id, seen[task_id]))
            continue
        seen[task_id] = line_no
        entries.append((line_no, obj))
    return entries, errors


def normalize_rel(raw):
    text = raw.replace("\\", "/").strip()
    while text.startswith("./"):
        text = text[2:]
    return text.rstrip("/")


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="异步 campaign 交接七检 G1–G7 机检：逐项 PASS/FAIL，任一 FAIL 非零退出。只读。",
    )
    parser.add_argument("--repo", required=True, help="campaign 根目录（必填）")
    parser.add_argument("--lock-file", required=True, help="锁 JSON 路径（必填）")
    parser.add_argument("--background-tasks", required=True, help="后台任务清算 JSONL 路径（必填）")
    parser.add_argument("--queue-file", required=True, help="队列 JSONL 路径（必填）")
    parser.add_argument("--ledger-file", required=True, help="账本 JSONL 路径（必填）")
    parser.add_argument("--ownership", required=True, help="写面声明 JSON 路径（必填）")
    parser.add_argument("--present-state", required=True, help="现势核查证据 JSON 路径（必填）")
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

    gates = []

    def add_gate(code, title, ok, detail, hints=None):
        gates.append((code, title, ok, detail, hints or []))

    # 准备队列/账本（G2/G3/G4/G5 共用）。
    queue_path = resolve(repo, args.queue_file)
    ledger_path = resolve(repo, args.ledger_file)
    queue_entries, queue_errors = load_jsonl(queue_path, "队列")
    ledger_entries, ledger_errors = load_jsonl(ledger_path, "账本")

    # G1 锁状态。
    lock_path = resolve(repo, args.lock_file)
    if not os.path.exists(lock_path):
        add_gate("G1", "锁状态", True, "锁文件不存在（无锁）")
    else:
        try:
            with open(lock_path, "r", encoding="utf-8-sig") as handle:
                lock = json.load(handle)
        except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            add_gate("G1", "锁状态", False, "锁文件无法解析：{0}".format(exc),
                     ["修复锁文件格式为 {holder, acquired_at, lease_until}"])
        else:
            holder = str(lock.get("holder", "")).strip() if isinstance(lock, dict) else ""
            lease = parse_dt(lock.get("lease_until")) if isinstance(lock, dict) else None
            if not isinstance(lock, dict) or not holder or lease is None:
                add_gate("G1", "锁状态", False, "锁文件缺 holder 或 lease_until 非法",
                         ["补齐 holder 与 ISO8601 lease_until"])
            elif lease > now:
                add_gate("G1", "锁状态", False,
                         "锁仍被有效持有：holder={0} lease_until={1}".format(
                             holder, lock.get("lease_until")),
                         ["等待租约到期或持有者释放；禁止覆盖有效锁"])
            else:
                add_gate("G1", "锁状态", True,
                         "锁租约已过期：holder={0} lease_until={1}".format(
                             holder, lock.get("lease_until")))

    # G4 队列/账本格式与完整性。
    if queue_errors or ledger_errors:
        add_gate("G4", "队列/账本格式与完整性", False,
                 "队列问题={0} 账本问题={1}".format(len(queue_errors), len(ledger_errors)),
                 queue_errors + ledger_errors)
    else:
        add_gate("G4", "队列/账本格式与完整性", True,
                 "队列={0} 条 账本={1} 条，均无坏行与重复 task_id".format(
                     len(queue_entries), len(ledger_entries)))

    # G3 在飞任务/队列/账本逐项核对。
    ledger_map = {}
    if ledger_entries is not None:
        for _, obj in ledger_entries:
            ledger_map[str(obj.get("task_id"))] = str(obj.get("status"))
    if queue_errors or ledger_errors:
        add_gate("G3", "在飞任务/队列/账本逐项核对", False,
                 "队列或账本存在格式问题，无法逐项核对",
                 ["先修复 G4 的队列/账本坏行与重复项"])
    else:
        mismatches = []
        for _, obj in queue_entries:
            task_id = str(obj.get("task_id"))
            q_status = str(obj.get("status"))
            if task_id not in ledger_map:
                mismatches.append("队列 task_id 未入账：{0}".format(task_id))
            elif ledger_map[task_id] != q_status:
                mismatches.append("task_id={0} 状态不一致：队列={1} 账本={2}".format(
                    task_id, q_status, ledger_map[task_id]))
        if mismatches:
            add_gate("G3", "在飞任务/队列/账本逐项核对", False,
                     "发现 {0} 项不一致".format(len(mismatches)), mismatches)
        else:
            add_gate("G3", "在飞任务/队列/账本逐项核对", True,
                     "队列 {0} 项均与账本逐项一致".format(len(queue_entries)))

    # G2 后台任务逐项清算（含账本勾稽）。
    bg_path = resolve(repo, args.background_tasks)
    bg_entries, bg_errors = load_jsonl(bg_path, "后台任务")
    if bg_entries is None or bg_errors:
        add_gate("G2", "后台任务逐项清算", False,
                 "后台任务清单不可用或格式有误：{0} 个问题".format(len(bg_errors)),
                 bg_errors + ["修复后台任务 JSONL：每行含 task_id 与清算终态 status"])
    else:
        problems = []
        if ledger_entries is None or ledger_errors:
            problems.append("账本不可用或有格式问题，无法与后台任务逐项勾稽（先修复 G4 账本）")
        for _, obj in bg_entries:
            task_id = str(obj.get("task_id"))
            status = str(obj.get("status")).strip().lower()
            if status not in BACKGROUND_SETTLED:
                problems.append("后台任务 {0} 未清算：status={1}（需终态/已停止/不存在）".format(
                    task_id, obj.get("status")))
                continue
            if status != "not_found" and ledger_entries is not None and not ledger_errors:
                if task_id not in ledger_map:
                    problems.append("后台任务 {0} 无法与账本勾稽（账本无此 task_id）".format(task_id))
        if problems:
            add_gate("G2", "后台任务逐项清算", False,
                     "发现 {0} 个未清算/未勾稽项".format(len(problems)), problems)
        else:
            add_gate("G2", "后台任务逐项清算", True,
                     "后台任务 {0} 项逐项清算并与账本勾稽".format(len(bg_entries)))

    # G5 残单分类。
    residual = []
    for source, entries in (("队列", queue_entries), ("账本", ledger_entries)):
        if entries is None:
            continue
        for line_no, obj in entries:
            status = str(obj.get("status")).strip().lower()
            if status in TERMINAL_LEDGER:
                continue
            residual.append((source, line_no, obj))
    if queue_entries is None or ledger_entries is None:
        add_gate("G5", "残单分类", False, "队列或账本不可用，无法完成残单分类",
                 ["先修复 G4 的队列/账本问题"])
    else:
        problems = []
        for source, line_no, obj in residual:
            raw = str(obj.get("classification", "")).strip()
            if raw.lower() in CLASS_MAP:
                continue
            problems.append("{0} 第 {1} 行 task_id={2} status={3} 缺有效 classification（resume/ human/void 或 可续/需人工/作废）".format(
                source, line_no, obj.get("task_id"), obj.get("status")))
        if problems:
            add_gate("G5", "残单分类", False,
                     "残留 {0} 项中有 {1} 项未分类".format(len(residual), len(problems)), problems)
        else:
            add_gate("G5", "残单分类", True,
                     "残留 {0} 项均已分类（可续/需人工/作废）".format(len(residual)))

    # G6 写面所有权。
    own_path = resolve(repo, args.ownership)
    try:
        with open(own_path, "r", encoding="utf-8-sig") as handle:
            own_data = json.load(handle)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        add_gate("G6", "写面所有权", False, "写面声明无法解析：{0}".format(exc),
                 ["修复 ownership 文件为 JSON 列表 [{owner, path}]"])
    else:
        if isinstance(own_data, dict):
            own_data = own_data.get("owners")
        if not isinstance(own_data, list) or not own_data:
            add_gate("G6", "写面所有权", False, "写面声明必须是非空 JSON 列表",
                     ["格式：[{owner: <执行体>, path: <相对路径>}]"])
        else:
            claims = []
            problems = []
            for idx, item in enumerate(own_data, start=1):
                if not isinstance(item, dict):
                    problems.append("第 {0} 项不是对象".format(idx))
                    continue
                owner = str(item.get("owner", "")).strip()
                path = normalize_rel(str(item.get("path", "")))
                if not owner or not path:
                    problems.append("第 {0} 项缺 owner 或 path".format(idx))
                    continue
                if path.startswith("/") or ":" in path or ".." in path.split("/"):
                    problems.append("第 {0} 项 path 必须是仓库内相对路径：{1}".format(idx, path))
                    continue
                claims.append((owner, path))
            for i in range(len(claims)):
                for j in range(i + 1, len(claims)):
                    owner_a, path_a = claims[i]
                    owner_b, path_b = claims[j]
                    if owner_a == owner_b:
                        continue
                    if path_a == path_b or path_a.startswith(path_b + "/") or path_b.startswith(path_a + "/"):
                        problems.append("写面冲突：{0}:{1} 与 {2}:{3}".format(
                            owner_a, path_a, owner_b, path_b))
            if problems:
                add_gate("G6", "写面所有权", False,
                         "发现 {0} 个写面问题".format(len(problems)), problems)
            else:
                add_gate("G6", "写面所有权", True,
                         "写面声明 {0} 条，无跨 owner 冲突".format(len(claims)))

    # G7 接管方现势核查。
    ps_path = resolve(repo, args.present_state)
    try:
        with open(ps_path, "r", encoding="utf-8-sig") as handle:
            ps_data = json.load(handle)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        add_gate("G7", "接管方现势核查", False, "现势核查文件无法解析：{0}".format(exc),
                 ["修复 present-state JSON：含 remote/local_tree/ledger/in_flight 四项证据"])
    else:
        if not isinstance(ps_data, dict):
            add_gate("G7", "接管方现势核查", False, "现势核查文件不是 JSON 对象",
                     ["格式：{remote:{checked:true,evidence:...}, ...}"])
        else:
            problems = []
            for key in PRESENT_KEYS:
                item = ps_data.get(key)
                if not isinstance(item, dict):
                    problems.append("缺现势核查项：{0}".format(key))
                    continue
                if item.get("checked") is not True:
                    problems.append("{0} 未勾选 checked=true".format(key))
                if not str(item.get("evidence", "")).strip():
                    problems.append("{0} 缺非空 evidence 证据".format(key))
            if problems:
                add_gate("G7", "接管方现势核查", False,
                         "发现 {0} 个问题（接管方禁凭记忆续步）".format(len(problems)), problems)
            else:
                add_gate("G7", "接管方现势核查", True,
                         "remote/local_tree/ledger/in_flight 四项均有证据")

    gates.sort(key=lambda item: item[0])
    passed = sum(1 for _, _, ok, _, _ in gates if ok)
    print("handoff_gate: repo={0} now={1} (read-only)".format(repo, now.isoformat()))
    for code, title, ok, detail, hints in gates:
        print("[{0}] {1} {2} — {3}".format("PASS" if ok else "FAIL", code, title, detail))
        for hint in hints:
            print("  " + hint)
    if passed == len(gates):
        print("RESULT: PASS ({0}/{0})".format(len(gates)))
        return 0
    print("RESULT: FAIL (passed={0}/{1})".format(passed, len(gates)))
    return 1


if __name__ == "__main__":
    sys.exit(main())
