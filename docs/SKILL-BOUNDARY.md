# SKILL-BOUNDARY — 技能分层与项目接入规则（首要规则 P0）

> **首要规则（P0）**：通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。
>
> 单一事实源：`shared/rules/TEAM-RULES.md`（`SOUL.md` managed block 与 `scripts/check-team-rules.ps1` 均以它为准）；安装即生效说明见 `install.ps1` 与 `docs/INSTALL.md`。

一句话结论：**通用方法论由 bot 团队技能统一承载，项目只保留领域能力、可执行门禁、领域规则与项目专属治理/验收证据。**

## 1. 分层规则

| 层 | 归属 | 承载内容 | 单一事实源 | 示例 |
|---|---|---|---|---|
| **bot 团队通用方法层** | orca-dev-bots 仓库（bot 团队） | 怎么规划、怎么改码、怎么评审、怎么验证、怎么收口 | `shared/skills/`（vendored + local）与各 bot `SOUL.md` / `skills.yaml` | `mattpocock/tdd`、`mattpocock/code-review`、`pstack/principle-prove-it-works`、`local/git-closeout`、`local/governance-close-loop` |
| **项目层** | 项目仓库 | 产品/领域能力技能；可执行门禁（verify 命令、契约/阶段门代码、CI）；领域规则与硬约束（`AGENTS.md`）；项目专属治理审计方法与验收证据；唤醒词表 | 项目仓库自身（`AGENTS.md`、项目技能目录、脚本/CI） | 领域建模技能、`verify` 脚本、数据完整性路径清单、契约测试、项目验收清单、唤醒词 |

边界判断：

- 换一个项目仍然成立的方法 → bot 团队通用层。
- 含项目名、路径、业务域、数据表、接口契约、门禁命令、专属验收标准 → 项目层。
- 项目层需要“怎么做”的方法时，引用 bot 团队技能（阶段路由表 + 门禁命令），**不把 bot 技能复制/改写进项目**。
- bot 团队通用技能不得内联项目专有规则；项目差异通过 `AGENTS.md` 参数注入（例：`local/git-closeout` 从 `AGENTS.md` 读取数据完整性规则与 pre-commit/verify 命令）。

## 2. 项目技能判定清单（删 / 留）

| 项目里的技能/文档 | 判定 | 处理 |
|---|---|---|
| 领域能力（业务模型、协议、算法、行业流程） | **留** | 留在项目，服务产品能力 |
| 可执行门禁（verify 命令、契约/阶段门代码、CI 检查、schema 校验） | **留** | 留在项目，作为可执行门禁，不靠提示词自觉 |
| 项目规则与硬约束（`AGENTS.md`、数据完整性、分支/提交规范、权限边界） | **留** | 留在项目 `AGENTS.md`，作为 bot 与执行者的共同事实源 |
| 项目专属治理审计方法与验收证据（审计清单、证据模板、台账字段、验收口径） | **留** | 留在项目或项目治理技能，供通用闭环技能读取 |
| 通用方法论（规划、TDD、评审、验证、提交收口、治理闭环、复盘方法） | **删并上收 bot 团队** | 项目内删去重复打包版本，改为引用 bot 团队技能；有增量则回写 bot 团队仓库 |
| 纯提示词、无命令/无脚本/无证据的“门禁” | **改** | 要么落成可执行门禁（脚本/CI/校验命令），要么降级为说明，不假装是门禁 |
| 只有项目名不同、内容与 bot 技能重复的副本 | **删** | 引用同源 bot 技能；不得在项目里维护变体 |

判定顺序：先问“这是领域能力还是通用方法？”→ 再问“有没有可执行门禁或项目硬约束？”→ 最后看“能否用 `AGENTS.md` 参数化后上收 bot 团队？”。

## 3. 项目如何引用 bot 团队能力

1. **阶段路由表进 `AGENTS.md`**：按 `docs/templates/PROJECT-AGENTS-TEMPLATE.md` 写明阶段 → bot/技能路由（需求/架构 → 3-plan，实现 → 2-dev，评审 → 4-review/5-security，验证 → 6-qa，发布 → 7-deveops 等，以项目实际实例名为准），以及每个阶段的退出证据。
2. **门禁命令进 `AGENTS.md`**：写清项目自己的 verify/lint/test/契约检查命令；bot 只调用项目门禁命令，不在 bot 技能里内联项目命令实现。
3. **项目技能清单进 `AGENTS.md`**：只列项目专属技能（领域能力/审计方法/验收证据），并标注 owner 与门禁。
4. **唤醒词表进 `AGENTS.md`**：项目自定义唤醒词（如“必清”“必治”）映射到 bot 团队通用技能或项目技能。
5. **不复制 bot 技能进项目**：项目不 vendored、不 fork `shared/skills/`；执行者通过 Orca 已安装 bot 技能或文档引用使用。需要新通用能力时改 bot 团队仓库，走 `scripts/validate-skills.ps1` 与 `scripts/doctor-installed.ps1`。
6. **bot 侧接口契约**：bot 团队技能读取项目 `AGENTS.md` 的字段（门禁命令、数据完整性规则、PCE 强制点等）必须写进模板；字段缺失时技能明确降级并说明，不假设项目名。

接入示例片段见 `docs/templates/PROJECT-AGENTS-TEMPLATE.md`；流程总览见 `docs/WORKFLOW.md` 的「技能分层与项目接入」；新项目从零起步与技能/治理沉淀见 `docs/NEW-PROJECT-BOOTSTRAP.md`。

## 4. 技能 owner 与同步

- 每个技能只有一个事实源：vendored 技能只有一份上游副本，local 技能只有一份 `shared/skills/local/` 副本。
- 每个被多个 bot 引用的技能有唯一主责 bot（owner），见 `docs/SKILL-MAP.md` 与 `docs/skill-owners.json`；其余 bot 只引用**同一个 ref**，不写变体、不复制内容、不改名。
- 通用技能变更流程：改 bot 团队仓库 → `validate-skills.ps1` → 安装/同步到实例 → `doctor-installed.ps1` 检查偏差 → 需要时回写模板。
- 项目层只保留领域技能；项目技能若被证明是通用方法，按 §2 上收 bot 团队并在项目内删除重复版本。

## 5. 反模式

| 反模式 | 问题 | 正确做法 |
|---|---|---|
| 项目内重复打包通用技能（规划/TDD/评审/收口各存一份） | 同一方法多份漂移，修复只落到一边；项目越做越重 | 项目只留领域能力/门禁/规则，通用方法引用 bot 团队技能 |
| 技能无 owner | 不知道谁维护，重复技能被各自改写成分叉变体 | 每个技能有唯一 owner；重复引用同一 ref，见 SKILL-MAP owner 表 |
| 只靠提示词不靠可执行门禁 | 规则无法验证，agent 可以“口头通过” | 门禁落成 verify 命令/脚本/CI/契约测试，项目 `AGENTS.md` 写清命令 |
| bot 技能在 bot home 里、项目不写接口契约就断链 | 换机器/换项目后 bot 不知道项目门禁、数据规则与验收口径 | 项目 `AGENTS.md` 按模板写阶段路由、门禁命令、项目技能与唤醒词表；bot 技能只读契约字段 |
| 在 bot 通用技能里内联项目名/项目路径 | 技能不可复用，项目规则泄漏到通用层 | 项目差异参数化到 `AGENTS.md`/项目技能，通用技能保持项目无关 |
| 实例增量只留在本机家目录、不回写不记录 | 模板与实例漂移，新环境无法复现 | 按 `DEPLOY-PLAYBOOK.md`「实例层增量」记录增量，通用增量回写模板 |

## 6. 自检

- [ ] 项目 `AGENTS.md` 含阶段路由表、门禁命令、项目专属技能清单、唤醒词表。
- [ ] 项目内无重复打包的通用方法技能（规划/改码/评审/验证/收口/治理闭环）。
- [ ] 每个项目技能都有 owner，且不是 bot 团队技能的复制变体。
- [ ] 门禁是可执行命令/脚本/CI，不是只有提示词。
- [ ] 新通用技能已进对应 bot `skills.yaml`，`.\scripts\validate-skills.ps1` 通过，`.\scripts\check-team-rules.ps1` 通过，`.\scripts\doctor-installed.ps1` 无意外偏差。
- [ ] 新项目已拷入 `docs/templates/ci/check-skill-boundary.ps1` 与 `docs/templates/ci/skill-boundary.yml`，项目 CI 守卫通过（无同名影子技能、四块契约齐全、verify 命令存在）。
