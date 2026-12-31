# 开发流程流水线

> **首要规则（P0 · 技能分层）**：通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。单一事实源：`shared/rules/TEAM-RULES.md`；规则详情：`docs/SKILL-BOUNDARY.md`。

本文定义 bots 的软件开发流程流水线：六个阶段、每阶段执行 bot、退出证据与门禁。阶段定义为通用层；某项目各阶段的实际 bot 与执行者由 lead-bots 按路由表解析（见「路由」）。

## 阶段表

| 阶段 | 执行 bot | 退出证据（交接物） | 门禁 |
|---|---|---|---|
| 1. 需求研究 | research-bots、product-bots | 目标 + 约束 + 验收标准草案 | owner 确认 |
| 2. 架构规划 | architect-bots | ADR + tracer-bullet 工作分解（声明阻塞边）+ 每片验收清单 | owner 确认后才进实现 |
| 3. 实现 | dev-bots | TDD 证据、diff、PR 说明 | 自动（CI / validate-skills） |
| 4. 评审 | review-bots（security-bots 并行） | Standards/Spec 双轴报告、blast radius、AI slop 检查 | 阻断项清零 |
| 5. 验证 | qa-bots | 按验收清单逐条执行的证据 | 证据齐备（acceptance-evidence-check） |
| 6. 合入发布 | devops-bots | merge / CI 记录 | change-control-gate（含 approval-gate） |

## 交接契约

- 每次阶段移交走 `local/bot-handoff-protocol`，交接单按该协议的输出格式，至少覆盖：目标与背景、输入与事实源（含写入范围）、已完成/未完成与原因、验证证据、风险与未决、下一步与唤醒条件。
- 下一阶段 bot 不得开始，除非上游证据齐备。

## 台账

- workflow-bots 以 `local/workflow-ledger` 维护流水线状态台账，记录每阶段的进入/退出证据。
- 跳过门禁或证据缺失 = 台账异常：登记异常并通知 lead-bots 与 owner。

## 路由

- lead-bots 按 `memory/projects.md` 调度路由表解析每阶段的实际 bot 与执行者（两层调度：`direct` 或 `adapter:<适配器名>`）。
- 本文件的阶段定义为通用层，执行 bot 列保持通用骨架名；实例映射只在安装后的 bot 家目录维护，不写入本文件。

## 技能分层与项目接入

通用方法层（怎么规划、改码、评审、验证、收口）由 bot 团队技能统一承载，跨项目维护一份；项目只保留领域能力/项目专属技能、可执行门禁（verify 命令、契约/阶段门代码）、领域规则与硬约束、项目专属治理审计方法与验收证据、唤醒词表。规则全文与删/留判定清单见 [`SKILL-BOUNDARY.md`](SKILL-BOUNDARY.md)。

项目接入按 [`templates/PROJECT-AGENTS-TEMPLATE.md`](templates/PROJECT-AGENTS-TEMPLATE.md) 在项目 `AGENTS.md` 写入：阶段 → bot/技能路由表、项目门禁命令、项目专属技能清单、唤醒词表；不把 bot 团队技能复制进项目。bot 通用技能（如 `local/git-closeout`、`local/governance-close-loop`）只从项目 `AGENTS.md` 读取项目差异参数，不内联项目规则。

新项目从零接入、立项、立 CI/CD 门禁与技能/治理沉淀的完整步骤见 [`NEW-PROJECT-BOOTSTRAP.md`](NEW-PROJECT-BOOTSTRAP.md)（文档链：边界规则 → 项目模板 → 启动指南 → 实例部署）。

## 门禁裁决

- 门禁只有三处 owner 确认：需求出口、架构出口、阻断项豁免；其余自动化。
- agent 不得自批门禁：owner 确认必须来自 owner 本人的明确答复，agent 代批与口头转述无效。
