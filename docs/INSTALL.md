# 安装指南

> **首要规则（P0 · 技能分层）**：通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。
>
> 规则本体：`shared/rules/TEAM-RULES.md`；规则详情：`docs/SKILL-BOUNDARY.md`；项目接入模板：`docs/templates/PROJECT-AGENTS-TEMPLATE.md`。**装完即生效**：`install.ps1` 会把 managed block 写入已装 bot 的 `SOUL.md` 最顶部（标题行后）并把 `TEAM-RULES.md` 放到 bot home 根目录，新项目无需另行约定。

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
# 安装单个 bot（目标目录 ~/.orca/bots/<name>）
.\install.ps1 -Bot <name>

# 把骨架安装到已有自定义实例目录（实例名与骨架名不同时，用 -Instance 指定 bot home 名）
.\install.ps1 -Bot dev-bots -Instance 2-dev
# 组合骨架（如 3-plan = lead-bots + architect-bots 并集；重复执行只刷新置顶首要规则与技能，不删未声明技能）
.\install.ps1 -Bot lead-bots -Instance 3-plan
.\install.ps1 -Bot architect-bots -Instance 3-plan

# 仅写入首要规则（给无独立模板的已有实例/瘦适配器，如 8-paw）：只注入 SOUL managed block + TEAM-RULES.md
.\install.ps1 -Instance 8-paw

# 安装所有 bot（跳过 bots/_template）
.\install.ps1 -All

# 强制覆盖已有记忆文件与全部技能
.\install.ps1 -Bot <name> -Force

# 预览模式：逐 bot 列出将安装/更新/跳过的文件与技能，不写任何文件
.\install.ps1 -Bot <name> -WhatIf
.\install.ps1 -All -WhatIf

# 安装后按 skills.yaml 对齐技能目录（详见第 3 节）
.\install.ps1 -Bot <name> -Prune
.\install.ps1 -Bot <name> -Prune -WhatIf          # 只列出将删除项，不真删
.\install.ps1 -Bot <name> -Prune -IncludeUnmarked # 把无标记目录一并纳入删除

# 单技能增装：只解析并安装该 ref 到该 bot
.\install.ps1 -Bot <name> -Skill pstack/<skill-name>
```

行为说明：

- 目标目录：`$env:USERPROFILE\.orca\bots\<name>`（可用 `-BotsRoot <路径>` 覆盖根目录，便于临时目录自验）。不存在则提示 `orca bot create --offer ...` 命令并非 0 退出。
- **-Instance <botHomeName>**：指定实际 bot home 目录名（默认等于模板 `-Bot <name>`）。用于真实实例名与仓库骨架名不同的场景（如 `-Bot dev-bots -Instance 2-dev`）；`-Bot` 仍选模板定义，`-Instance` 只改目标目录。不指定 `-Bot` 只给 `-Instance` 时为规则模式：仅注入 SOUL 置顶 managed block 并安装 `TEAM-RULES.md`，不动技能与记忆。
- **SOUL.md**：不存在时从 bot 定义模板安装；已存在时**保留实例已有内容**，只幂等替换/追加 `<!-- BEGIN team-rules --> ... <!-- END team-rules -->` 首要规则 managed block，并把它放在标题行之后的最顶部（重复运行不重复插入、位置不漂移）。
- **TEAM-RULES.md**：每次安装/升级把 `shared/rules/TEAM-RULES.md` 复制到 bot home 根目录（与 `SOUL.md` 同级），并在输出中提示“已写入首要规则”。
- **不碰 Orca 托管文件**：不修改 bot home 的 `AGENTS.md`、`CLAUDE.md`、`bot.json`。
- **MEMORY.md**、**memory/projects.md**：目标已存在且未指定 `-Force` 时跳过，保留已有记忆（安装首要规则不会覆盖它们）；
  不存在或指定 `-Force` 时从 bot 定义（缺失则回退到 `bots/_template/`）拷贝。
- **技能**：解析 `skills.yaml` 的 `skills` 列表：
  - `mattpocock/<x>` → `shared/skills/upstream/mattpocock/<x>`
  - `pstack/<x>` → `shared/skills/upstream/pstack/<x>`
  - `local/<x>` → 在 `shared/skills/local/` 下递归查找名为 `<x>` 且含 `SKILL.md` 的目录
  - 解析到的技能目录复制到 `<botHome>\skills\<x>\`（同名目录先删除再复制；`scripts/`、`references/`、`agents/` 等附属目录随技能目录一并复制）
  - 任一引用无法解析到含 `SKILL.md` 的目录时报错并以非 0 退出
- **技能来源标记**：install.ps1 复制的每个技能目录都会写入 `skills\<x>\.installed-from`
  （内容为来源引用，如 `pstack/<skill-name>`），供 `-Prune` 判定目录是否由本脚本安装。
- **-WhatIf**：预览模式，逐 bot 分组列出将安装/更新/跳过的文件与技能（配合 `-Prune` 时还列出
  将删除的技能目录），不写任何文件；引用无法解析或 bot home 不存在时同样报 `ERROR` 并以非 0 退出。
- **-Skill <ref>**：单技能增装，只解析并安装该 ref 到 `<botHome>\skills\`（与全量安装相同的
  解析/覆盖/标记逻辑），不改 SOUL.md/MEMORY.md。ref 必须存在于技能源，否则报 `ERROR` 并以
  退出码 2 结束。`-Skill` 必须与 `-Bot` 组合（可再加 `-Instance` 指定目标实例），不能与 `-All`、`-Prune` 组合。
- **-Prune [-IncludeUnmarked]**：安装时按 `skills.yaml` 对齐技能目录，详见第 3 节。
- `-All` 会依次处理所有 bot；目标 bot home 不存在的会提示创建命令并最终以非 0 退出。

## 3. 技能退役与 Prune

技能的来源声明在 bot 的 `skills.yaml` 中。要让一个技能退役，按声明式流程操作：

1. 从对应 bot 的 `skills.yaml` 中移除该技能条目（例如 `- pstack/<skill-name>`）。
2. 预览将删除的技能目录（不写任何文件）：

   ```powershell
   .\install.ps1 -Bot <name> -Prune -WhatIf
   ```

3. 确认后落盘执行（该命令同时会做一次常规安装，使磁盘与声明对齐）：

   ```powershell
   .\install.ps1 -Bot <name> -Prune
   ```

Prune 的判定规则：

- 只处理 `~/.orca/bots/<name>/skills/` 下**未被 `skills.yaml` 声明**的技能目录，删除前逐个列出目录名。
- 只删除带 `.installed-from` 标记的目录（即由 install.ps1 从本仓库技能源复制的条目）。
- 不带标记的目录（例如手工放入 bot 家目录的本地自研技能）不属于 install.ps1 管理范围：
  默认跳过并打印 `WARN:` 提示，不会被误删。
- `-Prune -IncludeUnmarked` 会把无标记目录一并删除；仅在确认目录可删时使用。
- `skills.yaml` 声明为空（`skills: []`）时，`-Prune` 会清空全部带标记的已装技能。
- 当次安装中任一技能引用解析失败时，本次跳过 Prune 并打印 `WARN`（先修复 `skills.yaml` 再重试），
  避免在半失败状态下误删。

`.installed-from` 标记的含义：内容为该技能目录的来源引用（如 `pstack/<skill-name>`、
`local/<skill-name>`），每次覆盖安装（含 `-Skill` 增装）都会重写。旧版本安装的技能没有该标记，
首次带 `-Prune` 运行时只会得到 `WARN` 提示，不会被删除；确认后可用 `-Prune -IncludeUnmarked`
一次性纳入。

## 4. 验证

校验仓库内所有 bot 的技能引用、被引用技能的 `SKILL.md` frontmatter（`name:`、`description:`）
以及 `upstream.lock.json` 中的技能目录：

```powershell
.\scripts\validate-skills.ps1
```

全部通过时输出 `PASS` 并以 0 退出；否则列出错误并以 1 退出。脚本还会输出重复技能矩阵与 owner 报告（只读），并校验各 bot `SOUL.md` 提到的技能可在该 bot 的 `skills.yaml`/仓库解析、本地技能目录均含 `SKILL.md`（孤立 local 技能默认 WARN）、含 `scripts/` 的技能目录逐脚本检查文件存在、UTF-8 可读且本地技能脚本无盘符绝对路径硬编码。

本仓首要规则守卫（CI 同款，与项目侧守卫区分）：

```powershell
.\scripts\check-team-rules.ps1
```

它校验所有 bot（含 `_template`）`SOUL.md` 的首要规则 managed block 位于标题行后最顶部且与 `shared/rules/TEAM-RULES.md` 一致、`shared/skills/local/**` 与 SOUL 无项目专有名词/实例绝对路径、项目模板四块齐全、`install.ps1` 含注入逻辑、README/关键文档索引与顶部 P0 引用。新项目自己的 CI 守卫用 `docs/templates/ci/check-skill-boundary.ps1`（守项目，不守本仓），见 `docs/NEW-PROJECT-BOOTSTRAP.md`。

安装后可检查目标目录，并只读对比实例与仓库模板的偏差（不修改任何文件）：

```powershell
Get-ChildItem "$env:USERPROFILE\.orca\bots\<name>"
Get-ChildItem "$env:USERPROFILE\.orca\bots\<name>\skills"
.\scripts\doctor-installed.ps1
.\scripts\doctor-installed.ps1 -BotsRoot "$env:USERPROFILE\.orca\bots" -FailOnDrift
```

实例增量的记录/回写规范见 `docs/DEPLOY-PLAYBOOK.md` §11；项目技能收敛见 §10。

## 5. 迁移到新机器

1. 在新机器上 clone 本仓库。
2. 用 `orca bot create --offer --name <name> --purpose '<purpose>'` 重新创建需要的 bot（先建 bot 再安装）。
3. 从旧机器备份并恢复 `$env:USERPROFILE\.orca\bots\<name>\MEMORY.md` 与 `memory\projects.md`
   （如需要保留记忆），或直接带入旧机器的 `~/.orca/bots/` 目录。
4. 运行 `.\install.ps1 -Bot <name>` 安装 SOUL.md 与技能。注意：未加 `-Force` 时不会覆盖已恢复的
   MEMORY.md 与 memory/projects.md。
5. 运行 `.\scripts\validate-skills.ps1` 确认仓库技能引用完整。
