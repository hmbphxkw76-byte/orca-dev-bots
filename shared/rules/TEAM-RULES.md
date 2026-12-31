# 团队首要规则（P0）：技能分层与项目边界

> 本文件是首要规则的**单一事实源**：`SOUL.md` 的 `team-rules` managed block、`docs/SKILL-BOUNDARY.md`、`install.ps1` 注入与 `scripts/check-team-rules.ps1` 守卫都引用本文。改动规则时先改本文，再同步所有 SOUL 区块并运行 `.\scripts\check-team-rules.ps1`。

## 规则一句话（P0）

通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。

## 边界要点

- **bot 团队通用方法层**：规划、改码、评审、验证、提交收口、治理闭环、复盘等方法论，只在 `orca-dev-bots` 维护一份（`shared/skills/` + bot `SOUL.md` / `skills.yaml`）。
- **项目层**：产品能力/领域技能、可执行门禁（verify 命令、契约/阶段门代码、CI）、领域规则与硬约束（`AGENTS.md`）、项目专属治理审计方法与验收证据、唤醒词表。
- **项目不复制/不 fork 通用技能**；bot 通用技能不内联项目名、项目路径或项目业务规则；项目差异只能通过项目 `AGENTS.md` 契约字段注入（缺失时技能明确降级并说明）。
- **通用缺口上收**：项目发现通用方法缺口时，在 `orca-dev-bots` 新增/修改 local 技能并指定 owner，项目不依赖本仓即时状态；项目专属内容留在项目仓库。
- 完整判定清单与反模式见 `docs/SKILL-BOUNDARY.md`；项目接入模板见 `docs/templates/PROJECT-AGENTS-TEMPLATE.md`；新项目起步见 `docs/NEW-PROJECT-BOOTSTRAP.md`。

## 装完即生效

- `install.ps1` 安装或升级 bot 时，会把下方 managed block **幂等**写入已装 bot 的 `SOUL.md`（保留实例已有其它内容，只替换/追加该区块；重复运行不会重复插入）。
- 同时把本文件副本安装到 `<botHome>/TEAM-RULES.md`；不改已装 bot 的 `MEMORY.md` / `memory/projects.md`（除非显式 `-Force`），不碰 Orca 托管的 `AGENTS.md` / `CLAUDE.md` / `bot.json`。
- 安装完成即按本规则运行，新项目无需再另行约定。

## 注入区块（managed block，install.ps1 与 check-team-rules.ps1 的单一来源）

<!-- BEGIN team-rules -->
## 首要规则（P0，必读）
- 通用方法（规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载，项目内不重复建设通用技能。
- 项目仓库只放：产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表。
- bot 通用技能不内联项目名/项目路径；项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。
- 规则本体：shared/rules/TEAM-RULES.md（实例副本：<botHome>/TEAM-RULES.md）；项目接入：docs/templates/PROJECT-AGENTS-TEMPLATE.md。
<!-- END team-rules -->

## 守卫

- 本仓：`.\scripts\check-team-rules.ps1` 与 `.\scripts\validate-skills.ps1`（见 `.github/workflows/validate.yml`）。
- 新项目：拷贝 `docs/templates/ci/check-skill-boundary.ps1` 与 `docs/templates/ci/skill-boundary.yml` 到项目，守项目自己的 `AGENTS.md` 与技能目录（与本仓守卫是两套脚本：前者守项目、后者守本仓）。
