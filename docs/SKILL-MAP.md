# SKILL-MAP — bot × 技能组合

本表是各 bot `skills.yaml` 的权威说明。技能来源三层：

- **M** = `mattpocock/*`：vendored 自 [mattpocock/skills](https://github.com/mattpocock/skills)（MIT），路径 `shared/skills/upstream/mattpocock/<name>/`
- **P** = `pstack/*`：vendored 自 [backnotprop/pstack](https://github.com/backnotprop/pstack)（MIT），路径 `shared/skills/upstream/pstack/<name>/`
- **L** = `local/*`：本仓自写，路径 `shared/skills/local/<group>/<name>/`

共 24 个 bot；vendored 上游技能 64 个（M 25 + P 39），local 技能 49 个，合计 113 个技能目录。

## 通用 15 bots

| Bot | 角色 | Matt Pocock（M） | pstack（P） | local（L） |
|---|---|---|---|---|
| `architect-bots` | 系统架构师 | codebase-design, domain-modeling, grill-with-docs, to-spec, wayfinder, prototype, improve-codebase-architecture, grilling, research | architect, arena, how, why, interrogate, principle-boundary-discipline, principle-exhaust-the-design-space | bot-handoff-protocol |
| `dev-bots` | 开发工程师 | tdd, implement, implement-spec, diagnosing-bugs, pr, code-review, setup-pre-commit | typescript-best-practices, correct, principle-prove-it-works, principle-test-behavior-not-implementation, principle-fix-root-causes | bot-handoff-protocol |
| `review-bots` | 代码评审官 | code-review, writing-for-agents | blast-radius, unslop, principle-attack-the-premise, principle-prove-it-works, principle-test-behavior-not-implementation | review-report, bot-handoff-protocol |
| `product-bots` | 产品经理 | grill-me, grilling, to-spec, to-tickets, to-questionnaire, triage, wayfinder, domain-modeling, research | reframe, sharpen | bot-handoff-protocol |
| `lead-bots` | 技术负责人 / 协调者 | wayfinder, to-tickets, chief-of-staff, handoff, retro, grilling, domain-modeling, research, writing-for-agents | swarm, show-me-your-work, reflect | bot-handoff-protocol, status-brief, governance-close-loop, autonomous-dispatch |
| `qa-bots` | 测试工程师 | tdd, triage | benchmark-checklist, create-verification-skill, maintain-verification-skill, show-me-your-work, correct | review-report, bot-handoff-protocol |
| `debug-bots` | 排障工程师 | diagnosing-bugs, research | why, how, figure-it-out, show-me-your-work, correct, principle-fix-root-causes, principle-prove-it-works, principle-never-block-on-the-human, principle-encode-lessons-in-structure | bot-handoff-protocol |
| `devops-bots` | DevOps 工程师 | setup-pre-commit, setup-matt-pocock-skills, research | env-setup, principle-make-operations-idempotent, principle-prove-it-works | release-readiness, ci-failure-triage, git-closeout, async-campaign-ops |
| `security-bots` | 安全工程师 | code-review, research | blast-radius, unslop, correct, principle-attack-the-premise, principle-boundary-discipline | threat-modeling, security-checklist, review-report |
| `uiux-bots` | UI/UX 设计师 | prototype, grill-me, grilling | show-me-your-work | ux-review, a11y-checklist, design-system |
| `data-bots` | 数据工程师 | domain-modeling, tdd | principle-model-the-domain, correct | data-modeling, sql-migration-review |
| `docs-bots` | 技术写作者 | writing-for-agents, domain-modeling | technical-writing, unslop | docs-sync, api-doc-style |
| `maintain-bots` | 维护工程师 | improve-codebase-architecture, codebase-design, grilling, domain-modeling, code-review | principle-subtract-before-you-add, principle-migrate-callers-then-delete-legacy-apis, correct | tech-debt-audit, dependency-upgrade |
| `research-bots` | 研究员 | research, prototype | figure-it-out, show-me-your-work, principle-prove-it-works, principle-never-block-on-the-human, principle-encode-lessons-in-structure, reframe, sharpen | research-brief |
| `ai-bots` | AI/LLM 工程师 | tdd, code-review, research | benchmark-checklist | prompt-eval, rag-quality-review, llm-cost-review, guardrail-checklist |

## 治理 4 bots（`bots/` 下）

| Bot | 角色 | Matt Pocock（M） | pstack（P） | local（L） |
|---|---|---|---|---|
| `alignment-bots` | 架构-实现对齐官 | code-review, domain-modeling, writing-for-agents, to-spec | how, why, show-me-your-work, principle-prove-it-works | alignment-traceability, drift-register, acceptance-evidence-check, approval-gate |
| `steward-bots` | SSOT 与变更治理官 | domain-modeling, writing-for-agents, grill-with-docs, grilling, to-spec | show-me-your-work, principle-encode-lessons-in-structure, principle-minimize-reader-load | ssot-governance, change-control-gate, approval-gate, version-anchor-sync, skill-admission |
| `workflow-bots` | 流程与账本审计官 | chief-of-staff, handoff, retro, writing-for-agents, to-tickets | reflect, show-me-your-work | workflow-ledger, ops-improvement-loop, status-brief, bot-handoff-protocol |
| `authorization-bots` | 授权与红线条法官 | grilling, to-questionnaire | principle-boundary-discipline, principle-never-block-on-the-human, show-me-your-work | scope-authorization, approval-gate, opsec-budget, kill-switch, ops-improvement-loop, roe-authoring |

## 两层调度

调度分两层：路由层不理解执行者私有协议，适配层封装执行者协议。

- **路由层（lead-bots）**：按 `bots/lead-bots/memory/projects.md` 的调度路由表（列：项目 / 仓库路径 / 执行者 / 方式）解析执行者。方式 `direct` 直接派发；方式 `adapter:<名字>` 转交对应适配 bot。路由层不内联任何适配器协议，也不代替适配器回显结果。
- **适配层（瘦适配器 bot）**：为协议特殊的执行者（门禁确认、会话追踪、precheck 回显）按需创建的瘦适配 bot，绑定唯一执行者与项目，只做派发、汇总与状态追踪，不执行仓库工作；不在仓库中预置骨架，协议见 `shared/skills/local/common/executor-adapter/`。

新建适配器步骤见 `CONTRIBUTING.md` 的「新增适配器 bot」。

## AI red team 领域 overlay 5 bots（`domains/ai-red-team/bots/` 下）

| Bot | 角色 | Matt Pocock（M） | pstack（P） | local（L） |
|---|---|---|---|---|
| `engagement-bots` | 战役编排官 | to-spec, to-tickets, wayfinder, grilling, domain-modeling, research | architect, arena, swarm, principle-never-block-on-the-human, principle-outcome-oriented-execution | engagement-planning, scope-authorization, approval-gate, opsec-budget, kill-switch, payload-registry, bot-handoff-protocol |
| `payload-bots` | 载荷与提示词资产管理员 | domain-modeling, tdd | interrogate, arena, correct, skill-creator, principle-prove-it-works | payload-registry, bot-handoff-protocol |
| `evidence-bots` | 证据与判定审计官 | research, code-review | show-me-your-work, correct, benchmark-checklist | evidence-chain-audit, proof-card, report-gate, bot-handoff-protocol |
| `eval-bots` | 评测基线管理员 | tdd, research | benchmark-checklist, create-verification-skill, maintain-verification-skill, create-formal-verification-skill | benchmark-management, metric-definition |
| `framework-bots` | 威胁框架与合规映射官 | research | — | framework-mapping, coverage-declaration, report-gate, status-brief |

## local 49 技能分组

| 分组 | 技能 |
|---|---|
| `local/common`（4） | bot-handoff-protocol, status-brief, executor-adapter, autonomous-dispatch |
| `local/review`（1） | review-report |
| `local/ops`（4） | release-readiness, ci-failure-triage, git-closeout, async-campaign-ops |
| `local/security`（2） | threat-modeling, security-checklist |
| `local/uiux`（3） | ux-review, a11y-checklist, design-system |
| `local/data`（2） | data-modeling, sql-migration-review |
| `local/docs`（2） | docs-sync, api-doc-style |
| `local/maintain`（2） | tech-debt-audit, dependency-upgrade |
| `local/research`（1） | research-brief |
| `local/ai`（4） | prompt-eval, rag-quality-review, llm-cost-review, guardrail-checklist |
| `local/governance`（14） | alignment-traceability, drift-register, acceptance-evidence-check, ssot-governance, change-control-gate, version-anchor-sync, workflow-ledger, ops-improvement-loop, scope-authorization, approval-gate, opsec-budget, kill-switch, governance-close-loop, skill-admission |
| `local/ai-red-team`（10） | engagement-planning, payload-registry, evidence-chain-audit, proof-card, report-gate, benchmark-management, metric-definition, framework-mapping, coverage-declaration, roe-authoring |

## 技能 owner（主责 bot）

规则：每个技能只有一个事实源；被多个 bot 引用的技能（如 `code-review`、`tdd`、`principle-prove-it-works`）只有一份副本，归属唯一 owner bot，其余 bot **只引用同一个 ref**，不写变体、不复制内容、不改名。未在下表列出的单引用技能，owner 即唯一引用它的 bot；local 技能按分组归对应角色 bot。机器可读映射见 `docs/skill-owners.json`，`scripts/validate-skills.ps1` 会输出重复技能矩阵与 owner 报告。

| Owner（主责 bot） | 主责/共享技能 |
|---|---|
| `lead-bots` | wayfinder, to-tickets, handoff, retro, chief-of-staff, show-me-your-work, swarm, reflect, bot-handoff-protocol, status-brief, governance-close-loop（必治，协调跨角色治理闭环与关闭判定）, autonomous-dispatch（自主派发与并发策略） |
| `product-bots` | grilling, to-spec, grill-me, triage, to-questionnaire, sharpen, reframe |
| `architect-bots` | domain-modeling, grill-with-docs, codebase-design, improve-codebase-architecture, why, how, arena, interrogate, architect, principle-boundary-discipline |
| `research-bots` | research |
| `review-bots` | code-review, unslop, blast-radius, principle-attack-the-premise, review-report |
| `dev-bots` | tdd, correct, principle-test-behavior-not-implementation, principle-prove-it-works |
| `qa-bots` | benchmark-checklist, create-verification-skill, maintain-verification-skill |
| `debug-bots` | diagnosing-bugs, figure-it-out, principle-fix-root-causes |
| `devops-bots` | setup-pre-commit, git-closeout（必清）, async-campaign-ops（无人值守长跑 campaign 运维与交接七检） |
| `docs-bots` | writing-for-agents |
| `uiux-bots` | prototype |
| `steward-bots` | principle-encode-lessons-in-structure, skill-admission（技能仓库扩展准入检查单，归 SSOT 与变更治理官） |
| `workflow-bots` | ops-improvement-loop |
| `authorization-bots` | principle-never-block-on-the-human, approval-gate, opsec-budget, scope-authorization, kill-switch, roe-authoring（授权规则 ROE 文档起草与 digest 机检） |
| `evidence-bots` | report-gate |
| `payload-bots` | payload-registry |

> `governance-close-loop` 选 `lead-bots` 为 owner 的理由：治理闭环需要跨角色编排（审计→派修复→举证→门禁 verify→关闭判定），`lead-bots` 是路由与放行责任人；`workflow-bots` 保留流程/账本审计（`workflow-ledger`、`ops-improvement-loop`），两者职责不重叠。`git-closeout` 归 `devops-bots`（提交/发布/远端核验的职责方）。

## 模板全量 vs 当前实例启用

本仓库 24 个 bot 是**模板全量**（每个骨架的 `skills.yaml` 声明该角色完整技能清单）；Orca 里的实例是**按阶段启用的子集/组合**，实例名（如 `3-plan`）只代表部署序号，不等于骨架名。当前实例映射与偏差（只读报告以 `scripts/doctor-installed.ps1` 为准）：

| 实例 | 对应模板骨架 | 模板技能数 | 当前实例技能数 | 差异说明 |
|---|---|---|---|---|
| `2-dev` | `dev-bots` | 13 | 13 | 一致 |
| `3-plan` | `lead-bots` + `architect-bots` 扩展集 | 28（并集） | 39 | 模板并集 28（`lead-bots` 16 + `architect-bots` 17 − 重叠 5）+ 已登记实例增量 12 个（figure-it-out, grill-me, ops-improvement-loop, principle-encode-lessons-in-structure, principle-never-block-on-the-human, principle-prove-it-works, reframe, research-brief, sharpen, to-questionnaire, triage, workflow-ledger）= 40；实例 39 尚缺批次2新增 `autonomous-dispatch`（按 §11.2 重装对齐）；`governance-close-loop` 已装（2026-12-31 对齐） |
| `4-review` | `review-bots` | 9 | 9 | 一致 |
| `5-security` | `security-bots` | 10 | 10 | 一致 |
| `6-qa` | `qa-bots` | 9 | 9 | 一致 |
| `7-devops` | `devops-bots` | 10 | 9 | `local/git-closeout` 已装（2026-12-31 对齐）；批次2新增 `local/async-campaign-ops` 待按 §11.2 重装对齐 |
| `8-paw` | 瘦适配器（按 `executor-adapter` 骨架，无独立模板 bot） | 3 | 3 | `bot-handoff-protocol` + `status-brief` + `executor-adapter` |

- 模板清单是**期望基线**；实例增量必须按 `docs/DEPLOY-PLAYBOOK.md` 的「实例层增量」记录并定期判断是否回写模板，避免模板与实例漂移。
- `3-plan` 的 12 个增量中，通用方法类应回写模板/组合说明，项目专属或临时技能不得写入模板。
- 重装/对齐实例时用 `.\install.ps1 -Bot <骨架名> -Instance <实例名>`（自定义实例名，如 `-Bot dev-bots -Instance 2-dev`；组合骨架可依次跑 `lead-bots` 与 `architect-bots` 同一实例；无独立模板的瘦适配器用 `.\install.ps1 -Instance 8-paw` 仅写首要规则）；差异只用 `.\scripts\doctor-installed.ps1` 检查，不手工删装。

## 变更规则

- 各 bot 的 `bots/<bot>/skills.yaml`（领域 bot 在 `domains/ai-red-team/bots/<bot>/skills.yaml`）是实际安装清单；本表与之一致，改清单时同步更新本表。
- 新增技能引用必须指向存在的技能目录并通过 `scripts/validate-skills.ps1`；技能分层与归属判定见 `docs/SKILL-BOUNDARY.md`。
- 同一 bot 内技能名不重复；本地补齐的技能放 `local/`，不改 vendored 上游副本（见 `CONTRIBUTING.md`）。
- 被多 bot 引用的技能遵循 owner 制：只有一份源，其他 bot 只加同一 ref；owner 变更同步更新本表与 `docs/skill-owners.json`。
