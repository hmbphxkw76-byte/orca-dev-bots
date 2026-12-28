# 安装指南

本文说明如何在 Orca 中创建 bot、安装本仓库提供的模板与技能、验证安装结果，以及迁移到新机器。

## 前置条件

- Windows，PowerShell 5.1 或更高版本
- 已安装 Orca，且 `orca` 命令在 `PATH` 中
- 已 clone 本仓库（下文命令在仓库根目录执行）

## 1. 创建 bot

`install.ps1` **不会自动创建 bot**。它会先检查 `$env:USERPROFILE\.orca\bots\<name>` 是否存在，
不存在时打印创建命令并以非 0 退出。请先手动创建：

```powershell
orca bot create --offer --name <name> --purpose '<一句话 purpose>'
```

`<name>` 必须是本仓库中已定义的 bot，例如 `dev-bots`、`review-bots`、`alignment-bots`
或 `domains/ai-red-team/bots/` 下的领域 bot。bot 定义位于：

- `bots/<name>/skills.yaml`（治理 bot 与通用 bot）
- `domains/<domain>/bots/<name>/skills.yaml`（领域 bot）

## 2. 使用 install.ps1 安装

```powershell
# 安装单个 bot
.\install.ps1 -Bot <name>

# 安装所有 bot（跳过 bots/_template）
.\install.ps1 -All

# 强制覆盖已有记忆文件与全部技能
.\install.ps1 -Bot <name> -Force
```

行为说明：

- 目标目录：`$env:USERPROFILE\.orca\bots\<name>`。不存在则提示 `orca bot create --offer ...` 命令并非 0 退出。
- **SOUL.md**：总是从 bot 定义覆盖更新。
- **MEMORY.md**、**memory/projects.md**：目标已存在且未指定 `-Force` 时跳过，保留已有记忆；
  不存在或指定 `-Force` 时从 bot 定义（缺失则回退到 `bots/_template/`）拷贝。
- **技能**：解析 `skills.yaml` 的 `skills` 列表：
  - `mattpocock/<x>` → `shared/skills/upstream/mattpocock/<x>`
  - `pstack/<x>` → `shared/skills/upstream/pstack/<x>`
  - `local/<x>` → 在 `shared/skills/local/` 下递归查找名为 `<x>` 且含 `SKILL.md` 的目录
  - 解析到的技能目录复制到 `<botHome>\skills\<x>\`（同名目录先删除再复制）
  - 任一引用无法解析到含 `SKILL.md` 的目录时报错并以非 0 退出
- `-All` 会依次处理所有 bot；目标 bot home 不存在的会提示创建命令并最终以非 0 退出。

## 3. 验证

校验仓库内所有 bot 的技能引用、被引用技能的 `SKILL.md` frontmatter（`name:`、`description:`）
以及 `upstream.lock.json` 中的技能目录：

```powershell
.\scripts\validate-skills.ps1
```

全部通过时输出 `PASS` 并以 0 退出；否则列出错误并以 1 退出。

安装后可检查目标目录：

```powershell
Get-ChildItem "$env:USERPROFILE\.orca\bots\<name>"
Get-ChildItem "$env:USERPROFILE\.orca\bots\<name>\skills"
```

## 4. 迁移到新机器

1. 在新机器上 clone 本仓库。
2. 用 `orca bot create --offer --name <name> --purpose '<purpose>'` 重新创建需要的 bot（先建 bot 再安装）。
3. 从旧机器备份并恢复 `$env:USERPROFILE\.orca\bots\<name>\MEMORY.md` 与 `memory\projects.md`
   （如需要保留记忆），或直接带入旧机器的 `~/.orca/bots/` 目录。
4. 运行 `.\install.ps1 -Bot <name>` 安装 SOUL.md 与技能。注意：未加 `-Force` 时不会覆盖已恢复的
   MEMORY.md 与 memory/projects.md。
5. 运行 `.\scripts\validate-skills.ps1` 确认仓库技能引用完整。
