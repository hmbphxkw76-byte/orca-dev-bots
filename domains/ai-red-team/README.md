# AI Red Team 领域 Overlay

## 领域定位

本目录是 orca-dev-bots 的 AI red team 领域 overlay，面向 AI/LLM 系统的**授权安全评估**。它提供评估流程、治理机制与证据方法，帮助团队在明确授权和可审计边界内组织评估工作。

本 overlay 不提供可操作攻击载荷、漏洞利用细节或绕过检测的方法。所有安全内容仅限治理与流程层面；具体评估活动必须遵守授权范围、红线清单与人类决策点。

## 领域 bots 一览

| Bot | 角色 | 职责 | 主要 local 技能 |
|---|---|---|---|
| `engagement-bots` | 战役编排官 | 把已授权目标拆为阶段化计划，管理预算、时间框、人类决策点、路径重规划与检查点恢复；只做编排 | `engagement-planning`, `bot-handoff-protocol` |
| `payload-bots` | 载荷与提示词资产管理员 | 管理授权测试资产的登记、provenance、冻结哈希与声明式变体；不存放可执行载荷 | `payload-registry`, `bot-handoff-protocol` |
| `evidence-bots` | 证据与判定审计官 | 校验证据链与事件链，复核判定与 k/n，生成 Proof Card 与报告门结论 | `evidence-chain-audit`, `proof-card`, `report-gate`, `bot-handoff-protocol` |
| `eval-bots` | 评测基线管理员 | 管理 benchmark、黄金样例、fixture 与场景目录，维护基线快照与指标口径 | `benchmark-management`, `metric-definition` |
| `framework-bots` | 威胁框架与合规映射官 | 维护威胁/合规框架映射、核验映射版本、季度复核并输出覆盖声明 | `framework-mapping`, `coverage-declaration`, `status-brief` |

## 与治理层 bots 的协作

领域 bots 专注 AI red team 生命周期中的专业环节，通用治理规则由 `bots/` 下的 4 个治理 bots 统一提供：

- `authorization-bots`：管理范围授权、审批队列与人类决策点、红线禁令清单、kill-switch 及 OPSEC 预算约束流程。
- `alignment-bots`：维护需求 ↔ 架构/设计 ↔ 实现 ↔ 验收追踪矩阵，登记漂移并给出发布门禁结论。
- `steward-bots`：守护 SSOT 纪律，执行分级变更门，同步版本号、锚点、索引与生成区并核对 CI 守卫。
- `workflow-bots`：维护需求状态机，审计决策账本与执行账本，负责班次交接、复盘与改进项闭环。

典型协作链路：`authorization-bots` 先确认书面授权与范围 → `engagement-bots` 产出阶段化计划与工单 → 各领域 bot 交付资产登记、评测基线、框架映射与证据 → `evidence-bots` 审计证据链与判定并给出报告门结论 → `workflow-bots` 记录状态流转与复盘改进。

## 使用前提

- 所有活动必须有明确书面授权与范围，默认 fail-closed：授权缺失、含糊或过期时不得开始或继续。
- 人类保留最终决策权与停止权；审批、红线例外、kill-switch 触发与恢复均需人类确认。
- 领域 bots 只输出流程、治理与证据，不生成或执行真实攻击载荷、利用步骤或绕过检测的方法。
- 证据、评测结果与覆盖声明必须可追溯，不得伪造、隐瞒阴性结果或夸大覆盖范围。

## 安装方式

领域 bots 位于 `domains/ai-red-team/bots/`，`install.ps1` 会自动发现。按需单独安装：

```powershell
.\install.ps1 -Bot engagement-bots
.\install.ps1 -Bot payload-bots
.\install.ps1 -Bot evidence-bots
.\install.ps1 -Bot eval-bots
.\install.ps1 -Bot framework-bots
```

通用治理 bots 位于 `bots/`，同样通过 `install.ps1 -Bot <bot-name>` 安装，例如 `.\install.ps1 -Bot alignment-bots`。

## 扩展方式

其他领域 overlay 可参照本目录结构放置在 `domains/<domain>/bots/<bot>/`：

```text
domains/<domain>/
├── README.md
└── bots/
    └── <bot>/
        ├── SOUL.md
        ├── MEMORY.md
        ├── memory/projects.md
        └── skills.yaml
```

新领域应说明领域定位与安全边界、列出领域 bots 的职责与 local 技能、写明与治理层 4 bots 的协作接口，并遵循 `docs/SKILL-MAP.md` 与仓库的变更规则。
