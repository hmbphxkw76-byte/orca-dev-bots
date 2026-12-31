# orca-dev-bots

> **首要规则（P0 · 技能分层）**：通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。
>
> 单一事实源：`shared/rules/TEAM-RULES.md`（顶层入口 `RULES.md`）；规则详情：`docs/SKILL-BOUNDARY.md`；项目接入模板：`docs/templates/PROJECT-AGENTS-TEMPLATE.md`。安装即生效：`install.ps1` 自动把 managed block 写入实例 `SOUL.md` 最顶部并安装 `TEAM-RULES.md` 到 bot home 根目录，新项目无需再另行约定。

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
├─ shared/
│  ├─ rules/TEAM-RULES.md     # 首要规则（P0）单一事实源（SOUL managed block 与守卫的权威文本）
│  └─ skills/
│     ├─ upstream/
│     │  ├─ mattpocock/       # 来自 mattpocock/skills 的 vendored 技能（MIT）
│     │  └─ pstack/           # 来自 backnotprop/pstack 的 vendored 技能（MIT）
│     └─ local/               # 本仓自写技能 49 个（含 local/ops/git-closeout、local/ops/async-campaign-ops、local/common/autonomous-dispatch、local/governance/skill-admission、local/ai-red-team/roe-authoring）
├─ scripts/
│  ├─ validate-skills.ps1     # 校验技能引用、frontmatter、SOUL 技能提及、技能 scripts/、本地技能与 lock，输出 owner 报告
│  ├─ check-team-rules.ps1    # 本仓 P0 首要规则守卫（SOUL 区块位置/一致性、无项目泄漏、模板/安装/文档）
│  ├─ doctor-installed.ps1    # 只读对比已安装实例技能与仓库模板的偏差
│  └─ sync-upstream.ps1       # 同步上游 vendored 技能
├─ docs/                      # INSTALL / CONTRIBUTING / SKILL-MAP / SKILL-BOUNDARY / WORKFLOW / DEPLOY-PLAYBOOK / NEW-PROJECT-BOOTSTRAP
│  ├─ templates/              # PROJECT-AGENTS-TEMPLATE.md（贴进项目 AGENTS.md 的接入片段）
│  │  └─ ci/                  # 新项目 CI 守卫模板：check-skill-boundary.ps1 + skill-boundary.yml
│  └─ bot-generic-skill-names.txt # 通用技能名清单（生成项目守卫用；内嵌快照在模板脚本中）
├─ .github/workflows/validate.yml # 本仓 CI：validate-skills.ps1 + check-team-rules.ps1
├─ RULES.md                   # 首要规则（P0）顶层入口（规则本体见 shared/rules/TEAM-RULES.md）
├─ install.ps1                # 安装 bot 定义/技能/首要规则到 ~/.orca/bots/<name>（支持 -Instance/-BotsRoot）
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
全仓共 113 个技能目录（vendored 64 + local 49）；通用方法由 bot 团队承载，项目只留领域能力/门禁/规则，见 `docs/SKILL-BOUNDARY.md`。

## 快速开始

前置：Windows PowerShell 5.1+、已安装 Orca CLI。

```powershell
# 1. 先用 Orca 创建 bot（install.ps1 不会自动创建 bot）
orca bot create --offer --name dev-bots --purpose '<一句话 purpose>'

# 2. 安装模板、记忆骨架与技能
.\install.ps1 -Bot dev-bots

# 可选：覆盖已有 MEMORY.md / memory/projects.md（默认不覆盖已有记忆）
.\install.ps1 -Bot dev-bots -Force

# 可选：把骨架安装到已有自定义实例名（保留实例 SOUL 内容，仅置顶注入首要规则）
.\install.ps1 -Bot dev-bots -Instance 2-dev
.\install.ps1 -Bot lead-bots -Instance 3-plan
.\install.ps1 -Bot architect-bots -Instance 3-plan

# 可选：仅写入首要规则到已有实例（无独立模板的瘦适配器，如 8-paw）
.\install.ps1 -Instance 8-paw

# 可选：安装所有 bot（目标目录不存在的 bot 会提示先创建）
.\install.ps1 -All
```

验证技能引用与锁文件、检查本仓 P0 首要规则，并只读查看已安装实例与模板的偏差：

```powershell
.\scripts\validate-skills.ps1
.\scripts\check-team-rules.ps1
.\scripts\doctor-installed.ps1
```

文档索引：

- 技能分层与项目接入规则（通用方法归 bot 团队，项目只留领域能力/门禁/规则）：`docs/SKILL-BOUNDARY.md`
- 项目 `AGENTS.md` 接入模板（阶段路由表、门禁命令、项目技能清单、唤醒词表）：`docs/templates/PROJECT-AGENTS-TEMPLATE.md`
- 新项目 CI 守卫模板（守项目）：`docs/templates/ci/check-skill-boundary.ps1` + `docs/templates/ci/skill-boundary.yml`（通用技能名清单 `docs/bot-generic-skill-names.txt`）
- 新项目接入与技能沉淀指南：`docs/NEW-PROJECT-BOOTSTRAP.md`
- bot × 技能矩阵、owner、模板全量 vs 实例启用：`docs/SKILL-MAP.md`
- 开发流程流水线：`docs/WORKFLOW.md`
- 从零部署到 Orca、项目技能收敛与实例增量：`docs/DEPLOY-PLAYBOOK.md`
- 安装、验证与迁移：`docs/INSTALL.md`；贡献与上游同步：`docs/CONTRIBUTING.md`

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
