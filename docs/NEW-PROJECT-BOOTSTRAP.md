# 新项目接入与技能沉淀指南（NEW-PROJECT-BOOTSTRAP）

> **首要规则（P0 · 技能分层）**：通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。
>
> 规则本体：`shared/rules/TEAM-RULES.md`；规则详情：`docs/SKILL-BOUNDARY.md`；项目接入模板：`docs/templates/PROJECT-AGENTS-TEMPLATE.md`。本指南面向新项目启动：先读本节，再按步骤执行。

本文是「边界规则 → 项目模板 → 启动指南 → 实例部署」文档链的启动指南：说明新项目如何完全独立地使用 orca-dev-bots 的 bot 团队技能组合开发，以及如何在项目迭代中沉淀项目专属 skill 与治理流程。

## 1. 新项目如何利用 orca-dev-bots 的技能组合开发

### 1.1 完全独立原则

- **新项目仓库不含 orca-dev-bots 拷贝/子模块**，也不引用任何 bot home 路径（如 `~/.orca/bots/...`）。
- 唯一跨边界契约是**项目 `AGENTS.md` 中的「阶段 → bot/技能路由表 + 项目门禁命令」**（按 `docs/templates/PROJECT-AGENTS-TEMPLATE.md` 填写）。
- 换人、换 IDE、甚至不用 Orca 也能照常开发：规则在 `AGENTS.md` 里，门禁在项目自己的 CI/脚本里。
- **可选逃生通道**：团队决定离开 Orca 时，把当前用到的通用技能一次性 vendor 进项目（记录来源 ref、版本/日期与只读说明），作为冻结副本；这只是退出通道，不作为长期双源维护。

### 1.2 启动步骤

0. **第一件事：拷入项目 CI 守卫模板**（让项目自己的 CI 守这条规则）：
   - 把 `docs/templates/ci/check-skill-boundary.ps1` 复制到项目 `scripts/check-skill-boundary.ps1`；
   - 把 `docs/templates/ci/skill-boundary.yml` 复制到项目 `.github/workflows/skill-boundary.yml`（按项目 CI 平台调整，保留同一检查）；
   - 本地自检：`.\scripts\check-skill-boundary.ps1 -ProjectRoot .`（可加 `-RequireVerifyCommand` 强制要求已有真实 verify 命令）。
   - 守卫行为：项目 `AGENTS.md` 缺四块必填（阶段路由表/门禁命令/项目专属技能清单/唤醒词表）即失败；项目技能目录（`skills/`、`.planning/skills/`、`.agents/skills/`）出现与 bot 团队通用技能同名的影子副本（目录名或 `SKILL.md` frontmatter `name:` 精确同名）即失败；允许项目扩展用不同命名（如 `<name>-project` 或 `project-<name>`）。通用技能名清单来源 `docs/bot-generic-skill-names.txt`（已内嵌快照到模板脚本，也可用 `-GenericNamesFile` 指向更新后的清单）。
   - **两套守卫区分**：`docs/templates/ci/check-skill-boundary.ps1` 守**新项目**（项目 `AGENTS.md` + 项目技能目录）；`scripts/check-team-rules.ps1` 守 **orca-dev-bots 本仓**（SOUL managed block、规则本体一致性、本仓无项目泄漏、模板/安装/文档索引）。不要把两者混用。
1. **选已装 bot 链**：默认 `3-plan` → `2-dev` → `4-review` / `5-security` → `6-qa` → `7-devops`；外部 IDE/特殊协议执行者按需建瘦适配 bot（参考 `8-paw` 与 `shared/skills/local/common/executor-adapter/`）。
2. **立项**：`3-plan` 用 `grilling`、`to-spec`、`to-tickets` 把需求澄清成 spec 与可执行 tickets，明确验收标准与写入边界。
3. **写 `AGENTS.md`**：从 `docs/templates/PROJECT-AGENTS-TEMPLATE.md` 拷贝片段，填三块必填内容：**阶段路由表**、**项目门禁命令**、**项目专属技能清单**；唤醒词表可选（需要“必清/必治”等触发时填）。
4. **登记实例路由**：在 `3-plan` 的 `memory/projects.md` 登记一行项目路由（项目 / 仓库路径 / 执行者 / 方式 `direct` 或 `adapter:<适配器名>`）。这是**实例状态，不进项目仓库**。
5. **立 CI/CD 门禁**（项目自己拥有，不靠提示词）：
   - **L1 本地 pre-commit**：lint / format / typecheck / 单测；可参考 `2-dev` 的 `setup-pre-commit`。
   - **L2 CI PR 门禁**：全量测试 + 覆盖率/安全扫描 + 变更检查；评审证据来自 `4-review` / `5-security`。
   - **L3 发布门禁**：构建 / 冒烟 / 发布就绪检查 + 审批；对应 `7-devops` 的 `release-readiness`、`change-control-gate`、`approval-gate`。
   - **最小验证资产**：用 `6-qa` 的 `create-verification-skill` 模式建至少一条真实驱动主流程的 e2e/验证脚本，并纳入 `verify` 命令。
6. **试跑一单**：从需求阶段走完一次到验证/收口，确认 `AGENTS.md` 契约字段齐全、门禁命令可执行、bot 能读取项目审计方法与验收口径。

## 2. 如何基于项目实际需求与特色沉淀 skill 与治理流程

### 2.1 沉淀原则

- **沉淀到项目仓库**：项目专属知识、门禁、审计方法、验收证据留在项目。
- **只有跨项目通用的才上收 orca-dev-bots**：按 `docs/SKILL-BOUNDARY.md` 判定；上收走 bot 团队仓库变更（提 ticket/PR），项目不依赖 bot 团队即时状态。
- 项目不重写工程链路（规划/改码/评审/验证/收口）；项目专属治理流程 = 项目自己的审计方法文档 + 唤醒词表，入口指向 bot 链（`3-plan` 编排）。

### 2.2 每次迭代/复盘的三问落点表（retro / ops-improvement-loop）

| 发现/问题 | 落点 | 做法与示例 |
|---|---|---|
| **领域知识/领域方法**（只有本项目成立） | **项目专属技能** | 放项目内 `skills/` 或 `.planning/skills/`；提示词包带 frontmatter（`name` / `description`），标注 owner 与触发场景 |
| **重复犯的错 / 硬约束** | **优先代码化进项目门禁** | 能写成脚本/CI 检查就落成可执行门禁（verify 命令、契约测试、schema 校验）；不能代码化的写进 `AGENTS.md` 硬规则，并写清验证方式 |
| **跨项目通用方法**（换项目仍成立） | **上收 bot 团队** | 在 orca-dev-bots 的 `shared/skills/local/<group>/<name>/` 新建/修改技能（先过 `local/skill-admission` 准入检查单：扩展分级、命名落位、登记三件、防技能通胀门槛），加入 owner bot 的 `skills.yaml`，跑 `validate-skills.ps1`；项目里删除重复版本，改为按 `AGENTS.md` 契约引用 |

判定口诀与 `SKILL-BOUNDARY.md` 一致：**领域能力留、门禁留、项目规则留、审计方法留；通用方法论删并归 bot 团队**。

### 2.3 技能/门禁版本演进

- **bot 团队侧升级**：`scripts/sync-upstream.ps1` 同步上游 + `install.ps1 -All -Prune`（骨架同名实例；自定义名实例按 `DEPLOY-PLAYBOOK.md` §2 复制）+ `scripts/doctor-installed.ps1` 只读核验偏差。升级对**所有项目**生效，不需逐项目改文件。
- **项目侧升级**：项目只需维护 `AGENTS.md` 契约（阶段路由/门禁命令/项目技能清单/唤醒词表）与自身门禁/领域技能；bot 团队技能变更不要求改项目仓库。
- **实例层差异**：实例/项目临时增量按 `DEPLOY-PLAYBOOK.md`「实例层增量」记录；通用增量回写模板，项目专属不写模板。

## 3. 与现有文档的关系

```text
边界规则   docs/SKILL-BOUNDARY.md              （什么归 bot 团队、什么留项目；删/留判定清单）
项目模板   docs/templates/PROJECT-AGENTS-TEMPLATE.md（贴进项目 AGENTS.md 的片段）
启动指南   docs/NEW-PROJECT-BOOTSTRAP.md       （本文：新项目接入 + 技能/治理沉淀）
实例部署   docs/DEPLOY-PLAYBOOK.md             （从零部署 bot、收敛项目技能、实例增量与回写）
```

配套参考：`docs/WORKFLOW.md`（阶段流水线与门禁）、`docs/SKILL-MAP.md`（bot × 技能矩阵、owner 与实例映射）、`scripts/validate-skills.ps1` / `scripts/doctor-installed.ps1`（校验与偏差报告）。

## 4. 自检清单

- [ ] 新项目仓库没有 orca-dev-bots 拷贝/子模块，也没有 bot home 路径引用。
- [ ] 已拷入 `scripts/check-skill-boundary.ps1` 与 `.github/workflows/skill-boundary.yml`，项目 CI 通过守卫（无通用技能影子副本、四块契约齐全、verify 命令存在）。
- [ ] 项目 `AGENTS.md` 含阶段路由表、项目门禁命令、项目专属技能清单（及唤醒词表）。
- [ ] L1/L2/L3 门禁均为项目可执行命令/CI，并有一条真实主流程验证资产。
- [ ] 实例路由登记在 `3-plan` 的 `memory/projects.md`，未写入项目仓库。
- [ ] 项目专属技能有 owner；通用方法已引用 bot 团队技能，项目内无重复打包通用技能。
- [ ] 复盘沉淀按三问落点表分流；上收 bot 团队的变更通过 `validate-skills.ps1` 并更新 owner/矩阵。
