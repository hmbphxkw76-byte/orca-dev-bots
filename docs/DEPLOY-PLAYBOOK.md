# 部署与解耦实践手册（DEPLOY-PLAYBOOK）

> **首要规则（P0 · 技能分层）**：通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。规则本体：`shared/rules/TEAM-RULES.md`；规则详情：`docs/SKILL-BOUNDARY.md`；项目接入：`docs/templates/PROJECT-AGENTS-TEMPLATE.md`。`install.ps1` 装完即写入该规则（SOUL 最顶部 managed block + bot home `TEAM-RULES.md`）。

从零把 orca-dev-bots 的 bot 骨架部署到 Orca，并用瘦适配器把外部执行者（如妙手 IDE）接入流水线，实现规划层与执行层完全解耦。本文来自 2026-12 的一次完整实战（1.planning → 3.plan 迁移 + 2.dev 对齐 + 四阶段 bot 组建 + tech-context-digest 解耦验证），所有命令可直接复制。

> 命名约定：文中带数字的 bot 名（3.plan、2.dev、8-paw…）是那次部署自取的**实例名**，编号只是部署顺序，**不是流水线阶段号**（阶段表见 `docs/WORKFLOW.md`）。可复用段落一律用占位符 `<规划bot>`/`<适配器bot>`/`<执行bot>`；快照与证据段（§5、§8.2）保留实名。

## 0. 总览：三层架构

```text
规划/路由层   <规划bot>（opencode2）    澄清→spec→拆解→派发→验收→台账；不碰代码
适配层（可选）<适配器bot> 瘦适配器      只派发/追踪/回传；协议封装在适配器内
执行层       外部 IDE / <执行bot>      完全独立执行；与规划层唯一耦合点 = 交接单文本
```

原则（来自 `executor-adapter` 技能）：

- 简单执行者（Orca agent 注册表内的 CLI）→ 直接 `worker-start --agent <id>`，不建适配器。
- 协议特殊的外部执行者（不在 `orca agent installed` 清单内、有门禁/会话协议）→ 建瘦适配 bot，一层只绑一个执行者 + 一个项目。
- 换执行者只改适配器 SOUL 绑定段 + 路由表一行；规划层技能、交接协议、验收标准全部复用。

## 1. 前置清单

- Windows PowerShell 5.1+，`orca` 在 PATH
- 本仓库已 clone（下文 `<repo>` 即仓库根）
- 目标执行者 CLI 可用（例：妙手 `paw --version`）
- 需要的外部门禁开关已落位（例：妙手 `~/.meituan-catpaw/paw.json` = `{"evaluation": true}`，见其逆向文档）

## 2. 部署一个规划/角色 bot（标准流程）

以规划 bot 为例（目标名 `<规划bot>`，自取名，编号非阶段号；或与 repo 骨架同名 `dev-bots`）：

```powershell
# 1) 提卡（owner 在聊天里按 Create bot 后才真正创建；bot.json 由 Orca 写入）
orca bot create --offer --name <规划bot> --purpose '<一句话>' --does '<做什么>' --reports '<向谁汇报什么>' --agent opencode2 --json

# 2) owner 接受后，家目录 ~/.orca/bots/<规划bot> 生成；安装技能
#    首选 repo 脚本（骨架同名时）：
cd <repo>
.\install.ps1 -Bot dev-bots
#    自定义名（骨架名 ≠ 家目录名）时，按 skills.yaml 手动复制：
$repo='D:\文档\GitHub\orca-dev-bots'; $dst="$env:USERPROFILE\.orca\bots\<规划bot>\skills"
foreach ($ref in @('mattpocock/to-spec','local/bot-handoff-protocol')) {   # ← 换成该 bot 的清单
  $s,$n = $ref.Split('/')
  $src = if ($s -eq 'local') { Get-ChildItem "$repo\shared\skills\local" -Recurse -Directory |
          Where-Object { $_.Name -eq $n -and (Test-Path "$($_.FullName)\SKILL.md") } | Select-Object -First 1 -ExpandProperty FullName }
          else { "$repo\shared\skills\upstream\$s\$n" }
  if (Test-Path "$dst\$n") { Remove-Item "$dst\$n" -Recurse -Force }
  Copy-Item $src "$dst\$n" -Recurse -Force
  Set-Content "$dst\$n\.installed-from" -Value $ref -Encoding utf8   # ← 来源标记，Prune 依赖它
}
```

铁律：

- **每个技能目录必须写 `.installed-from`**（内容 = `source/name`），否则 `-Prune` 会把它当外来物跳过。
- **SOUL.md 写全量版**：不要手写精简版。骨架 `bots/<name>/SOUL.md` 已含职责/技能路由/证据标准/兜底规则/Never，复制后只做两处适配：bot 名与实例名（骨架名 → 实例名，如 product-bots → `<规划bot>`）、Orca 协作模式段落（仓库改动由 worker 执行）。SOUL 里同时写明禁改 `.claude/skills`、`.agents/skills`（Orca 会替换家目录文件）。
- **首要规则装完即生效**：`install.ps1` 安装/升级时把 `shared/rules/TEAM-RULES.md` 的 managed block 幂等写到已装 bot `SOUL.md` 标题行后最顶部（保留实例其它内容），并把规则本体复制到 bot home 根目录 `TEAM-RULES.md`；不覆盖 `MEMORY.md`/`memory/projects.md`（除非 `-Force`），不碰 Orca 托管文件。输出会提示“已写入首要规则”。
- **MEMORY.md 只放事实**：技能来源、迁移记录、姊妹 bot 列表；状态一律进 Items（`bot-handoff-protocol` 明令禁止把状态写进 MEMORY.md）。
- **memory/projects.md = 实例映射表**：阶段骨架 ↔ 实际 bot 的映射 + 项目路由表（列：项目/仓库路径/执行者/方式 `direct` 或 `adapter:<名>`）。

## 3. 规划层与执行层解耦（外部 IDE 执行者）

以妙手 IDE（CatPaw，CLI `paw`）为例：

```powershell
# 1) 确认独立性：执行者不在 Orca agent 注册表内 = 天然解耦
orca agent installed          # 只有 opencode2 → paw 走适配器，不走 worker-start

# 2) 建瘦适配器 bot（卡片段与 executor-adapter 迷你骨架一致）
orca bot create --offer --name <适配器bot> --purpose '<项目> 对 <执行者> 的瘦适配器：只做任务派发、会话追踪与结果回传，不执行仓库工作' --agent opencode2 --json

# 3) owner 接受后装 3 技能 + 写 SOUL 绑定
.\install.ps1 -Bot <适配器bot>   # skills.yaml: bot-handoff-protocol / status-brief / executor-adapter
```

适配器 SOUL 必含四段（模板见 `executor-adapter` 技能的迷你骨架）：

1. **派发**：`paw channel-send --session-id <id> --text-file <交接单.md>`；多行任务写 UTF-8 临时文件传参，不用 heredoc。
2. **追踪**：`paw session list`（状态/projectPath/isCurrent）、`paw query` 取结果。
3. **状态外置**：派发后 Item 置 waiting → 定时 automation 做 precheck（执行者结果非 null 才唤醒）→ 回显后标 done 并**删除 automation**，不留悬挂定时器。
4. **门禁**：需 owner 确认的先请示再续接原会话；内部 gate（特定错误码）不得自动重发。

路由表登记一行（列：项目/仓库路径/执行者/方式）：`| <项目名> | <仓库绝对路径> | <适配器bot> → <执行者> | adapter:<适配器bot> |`（本环境实例见各 bot 家目录 `memory/projects.md`）

端到端验证闭环（done 定义）：一次任务走完 `<规划bot> 交接单 → <适配器bot> 派发 → 执行者独立执行 → 结果回传 → <规划bot> 按验收标准闭环`。

## 4. 对齐审计清单（改 repo 或部署后跑一遍）

```powershell
# repo 侧：引用、frontmatter、lock、技能 scripts/ 全量校验（PASS 才算过）
.\scripts\validate-skills.ps1
# skills.yaml ↔ docs/SKILL-MAP.md 逐行比对（改清单时两者必须同步）
# 部署侧：
#  ① 每个流水线阶段都有对应 bot，且技能数 = 骨架 skills.yaml 条数（mattpocock/pstack/local 分类核对）
#  ② 每个技能目录有 .installed-from
#  ③ SOUL 为全量版（含证据标准、兜底规则、Never 全集）
#  ④ MEMORY.md 无工作状态；memory/projects.md 路由表与实际 bot 一致
#  ⑤ 交接契约措辞三处一致：docs/WORKFLOW.md、各 bot SOUL.md、bot-handoff-protocol SKILL.md
```

已踩过的坑（复用时直接绕开）：

- WORKFLOW.md 的"五要素"与 handoff 协议 8 节格式措辞不一致 → 统一按协议措辞（本仓已修）。
- 初版 SOUL 写"owner 允许前只读不改"会与 dev 角色冲突 → 用骨架版授权规则。
- `orca bot create` 的 `--name` 会与现有 bot 补全/家目录冲突 → 先 `orca bot list` + `ls ~/.orca/bots` 再定名。
- 技能引用短名（pstack principle-*）在 SOUL 里要用全名并写兜底规则。
- 会话瞬时状态会误报：IM 桥心跳超时曾把已 completed 的会话标成 error → 验收以最终消息、执行者完成事件与目标仓库 git status 为准，不信单次轮询状态。
- 执行者首轮失败不判死：妙手首轮报"沙盒权限不足"即止，第二轮自行恢复并完成 → 交接单里一次失败不算终态，重试仍失败才升级。
- 交接单必须自带项目上下文：写死仓库绝对路径 + 只读/写入边界声明（频道会话默认工作区不是目标仓库）。

## 5. 一次完成的部署（本例快照）

| 层 | 实例 | 技能数 | 状态 |
|---|---|---|---|
| 规划/路由（阶段1-2+lead+台账） | 3-plan | 39 | 就绪 |
| 实现（阶段3） | 2-dev | 13 | 就绪 |
| 评审/安全/测试/发布（阶段4-6） | 4-review/5-security/6-qa/7-devops | 9/10/9/9 | 就绪 |
| 妙手适配器 | 8-paw | 3 | 就绪 |
| 妙手 IDE（执行层） | paw（独立于 Orca agent 体系） | 93（含协作协议 bot-handoff-protocol） | **端到端已验证**：交接单经微信频道派发→妙手只读核验→回传验收通过（八阶段核对一致、只读边界遵守、--verify 7/7） |

回填本表即可复用为下一个项目的部署记录。

## 6. 各 bot 安装方法与技能矩阵（Orca 侧）

三种安装方式（repo 根目录执行）：

```powershell
# A. 骨架同名安装（SOUL/MEMORY/skills 一步到位；不覆盖已有记忆）
.\install.ps1 -Bot dev-bots
# B. 自定义家目录名（骨架名 ≠ bot 名）：先 orca bot create --offer --name <规划bot> ...，再按 §2 手动复制并写 .installed-from
# C. 单技能增装 / 对齐清理
.\install.ps1 -Bot dev-bots -Skill pstack/how        # 增装一个
.\install.ps1 -Bot dev-bots -Prune                    # 按 skills.yaml 清单对齐，删除多余带标记目录
```

24 个骨架的技能矩阵（M=mattpocock，P=pstack，L=local；清单以各自 `skills.yaml` 为准，本表用于选型速查）：

| 骨架 | 角色 | M | P | L | 合计 | 典型独有技能 |
|---|---|---|---|---|---|---|
| lead-bots | 技术负责人/路由层 | 9 | 3 | 4 | 16 | chief-of-staff, handoff, swarm, status-brief, governance-close-loop, autonomous-dispatch |
| product-bots | 产品经理 | 9 | 2 | 1 | 12 | to-tickets, to-questionnaire, triage, reframe, sharpen |
| architect-bots | 系统架构师 | 9 | 7 | 1 | 17 | codebase-design, architect, arena, how/why/interrogate |
| dev-bots | 开发工程师 | 7 | 5 | 1 | 13 | tdd, implement(-spec), diagnosing-bugs, pr, typescript-best-practices |
| review-bots | 代码评审官 | 2 | 5 | 2 | 9 | code-review, blast-radius, unslop, review-report |
| security-bots | 安全工程师 | 2 | 5 | 3 | 10 | threat-modeling, security-checklist |
| qa-bots | 测试工程师 | 2 | 5 | 2 | 9 | benchmark-checklist, create/maintain-verification-skill, triage |
| devops-bots | DevOps | 3 | 3 | 4 | 10 | env-setup, release-readiness, ci-failure-triage, git-closeout, async-campaign-ops |
| debug-bots | 排障工程师 | 2 | 9 | 1 | 12 | diagnosing-bugs, why/how/figure-it-out |
| research-bots | 研究员 | 2 | 7 | 1 | 10 | research-brief, prototype, figure-it-out |
| maintain-bots | 维护工程师 | 5 | 3 | 2 | 10 | tech-debt-audit, dependency-upgrade, principle-subtract-before-you-add |
| docs-bots | 技术写作 | 2 | 2 | 2 | 6 | technical-writing, docs-sync, api-doc-style |
| uiux-bots | UI/UX 设计 | 3 | 1 | 3 | 7 | ux-review, a11y-checklist, design-system |
| data-bots | 数据工程师 | 2 | 2 | 2 | 6 | data-modeling, sql-migration-review |
| ai-bots | AI/LLM 工程 | 3 | 1 | 4 | 8 | prompt-eval, rag-quality-review, llm-cost-review |
| workflow-bots | 流程/台账审计 | 5 | 2 | 4 | 11 | workflow-ledger, ops-improvement-loop, status-brief |
| alignment-bots | 架构-实现对齐 | 4 | 4 | 4 | 12 | alignment-traceability, drift-register, acceptance-evidence-check |
| steward-bots | SSOT/变更治理 | 5 | 3 | 5 | 13 | ssot-governance, change-control-gate, version-anchor-sync, skill-admission |
| authorization-bots | 授权/红线 | 2 | 3 | 6 | 11 | scope-authorization, opsec-budget, kill-switch, roe-authoring |
| engagement-bots | 红队战役编排 | 6 | 5 | 7 | 18 | engagement-planning, payload-registry |
| payload-bots | 红队载荷管理 | 2 | 5 | 2 | 9 | skill-creator, payload-registry |
| evidence-bots | 红队证据审计 | 2 | 3 | 4 | 9 | evidence-chain-audit, proof-card, report-gate |
| eval-bots | 红队评测基线 | 2 | 4 | 2 | 8 | benchmark-management, metric-definition |
| framework-bots | 威胁框架映射 | 1 | 0 | 4 | 5 | framework-mapping, coverage-declaration |

选型口诀：**按阶段取角色，按角色取清单**；同一骨架装到自定义名 bot 时，技能清单原样复制，实例差异只进 SOUL/MEMORY/projects.md。

## 7. 执行层接入：通用模式（规划层 → 适配层 → 频道桥 → 执行层）

四层解耦、执行者无关——换任何 IDE/CLI 只动适配层的绑定段，其余全部复用：

```text
规划层    <规划bot>（Orca bot）      只产出交接单与验收标准，不知道执行者是谁
适配层    <适配器bot> 等瘦适配 bot    唯一知道执行者 CLI 的层：派发/追踪/回传/门禁
频道桥    IM 频道（微信/飞书/钉钉）  双向通道：出站投递交接单 + IM 用户消息触发执行
执行层    任意 IDE/CLI agent        只需满足下方「执行者契约」
```

**执行者契约**（满足即可接入，与具体产品无关）：

1. 有 CLI：能列出会话、能接收文本任务、能查询会话状态与消息。
2. 能读技能目录（SKILL.md 约定）或至少能读交接单文本；协作协议技能（bot-handoff-protocol）可目录复制安装。
3. 会读目标仓库的 `AGENTS.md` 等项目约束文件。
4. 能按指定工作区/项目路径运行（或频道会话可绑定项目）。
5. 有门禁/评测类本地开关时，配置方法写入适配器 SOUL（妙手例：`~/.meituan-catpaw/paw.json`）。

分工原则：**Orca 侧装技能 = 让 bot 会规划、路由、验收；执行侧装技能 = 让执行者会执行、留证、按交接单回传。** repo 是两侧技能的单一事实源。

以下 7.1–7.5 以妙手（paw CLI）为已验证实例；7.6 是实弹验证得出的频道桥接通用机制；7.7 是移植到其他 IDE 的步骤。

### 7.1 现状核对

```powershell
paw skills list        # 本机 93 个：含 orca-dev-bots vendored 的全部上游技能 + builtin（docx/pdf/pptx/xlsx/skill-creator）
```

上游技能（mattpocock/pstack）两侧天然同名同源——**同一技能两侧各有用途**：Orca 侧用于写验收标准与复核，IDE 侧用于执行方法。更新路径：改 repo → `validate-skills.ps1` → Orca 侧重装（§6 方式 A/C）→ IDE 侧重新复制同名目录。

### 7.2 必装：协作协议技能

```powershell
# 市场外本地技能：目录复制即安装（user 作用域会被扫描）
Copy-Item 'D:\文档\GitHub\orca-dev-bots\shared\skills\local\common\bot-handoff-protocol' `
  'C:\Users\<用户名>\.meituan-catpaw\<uid>\skills\bot-handoff-protocol' -Recurse -Force
paw skills list        # 确认出现且 enabled（本例 count 92→93）
```

`bot-handoff-protocol` 是两侧的共同语言：执行者收到交接单就按协议 8 节格式回传，规划层验收时逐节核对。

### 7.3 按任务类型启用的角色技能（IDE 侧）

| 派发任务类型 | 建议启用（均已内置，只需确认 enabled） |
|---|---|
| 按规格实现 | implement-spec, tdd, implement, typescript-best-practices, correct |
| 缺陷修复 | diagnosing-bugs, why, how, figure-it-out, principle-fix-root-causes |
| 自查/提交前 | principle-prove-it-works, show-me-your-work |
| 架构改动 | codebase-design, domain-modeling, principle-boundary-discipline |

### 7.4 不要装进 IDE 的技能

Orca 协调层专属：chief-of-staff、swarm、to-tickets、triage、wayfinder、retro、status-brief、reflect、全部 local/governance（workflow-ledger、approval-gate、kill-switch…）——这些的"执行者"是 Orca bot，装进 IDE 只会造成执行者越权协调。`local/ops`、`local/review` 等 repo 自写技能同理按需判断：若 IDE 只执行不审计，不装。

### 7.5 项目级约束

执行层对目标仓库的硬约束走仓库自带文件（如 tech-context-digest 的 `AGENTS.md`：task 分支 + PR、不直推 main、`repo_sync.py` 提交网关），IDE 会原生读取；不要把项目规则复制进技能——技能保持通用，项目约束留在项目里。

### 7.6 频道桥接机制（通用，来自实弹验证）

- **空会话不注册**：执行者 CLI 的会话列表通常只收录有过消息的会话；频道会话需 IM 侧第一条真实消息才进入注册表、可被寻址。
- **默认工作区必须存在**：频道会话默认绑定执行者的默认工作区目录，目录缺失会在任务启动时报 ENOENT（妙手表现为 working directory unavailable）。接入后先确认目录存在，或在会话设置改绑目标仓库。
- **出站 ≠ 任务注入**：`channel-send` 类命令是「机器人 → IM」的投递通道，回执成功（accepted）只代表消息送达用户，不代表执行者开始工作。**任务注入的唯一入口是 IM 侧用户消息**——交接单送达后需用户转发/回发给机器人，才触发 agent 轮次。
- **回传自动**：执行轮次的文本回复自动送回 IM 频道；适配层用会话/消息查询接口追踪状态（idle/running/success）并取结果。
- **项目绑定**：频道会话默认工作区未必是目标仓库——交接单内写死仓库绝对路径与只读/写入边界，让执行者自带项目上下文，适配层不做仓库假设。

### 7.7 移植到其他 IDE 的步骤

1. 对照「执行者契约」核验新 IDE 的 CLI 能力（会话列表 / 收任务 / 查状态与消息）。
2. 复制任一已验证适配器的 SOUL 绑定段（本例 8-paw），替换三处绑定：CLI 命令名、会话寻址方式、门禁/评测开关配置。
3. 把协作协议技能（bot-handoff-protocol；必要时 status-brief）目录复制进新 IDE 的技能目录。
4. 路由表（memory/projects.md）把该项目行的方式从 `adapter:<旧适配器>` 改为新适配器名。
5. 按 §7.6 检查单走一遍频道桥接（首条消息注册 → 工作区存在 → 转发触发执行 → 回传可达）。
6. 规划层零改动：交接单格式、验收标准、台账记录全部原样复用。

## 8. 新环境从零复用清单

新机器/新项目按序走完即得到与本例等价的部署（每步引用前文章节）。新项目的完整起步与技能沉淀流程见 [`NEW-PROJECT-BOOTSTRAP.md`](NEW-PROJECT-BOOTSTRAP.md)，项目接入片段见 [`templates/PROJECT-AGENTS-TEMPLATE.md`](templates/PROJECT-AGENTS-TEMPLATE.md)：

1. **装 repo**：clone orca-dev-bots，跑 `.\scripts\validate-skills.ps1` 确认 PASS（§1）。
2. **建规划 bot**：`orca bot create --offer --name <规划bot> ...` → 接受后装 lead+product+architect 技能并写全量 SOUL（§2、§6 选型）。
3. **建执行 bot（骨架同名的角色）**：`.\install.ps1 -Bot dev-bots` 等，逐阶段补齐六阶段 bot（§6）。
4. **写实例映射**：`memory/projects.md` 登记阶段骨架 ↔ 实际 bot + 项目路由表（方式 `direct` 或 `adapter:<名>`）（§2）。
5. **接执行层 IDE**：对照执行者契约核验 CLI；建瘦适配 bot 装 3 协议技能；写绑定段（§7）。
6. **通频道桥**：IM 接入 → 首条消息注册会话 → 确认默认工作区存在 → 交接单带绝对路径与边界（§7.6）。
7. **跑端到端实弹**：按 §8.1 验收清单闭环第一单（只读核验类任务最适合首单）。
8. **登记台账**：部署快照表（§5）回填实际实例与技能数，作为该项目基线。

### 8.1 端到端实弹验收清单（首单标准）

首单选**只读核验**类任务（零风险、可全自动化验收），按以下清单逐项核对后视为接入成功：

- [ ] 派发：交接单出站投递回执成功（accepted）
- [ ] 注入：IM 侧消息进入执行者会话（messageCount 增长、status running）
- [ ] 执行：会话完成（完成事件/completed，而非瞬时轮询状态，见 §4 坑）
- [ ] 回传：最终报告送达 IM 频道且可取回（查询接口读到最终 assistant 消息）
- [ ] 验收 A：任务要求的结构核对逐项通过（本例：八阶段顺序三方核对 order_match=True、P1–P7 读写闭合）
- [ ] 验收 B：只读边界遵守（目标仓库 `git status` 与派发前完全一致）
- [ ] 加分项：执行者主动加验（本例妙手自跑 `--verify --with-rehearsal` 7/7，EXIT_CODE=0）
- [ ] 台账：交接单 → 执行 → 验收全程记入 Orca Item（状态外置，不写 MEMORY.md）

### 8.2 本例验证记录（证据快照）

- 交接单：只读核验 tech-context-digest 流水线（八阶段+读写映射），经 8-paw 走微信频道派发
- 执行：妙手会话 67 条消息 2 轮（首轮"权限不足"即止，二轮自行恢复），耗时约 316s，~11.6 万 token
- 验收：八阶段 order_match=True；P1–P7 读写闭合表齐备；`git status` 零改动；妙手自跑 --verify 7/7
- 证据可复现：`paw query messages -c <sessionId>` 取最终报告；Orca Item #12 全程留痕

## 9. 个人轻量 Git 机制（数据完整 + 冲突自动解决，零流程开销）

适用：单人所有的 repo（本仓与实战项目均为此模式）。目标：合并/提交/推送零摩擦，数据不可丢，分支冲突能自动消化——不做 PR 强制、排队、网关等重治理。

### 9.1 服务端保护（数据完整底线）

```bash
gh api -X PUT repos/<owner>/<repo>/branches/main/protection --input protection-light.json
```

`protection-light.json` 只保留两条不可破坏规则，其余全空：

```json
{
  "required_status_checks": null,
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null,
  "required_linear_history": false,
  "required_conversation_resolution": false,
  "allow_force_pushes": false,
  "allow_deletions": false
}
```

效果：任何人（含 admin）都不能 force-push 或删 `main`——历史不可篡改；同时直推零阻碍。

### 9.2 本地配置（冲突自动解决）

```bash
git config rerere.enabled true        # 记录冲突解法，重复冲突自动重放
git config rerere.autoUpdate true     # 重放结果自动进暂存区
git config pull.rebase true           # 拉取即 rebase，无多余 merge commit
git config rebase.autoStash true      # 未提交改动自动 stash/recover
git config merge.conflictstyle zdiff3 # 冲突标记带共同祖先，人工裁定更快
git config alias.sync '!git pull --rebase --autostash && git push'
```

### 9.3 日常循环（一条命令）

```bash
git add <files> && git commit -m '<msg>' && git sync
```

冲突处理顺序：rebase 自动重放（rerere）→ 剩余真冲突用 zdiff3 标记手工裁定 → 无法裁定回退用 `git rebase --abort`（改动在 stash/工作区不丢）。

### 9.4 数据完整保险动作

- 大改动 / 批量删除前：`git tag pre-<说明>-<日期>` 或建 `backup/<说明>` 分支。
- 历史核查：`git reflog` + 远端不可篡改（禁 force-push）双保险。
- 个人项目**不需要**：PR 强制、merge queue、分支命名守卫、会话 ID 网关（多 agent 并行场景才值得引入，见 §3 可选协作模式）。

## 10. 项目技能收敛（标准步骤）

目标：按 [`SKILL-BOUNDARY.md`](SKILL-BOUNDARY.md) 把项目从「重复建设通用技能」收敛为「只留领域能力/门禁/规则/项目治理与验收证据」，通用方法统一引用 bot 团队能力。新项目从零接入见 [`NEW-PROJECT-BOOTSTRAP.md`](NEW-PROJECT-BOOTSTRAP.md)。

1. **盘点**：列出项目现有技能目录（`skills/`、`.planning/skills/`、`.agents/skills/` 等）、`AGENTS.md`、门禁脚本与 CI 配置，逐项标出来源、owner、被谁引用。
2. **逐项判定**（对照 SKILL-BOUNDARY §2）：
   - 领域能力 / 可执行门禁 / 项目规则与硬约束 / 项目专属治理审计方法与验收证据 → **留**，补齐 owner 与可执行验证方式。
   - 通用方法论（规划、TDD、评审、验证、提交收口、治理闭环、复盘方法）→ **删并上收 bot 团队**：项目内删除重复副本，改为在 `AGENTS.md` 阶段路由表/唤醒词表引用 bot 团队技能；若项目版本有通用增量，先回写 orca-dev-bots（新 local 技能或更新现有 owner bot），项目不依赖该变更才能运行。
   - 纯提示词“门禁” → 落成项目脚本/CI/verify 命令；不能代码化的降级为规则说明。
3. **写项目接入契约并拷入项目 CI 守卫**：按 [`templates/PROJECT-AGENTS-TEMPLATE.md`](templates/PROJECT-AGENTS-TEMPLATE.md) 在项目 `AGENTS.md` 填齐四块：阶段 → bot/技能路由表、项目门禁命令（含数据完整性硬约束字段）、项目专属技能清单（含 owner）、唤醒词表（必清/必治等映射 + PCE 强制点）。不把 bot 技能复制进项目。把 `docs/templates/ci/check-skill-boundary.ps1` 与 `docs/templates/ci/skill-boundary.yml` 拷入项目 `scripts/` 与 `.github/workflows/`，让项目 CI 守四块契约、禁止通用技能影子副本并核验 verify 命令（初学时去掉 `-RequireVerifyCommand`）。
4. **显式门禁**：确认 L1 pre-commit / L2 CI / L3 发布门禁真实可执行；把项目 `verify` 命令写入 `AGENTS.md`，并保留至少一条真实驱动主流程的验证资产（可参考 `6-qa` 的 `create-verification-skill` 模式）。
5. **验证不破链**：
   - bot 团队侧：`.\scripts\validate-skills.ps1` 通过。
   - 项目侧：项目门禁命令真实通过；走一单验证/只读核验任务，确认阶段路由、唤醒词与门禁均可执行。
   - 实例侧：`.\scripts\doctor-installed.ps1` 无意外偏差（偏差按 §11 记录或回写）。
6. **留收敛记录**：在项目 `AGENTS.md` 或变更说明记录删除/保留清单、owner、门禁命令与日期，便于复盘复核。

收敛检查清单：

- [ ] 项目内无重复打包的通用方法技能（规划/改码/评审/验证/收口/治理闭环）。
- [ ] 项目专属技能均有 owner，且不是 bot 团队技能的分叉变体。
- [ ] 领域能力/门禁/规则/审计方法/验收证据全部保留且可执行或可核验。
- [ ] `AGENTS.md` 四块契约齐全（阶段路由表、门禁命令、项目专属技能清单、唤醒词表）。
- [ ] 门禁是项目可执行命令/CI，不是只有提示词。
- [ ] 未复制 bot 技能进项目；逃生通道如使用已记录来源与冻结说明。

## 11. 实例层增量（规范）

**定义**：模板 = 本仓库 `bots/*/skills.yaml` 与 `docs/SKILL-MAP.md` 的骨架基线；实例 = `~/.orca/bots/<实例名>/skills/` 的实际安装内容；**实例增量** = 实例里有、模板组合（一个或多个骨架并集）里没有的技能（`EXTRA`），以及模板有、实例缺的技能（`MISSING`）或来源标记不一致（`MISMATCH`）。

**现状示例（2026-12-31 对齐基线）**：`3-plan` 实例基线 39 个技能 = 上一版 `lead-bots` + `architect-bots` 并集 27 个 + 已登记实例增量 12 个（`governance-close-loop` 已装）；批次2后模板并集为 28（`lead-bots` 16 + `architect-bots` 17 − 重叠 5），实例尚缺 `autonomous-dispatch`，重装后应为 28 + 12 = 40。`7-devops` 实例基线 9 个（含 `local/git-closeout`）；批次2后 `devops-bots` 模板为 10（新增 `local/async-campaign-ops`），待按 §11.2 重装对齐。`scripts/doctor-installed.ps1` 以实际只读输出为准（不修改任何文件）。

### 11.1 记录规范（实例状态，不进模板）

每个实例在自己的 bot home 中记录增量，不写入模板仓库：

- 在实例 `memory/projects.md` 维护「实例技能增量」表（`install.ps1` 不加 `-Force` 时保留该文件）：

  | 技能 / ref | 类型（组合扩展/项目专属/待回写/待安装） | 原因 | Owner | 记录日期 | 复核/回写条件 |
  |---|---|---|---|---|---|
  | `local/ops-improvement-loop` | 组合扩展 | `3-plan` 需要复盘闭环 | `<实例owner>` | 2026-12-31 | 复核是否已由模板组合覆盖 |
  | `local/governance-close-loop` | 模板新增（已安装） | `3-plan` 已于 2026-12-31 重装对齐（39 个技能）；不再属于待安装 | `<实例owner>` | 2026-12-31 | 后续模板升级时按 §6 重装并复核 |

- `MEMORY.md` 只记带日期的事实（装了什么、从哪来）；任务状态/待办放 Orca Items，不写 `MEMORY.md`。
- 部署快照（§5）记录实例技能数基线；新增/移除增量时同步更新基线与本表。
- `.installed-from` 必须保留且内容准确，否则 `doctor-installed.ps1` 报 `NO_MARKER`/`MISMATCH`，`install.ps1 -Prune` 也无法管理。

### 11.2 回写规范（避免模板与实例漂移）

按增量性质分流，不把实例临时差异直接当模板：

| 增量性质 | 处理 |
|---|---|
| **跨项目通用方法**（多个项目/角色都需要） | 回写 orca-dev-bots：加到对应 owner bot 的 `skills.yaml`（必要时更新 `SOUL.md`、`docs/SKILL-MAP.md`、`docs/skill-owners.json`）→ `validate-skills.ps1` → 安装到实例 → 从实例增量表删行。 |
| **角色组合扩展**（如 `3-plan` = lead + architect + 产品/复盘技能） | 在 `docs/SKILL-MAP.md` 的实例映射表登记为组合扩展（或新增组合模板说明），保留增量表记录；若多项目复用同一组合，评估固化为新模板骨架/组合清单。 |
| **项目专属/临时技能** | 不回写模板；标注项目名与复核日期，优先移入项目仓库（项目专属技能/门禁），实例只保留必要的桥接技能。 |
| **模板新增/升级导致的 `MISSING`/`MISMATCH`** | 按 §6 重装实例（自定义实例名用 `install.ps1 -Bot <骨架> -Instance <实例名>`，如 `-Bot devops-bots -Instance 7-devops`；组合骨架对同一实例依次执行各骨架；无独立模板的瘦适配器用 `install.ps1 -Instance <实例名>` 仅写入首要规则），重跑 `doctor-installed.ps1` 确认 `OK` 或仅剩已记录增量。 |

### 11.3 例行核对

```powershell
# 仓库侧校验（引用/frontmatter/SOUL 技能提及/本地技能/owner 报告）
.\scripts\validate-skills.ps1

# 实例偏差只读报告（默认退出 0；CI 可加 -FailOnDrift）
.\scripts\doctor-installed.ps1
.\scripts\doctor-installed.ps1 -BotsRoot "$env:USERPROFILE\.orca\bots" -FailOnDrift
```

- 每次回写模板或升级实例技能后跑一遍；`EXTRA`/`MISSING`/`MISMATCH` 必须在实例增量表中留痕或当次消除。
- 禁止用复制/手改实例 `skills/` 的方式绕过模板回写；`sync-upstream.ps1` 只同步上游，不改模板 bot 清单。
