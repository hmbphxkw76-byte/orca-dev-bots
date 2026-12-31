# PROJECT-AGENTS-TEMPLATE — 项目 `AGENTS.md` 接入片段

把下面片段贴进任意项目的 `AGENTS.md`，替换 `<...>` 占位符。规则：通用方法由 bot 团队技能承载（见 `docs/SKILL-BOUNDARY.md`），项目只写领域能力、可执行门禁、领域规则/硬约束、项目专属治理审计方法与验收证据、唤醒词表。不要把 bot 团队技能复制进本项目。

## 1. 阶段路由表（阶段 → bot/技能）

| 阶段 | 触发/输入 | 执行 bot | 通用技能（bot 团队承载） | 项目门禁/退出证据 |
|---|---|---|---|---|
| 需求/架构 | owner 需求、约束、验收标准草案 | `3-plan`（规划/架构） | `to-spec`、`domain-modeling`、`grilling`、`wayfinder`、`to-tickets`、`architect`（以 bot 已装技能为准） | 需求/ADR 获 owner 确认；验收标准可执行 |
| 实现 | 已确认 spec/ADR + 写入边界 | `2-dev` | `tdd`、`implement-spec`、`implement`、`diagnosing-bugs`、`pr`、`principle-prove-it-works` | 单测/类型检查通过；改动限于授权路径 |
| 评审 | PR/分支就绪 | `4-review` + `5-security`（并行） | `code-review`、`blast-radius`、`unslop`、`principle-attack-the-premise`、`threat-modeling`、`security-checklist` | 阻断项清零；安全/合规结论齐备 |
| 验证 | 评审通过 + 验收清单 | `6-qa` | `tdd`、`benchmark-checklist`、`show-me-your-work`、`create-verification-skill` | 按验收清单逐条执行并留证 |
| 发布/收口 | 验证证据齐备 | `7-devops` | `release-readiness`、`ci-failure-triage`、`git-closeout`（唤醒词“必清”） | 发布检查通过；提交已推送并核验远端 |
| 适配执行者 | 需要外部执行者/特殊协议 | `8-paw`（瘦适配器，按项目实际命名） | `bot-handoff-protocol`、`status-brief`、`executor-adapter` | 交接单回传 + 验收通过 + 状态外置 |

> 说明：`3-plan`、`2-dev`、`4-review`、`5-security`、`6-qa`、`7-devops`、`8-paw` 是当前实例名；新项目按自己的路由表/实例映射替换，阶段语义以 `docs/WORKFLOW.md` 为准。阶段门禁之外的通用不变量：agent 不得自批 owner 门禁。

## 2. 项目门禁命令

> 把 `<...>` 换成项目里真实可执行的命令；没有命令的规则不算门禁。bot 在对应阶段直接运行这些命令，不用提示词替代。

```powershell
# 安装/依赖
<install-command>

# 单元测试
<test-command>

# 类型检查 / 静态检查 / lint
<typecheck-command>
<lint-command>

# 项目 verify 总门禁（契约/阶段门/schema/领域规则）
<verify-command>

# 提交前钩子（pre-commit 必须真实运行，失败不得 --no-verify 跳过）
<pre-commit-command>

# 构建
<build-command>
```

门禁规则：

- 门禁失败先修复再继续；不得跳过、不得伪造输出、不得删除失败断言。
- 发布/合入前必须运行 `<verify-command>` 并附真实输出摘要。
- 数据完整性硬约束（项目专属，供 `local/git-closeout`、`local/governance-close-loop` 读取）：
  - 受保护路径：`<data-paths>`（例：`content/**`、`data/**`、`logs/ledger.jsonl`）
  - 共享热点/合并方式：`<merge-tool-or-rule>`
  - 并发约定：`<concurrency-rule>`
  - 禁止动作：`<forbidden-git-actions>`（默认：不 `--force`、不 `reset --hard`、不删 `main`/受保护分支）

## 3. 项目专属技能清单

> 只列项目自己的领域能力/审计方法/验收证据技能；通用方法不要在这里重复，引用 bot 团队技能即可。每项必须有 owner。

| 项目技能 | 类型（领域能力/审计方法/验收证据/门禁封装） | 位置 | Owner | 触发场景 | 对应门禁命令 |
|---|---|---|---|---|---|
| `<project-skill-a>` | 领域能力 | `<path>` | `<owner>` | `<when>` | `<command-or-n/a>` |
| `<project-skill-b>` | 项目审计方法 | `<path>` | `<owner>` | `<when>` | `<command>` |
| `<project-skill-c>` | 验收证据模板 | `<path>` | `<owner>` | `<when>` | `<command>` |

## 4. 唤醒词表

| 唤醒词 | 映射技能（bot 团队/项目） | 触发后动作 | 边界/暂停点 |
|---|---|---|---|
| 必清 | `local/git-closeout`（bot 团队） | 只暂存本会话路径 → 项目 pre-commit/verify → 推送并核验远端 → 三条件关闭判定 | 不做审计/治理；与“必治”并行互不触发 |
| 必治 | `local/governance-close-loop`（bot 团队） | 一次触发 → 审计 → 自动修复到完成 → 举证 → 项目 verify → 关闭判定 | 仅 `<PCE 强制点>` 暂停；审计方法/门禁读本文件与项目技能 |
| `<project-wake-word>` | `<project-skill-or-bot-skill>` | `<action>` | `<pause/authorization boundary>` |

> “必清”“必治”的通用流程由 bot 团队技能定义；项目只在本表声明 `<PCE 强制点>`、项目审计方法所在位置与 verify 命令，不复制技能正文。

## 5. 事实源与硬约束

- 事实源：本 `AGENTS.md`、项目规格/设计文档、CI 与代码；bot 记忆不是项目事实源。
- 写入边界：`<allowed-write-scopes>`；范围外文件先获授权。
- 分支/提交/PR 规则：`<branch-commit-pr-rules>`。
- 秘密与个人路径：不写入仓库、日志或证据。
- owner 门禁只有三处：需求出口、架构出口、阻断项豁免；其余自动执行，agent 不得代批。
