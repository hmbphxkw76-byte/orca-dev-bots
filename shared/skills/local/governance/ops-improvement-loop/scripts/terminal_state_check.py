#!/usr/bin/env python3
"""收口终态机械核验脚本（仅用 Python3 标准库，无第三方依赖）。

用法：
    python terminal_state_check.py --repo <仓库根路径>
        [--branches "auto/,chore/,wip/"]
        [--expect "关键词:相对路径,..."]

判据（全部通过 exit 0；任一 FAIL exit 1；参数或用法错误非零退出）：
    1. 本地 main 与 origin/main 指向同一提交；
    2. 主工作树 git status --porcelain 为空；
    3. git worktree 仅有主树（无额外链接工作树）；
    4. 名称匹配 --branches 前缀（逗号分隔，默认 auto/,chore/,wip/）的本地分支，
       逐一执行 git cherry main <branch> 且无独有提交（输出零行）；
       与开放 PR 关联的分支由调用方豁免：脚本只输出提示，不联网查询 PR 状态；
    5. --expect 中每个 "关键词:相对路径" 均在指定文件（按 UTF-8 读取）中命中。

自测命令（在支持 sh 的环境执行；临时目录用完即删）：
    t=$(mktemp -d) && git -C "$t" init -q -b main && git -C "$t" config user.email t@example.com && git -C "$t" config user.name t && echo ok > "$t/README.md" && git -C "$t" add README.md && git -C "$t" commit -qm init && git -C "$t" update-ref refs/remotes/origin/main HEAD && python terminal_state_check.py --repo "$t" --expect "ok:README.md" && rm -rf "$t"
"""

import argparse
import os
import subprocess
import sys

DEFAULT_BRANCH_PREFIXES = "auto/,chore/,wip/"


def _reconfigure_stdout():
    """尽量以 UTF-8 输出，避免非中文控制台编码导致中文报错。"""
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def run_git(repo, args):
    """在指定仓库执行 git 命令，返回 (returncode, stdout, stderr)。"""
    proc = subprocess.run(
        ["git", "-C", repo] + list(args),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return proc.returncode, proc.stdout, proc.stderr


def list_worktrees(repo):
    """解析 git worktree list --porcelain，按出现顺序返回工作树字典列表。"""
    code, out, err = run_git(repo, ["worktree", "list", "--porcelain"])
    if code != 0:
        raise RuntimeError(err.strip() or "git worktree list failed")
    entries = []
    current = None
    for line in out.splitlines():
        if not line.strip():
            if current is not None:
                entries.append(current)
                current = None
            continue
        if line.startswith("worktree "):
            if current is not None:
                entries.append(current)
            current = {"path": line[len("worktree "):].strip(), "branch": None}
        elif current is not None and line.startswith("branch "):
            current["branch"] = line[len("branch "):].strip()
    if current is not None:
        entries.append(current)
    return entries


def parse_prefixes(raw):
    prefixes = [p.strip() for p in raw.split(",")]
    if not prefixes or any(not p for p in prefixes):
        raise ValueError("--branches 需要逗号分隔的非空前缀列表")
    return prefixes


def parse_expect(raw):
    specs = []
    parts = [p.strip() for p in raw.split(",")]
    if not parts or any(not p for p in parts):
        raise ValueError("--expect 需要逗号分隔的 关键词:相对路径 列表")
    for part in parts:
        if ":" not in part:
            raise ValueError("--expect 条目缺少冒号：{0}".format(part))
        keyword, rel = part.split(":", 1)
        keyword = keyword.strip()
        rel = rel.strip()
        if not keyword or not rel:
            raise ValueError("--expect 条目关键词或路径为空：{0}".format(part))
        if os.path.isabs(rel) or rel.startswith(("/", "\\")) or ":" in rel:
            raise ValueError("--expect 路径必须是仓库内相对路径：{0}".format(rel))
        norm = os.path.normpath(rel)
        if norm == ".." or norm.startswith(".." + os.sep) or norm.startswith("../"):
            raise ValueError("--expect 路径不得越出仓库：{0}".format(rel))
        specs.append((keyword, rel))
    return specs


def main(argv=None):
    _reconfigure_stdout()
    parser = argparse.ArgumentParser(
        description="收口终态机械核验：main 同步、主树干净、仅主工作树、前缀分支无独有提交、期望关键词命中。",
    )
    parser.add_argument("--repo", required=True, help="目标 git 仓库路径（必填）")
    parser.add_argument(
        "--branches",
        default=DEFAULT_BRANCH_PREFIXES,
        help="需要检查独有提交的本地分支前缀，逗号分隔（默认 auto/,chore/,wip/）",
    )
    parser.add_argument(
        "--expect",
        default=None,
        help='期望命中的 "关键词:相对路径" 列表，逗号分隔（可选）',
    )
    args = parser.parse_args(argv)

    try:
        prefixes = parse_prefixes(args.branches)
        expect_specs = parse_expect(args.expect) if args.expect is not None else []
    except ValueError as exc:
        parser.error(str(exc))

    repo = os.path.abspath(args.repo)
    if not os.path.isdir(repo):
        parser.error("--repo 路径不存在或不是目录：{0}".format(args.repo))
    try:
        code, out, err = run_git(repo, ["rev-parse", "--is-inside-work-tree"])
    except FileNotFoundError:
        parser.error("未找到 git 命令，请确认 git 在 PATH 中")
    if code != 0 or out.strip().lower() != "true":
        parser.error("--repo 不是 git 工作树：{0}".format(args.repo))

    try:
        worktrees = list_worktrees(repo)
    except RuntimeError as exc:
        print("FAIL: 无法读取 worktree 列表：{0}".format(exc))
        return 1

    main_tree = worktrees[0]["path"] if worktrees else repo
    results = []

    def add(number, title, ok, detail, extra=None):
        results.append((number, title, ok, detail, extra or []))

    # 判据 1：本地 main == origin/main。
    c1, main_sha, e1 = run_git(repo, ["rev-parse", "--verify", "main^{commit}"])
    c2, origin_sha, e2 = run_git(repo, ["rev-parse", "--verify", "origin/main^{commit}"])
    if c1 != 0:
        add(1, "本地 main 与 origin/main 一致", False, "无法解析本地 main 分支")
    elif c2 != 0:
        add(1, "本地 main 与 origin/main 一致", False, "无法解析 origin/main（缺少远端跟踪引用）")
    else:
        a, b = main_sha.strip(), origin_sha.strip()
        add(1, "本地 main 与 origin/main 一致", a == b,
            "main={0} origin/main={1}".format(a[:12], b[:12]))

    # 判据 2：主树 porcelain 净。
    c3, status_out, e3 = run_git(main_tree, ["status", "--porcelain"])
    if c3 != 0:
        add(2, "主工作树 porcelain 净", False, "git status 失败：{0}".format(e3.strip()))
    else:
        dirty = [line for line in status_out.splitlines() if line.strip()]
        add(2, "主工作树 porcelain 净", len(dirty) == 0,
            "主树={0}；未提交/未跟踪条目={1}".format(main_tree, len(dirty)),
            ["  " + line for line in dirty[:20]])

    # 判据 3：worktree 仅主树。
    extra_wt = [wt["path"] for wt in worktrees[1:]]
    add(3, "git worktree 仅主树", len(worktrees) <= 1,
        "工作树数量={0}".format(len(worktrees)),
        ["  额外工作树：" + p for p in extra_wt])

    # 判据 4：前缀分支 git cherry main 零独有提交。
    c4, refs_out, e4 = run_git(repo, ["for-each-ref", "--format=%(refname:short)", "refs/heads"])
    hint = "提示：与开放 PR 关联的前缀分支由调用方豁免（本脚本不联网判断 PR 状态）。"
    if c4 != 0:
        add(4, "前缀分支无独有提交", False, "无法列出本地分支：{0}".format(e4.strip()), [hint])
    else:
        branches = [b.strip() for b in refs_out.splitlines() if b.strip()]
        matched = [
            b for b in branches
            if b != "main" and any(b.startswith(prefix) for prefix in prefixes)
        ]
        if not matched:
            add(4, "前缀分支无独有提交", True,
                "无匹配前缀（{0}）的本地分支".format(",".join(prefixes)), [hint])
        else:
            bad = []
            details = []
            for branch in matched:
                cc, cherry_out, cc_err = run_git(repo, ["cherry", "main", branch])
                if cc != 0:
                    bad.append(branch)
                    details.append("  {0}: git cherry 失败：{1}".format(branch, cc_err.strip()))
                    continue
                lines = [line for line in cherry_out.splitlines() if line.strip()]
                if lines:
                    bad.append(branch)
                    details.append("  {0}: 独有提交 {1} 条".format(branch, len(lines)))
                else:
                    details.append("  {0}: 0 条独有提交".format(branch))
            add(4, "前缀分支无独有提交", len(bad) == 0,
                "检查分支={0}；超限分支={1}".format(len(matched), len(bad)), details + [hint])

    # 判据 5：--expect 关键词命中。
    if not expect_specs:
        add(5, "--expect 关键词命中", True, "未提供 --expect，跳过")
    else:
        details = []
        all_hit = True
        for keyword, rel in expect_specs:
            target = os.path.join(main_tree, rel)
            if not os.path.isfile(target):
                all_hit = False
                details.append("  缺失文件：{0}（关键词：{1}）".format(rel, keyword))
                continue
            try:
                with open(target, "r", encoding="utf-8-sig") as handle:
                    content = handle.read()
            except (OSError, UnicodeDecodeError) as exc:
                all_hit = False
                details.append("  读取失败：{0}（{1}）".format(rel, exc))
                continue
            if keyword in content:
                details.append("  命中：{0} -> {1}".format(rel, keyword))
            else:
                all_hit = False
                details.append("  未命中：{0} 中找不到关键词 {1}".format(rel, keyword))
        add(5, "--expect 关键词命中", all_hit,
            "检查条目={0}".format(len(expect_specs)), details)

    failed = 0
    for number, title, ok, detail, extra in results:
        tag = "PASS" if ok else "FAIL"
        if not ok:
            failed += 1
        print("[{0}] {1}. {2} — {3}".format(tag, number, title, detail))
        for line in extra:
            print(line)
    if failed:
        print("RESULT: FAIL (failed={0}/{1})".format(failed, len(results)))
        return 1
    print("RESULT: PASS ({0}/{0})".format(len(results)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
