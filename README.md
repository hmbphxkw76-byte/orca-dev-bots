# orca-dev-bots

面向 AI 编程开发的通用 bots 模板与技能库：为 Orca 提供可直接安装的角色定义（`SOUL.md`）、
记忆骨架（`MEMORY.md`、`memory/projects.md`）、技能清单（`skills.yaml`）与可复用的技能目录。

共 **24 个 bot**：

- 通用 bot 15 个（`bots/`：覆盖架构、开发、评审、产品、测试、排障、运维、安全、设计、数据、文档、维护、研究、AI 工程等）
- 治理 bot 4 个（`bots/`：对齐、SSOT 与变更治理、流程审计、授权与红线）
- AI red team 领域 bot 5 个（`domains/ai-red-team/bots/`）

调度采用两层架构：lead-bots 作为通用路由层，按其 `memory/projects.md` 调度路由表解析执行者；协议特殊的执行者经由其瘦适配 bot 协作，适配协议见 `shared/skills/local/common/executor-adapter/`。瘦适配器 bot 按需创建，不在仓库中预置骨架。

各 bot 的角色与技能组合详见 `docs/SKILL-MAP.md`；开发流程流水线见 `docs/WORKFLOW.md`。

## 仓库结构

```text
.
├─ bots/                      # 通用 bot（15 个）+ 治理 bot（4 个）与 _template/ 模板骨架；瘦适配器 bot 按需创建，不在仓库中预置骨架
│  ├─ _template/              # SOUL.md / MEMORY.md / memory/projects.md / skills.yaml
│  └─ <bot-name>/
├─ domains/
│  └─ ai-red-team/bots/       # AI red team 领域 bot（5 个）
├─ shared/skills/
│  ├─ upstream/
│  │  ├─ mattpocock/          # 来自 mattpocock/skills 的 vendored 技能（MIT）
│  │  └─ pstack/              # 来自 backnotprop/pstack 的 vendored 技能（MIT）
│  └─ local/                  # 本仓自写技能
├─ scripts/
│  ├─ validate-skills.ps1     # 校验技能引用、frontmatter 与 lock
│  └─ sync-upstream.ps1       # 同步上游 vendored 技能
├─ docs/                      # INSTALL.md / CONTRIBUTING.md / SKILL-MAP.md
├─ install.ps1                # 把 bot 定义与技能安装到 ~/.orca/bots/<name>
├─ upstream.lock.json         # 上游仓库 commit 与白名单技能锁定
├─ THIRD-PARTY-NOTICES.md     # 第三方许可与署名
└─ .gitignore
```

## 技能来源

技能分三层，在 bot 的 `skills.yaml` 中以 `<source>/<name>` 引用：

| 来源 | 引用写法 | 仓库内路径 | 许可 |
|---|---|---|---|
| Matt Pocock | `mattpocock/<name>` | `shared/skills/upstream/mattpocock/<name>/` | MIT |
| pstack | `pstack/<name>` | `shared/skills/upstream/pstack/<name>/` | MIT |
| 本仓本地 | `local/<name>` | `shared/skills/local/**/<name>/` | 同本仓库 |

上游技能仅 vendored `upstream.lock.json` 中白名单列出的目录（mattpocock 25 个、pstack 39 个），
保留各自 `LICENSE` 与 `THIRD-PARTY-NOTICES.md` 署名。`shared/skills/upstream/` 下的文件不要直接手改。

## 快速开始

前置：Windows PowerShell 5.1+、已安装 Orca CLI。

```powershell
# 1. 先用 Orca 创建 bot（install.ps1 不会自动创建 bot）
orca bot create --offer --name dev-bots --purpose '<一句话 purpose>'

# 2. 安装模板、记忆骨架与技能
.\install.ps1 -Bot dev-bots

# 可选：覆盖已有 MEMORY.md / memory/projects.md（默认不覆盖已有记忆）
.\install.ps1 -Bot dev-bots -Force

# 可选：安装所有 bot（目标目录不存在的 bot 会提示先创建）
.\install.ps1 -All
```

验证技能引用与锁文件：

```powershell
.\scripts\validate-skills.ps1
```

更详细的安装、验证与迁移说明见 `docs/INSTALL.md`；贡献与上游同步流程见 `docs/CONTRIBUTING.md`；
从零部署到 Orca 并接入外部执行者（规划层/执行层解耦）的实战手册见 `docs/DEPLOY-PLAYBOOK.md`。

## 上游同步

上游技能通过脚本从 GitHub 拉取，不会把本地副本的改动推回上游：

```powershell
# 预览差异，不改文件
.\scripts\sync-upstream.ps1 -Pack all -DryRun

# 同步指定上游并更新 upstream.lock.json
.\scripts\sync-upstream.ps1 -Pack mattpocock
.\scripts\sync-upstream.ps1 -Pack pstack
```

同步完成后请人工检查差异（含 `THIRD-PARTY-NOTICES.md` 中的 commit）再提交。

## 许可与署名

- 本仓库自写内容见仓库许可（如有）。
- 第三方上游技能：见 [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md)，其中列出上游仓库 URL、锁定 commit、
  MIT 许可证全文与版权行。
