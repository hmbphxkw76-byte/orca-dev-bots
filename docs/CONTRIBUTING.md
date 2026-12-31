# 贡献指南

## 新增 bot

1. 选择位置：
   - 通用 / 治理 bot：`bots/<bot-name>/`
   - 领域 bot：`domains/<domain>/bots/<bot-name>/`
2. 参考 `bots/_template/` 创建：
   - `SOUL.md`：一句话 purpose、`## How I work`、`## Never`、技能组合说明
   - `MEMORY.md`：仅记录带日期的事实
   - `memory/projects.md`：项目索引表（项目 | 路径 | 治理文件 | 执行器 | 备注）
   - `skills.yaml`：`bot`、`category`、`skills`
3. 在 `skills.yaml` 中用 `<source>/<name>` 引用技能：
   - `mattpocock/<name>`：上游 vendored
   - `pstack/<name>`：上游 vendored
   - `local/<name>`：本仓本地技能
4. 同步更新 `docs/SKILL-MAP.md`（如涉及技能映射）。
5. 运行 `.\scripts\validate-skills.ps1` 确认通过。

## 新增适配器 bot

为协议特殊的执行者（门禁确认、会话追踪、precheck 回显等）新建瘦适配 bot 时，按 `shared/skills/local/common/executor-adapter/` 技能中的迷你骨架模板执行：

1. 按骨架模板建目录：在 `bots/<executor>-bots/` 创建 `SOUL.md`、`skills.yaml`、`memory/projects.md`（扁平结构，不创建 `MEMORY.md`，安装时由模板提供）；协议细节只写在适配器内。
2. 运行 `.\scripts\validate-skills.ps1` 确认技能引用与 frontmatter 通过。
3. 在 lead-bots 的 `memory/projects.md` 调度路由表注册一行：项目 / 仓库路径 / 执行者 / 方式 `adapter:<适配器名>`。

简单执行者不需要适配器，直接路由即可；路由层（lead-bots）不得内联任何适配器协议。

## 接项目入流水线

把一个项目接入 `docs/WORKFLOW.md` 的开发流程流水线，三步：

1. 在 lead-bots 的家目录 `memory/projects.md` 填调度路由行：项目 / 仓库路径 / 执行者 / 方式（`direct` 或 `adapter:<适配器名>`）。
2. 确认该项目 `AGENTS.md` 判据存在（事实源、写入范围与验收口径）。
3. 从需求阶段启动，过 owner 确认门后再进入后续阶段。

## 新增本地技能

先按 `docs/SKILL-BOUNDARY.md` 判定：跨项目通用的方法论才进 `shared/skills/local/`；项目专属领域能力/门禁/规则留在项目仓库。

先过 `shared/skills/local/governance/skill-admission/SKILL.md`（引用名 `local/skill-admission`）的准入检查单：判定扩展分级（新增技能 / 新增配置入口 / 新增映射条目 / schema 变更）、命名与落位预检、登记三件、防技能通胀门槛（低频场景不预建技能，先检查既有技能能否承载）与 append-only 变更记录节；脚本类改动另需 `--help` 可运行、非法参数非零退出并附自测命令。

1. 在 `shared/skills/local/<group>/<name>/` 下创建技能目录，包含 `SKILL.md`（目录必须带 `SKILL.md`，且被至少一个 bot 的 `skills.yaml` 引用；仅按需创建的适配器技能如 `executor-adapter` 例外）。
2. `SKILL.md` 开头必须有 YAML frontmatter，至少包含 `name:` 与 `description:`：

   ```markdown
   ---
   name: my-skill
   description: 一句话说明技能用途与触发场景。
   ---

   # My Skill
   ...
   ```

3. 附属文件（`references/`、`agents/`、`scripts/` 等）与技能目录一起保存。
4. 在需要的 bot `skills.yaml` 中写 `local/<name>`；被多个 bot 引用时在 `docs/SKILL-MAP.md` 与 `docs/skill-owners.json` 标注唯一 owner（其余 bot 只引用同一 ref，不写变体）；同步更新 `docs/SKILL-MAP.md` 的技能计数与分组。
5. 运行 `.\scripts\validate-skills.ps1`（校验引用、frontmatter、SOUL 技能提及、本地技能目录、技能 `scripts/` 脚本的 UTF-8 可读性与无盘符绝对路径硬编码、以及重复技能 owner 报告）。

## 更新上游技能

`shared/skills/upstream/` 下的文件是上游仓库的原样 vendoring，**不要直接手改 vendored 上游文件**。
需要跟随上游更新时：

```powershell
# 先预览差异
.\scripts\sync-upstream.ps1 -Pack all -DryRun

# 同步指定上游（mattpocock / pstack / all）
.\scripts\sync-upstream.ps1 -Pack mattpocock
```

脚本会从 `upstream.lock.json` 中的 repo 拉取上游、按文件哈希对比白名单技能目录、复制更新并更新
lock 的 `commit` 与 `generatedAt`，不会把本地副本的改动覆盖回上游。同步后：

1. 检查 `shared/skills/upstream/` 的差异，以及 `THIRD-PARTY-NOTICES.md` 中的 commit 与版权信息是否需要同步更新。
2. 检查上游技能是否仍包含 `name:` / `description:` frontmatter。
3. 运行 `.\scripts\validate-skills.ps1`。
4. 人工 commit 并说明同步的上游 commit。

若同步时某白名单技能在上游已不存在（脚本会提示并保留现有副本），请在 `upstream.lock.json` 的
`fallbackUsed` 中记录，并在 `THIRD-PARTY-NOTICES.md` 说明来源。

## 同名覆盖规则

- 本地技能名不得与上游技能重名，避免安装时 `<botHome>\skills\<name>\` 被覆盖或产生歧义。
- 如确实需要修改某个上游技能的行为，**优先在 `shared/skills/local/` 新建本地技能（使用不同名字）覆盖/补充**，
  例如 `local/<name>-override` 或直接编写新技能，并在 bot 的 `skills.yaml` 中引用本地版本。
- 如因上游缺陷必须偏离上游或无法用本地技能替代，请在 `docs/` 或 PR 说明中写明原因、
  上游 commit 与后续跟进方式；不要静默手改 vendored 文件，否则下次 `sync-upstream.ps1` 会覆盖改动。

## vendored 兼容性补丁

极少数情况下，vendored 上游文件存在会导致运行时故障的缺陷，允许做**最小兼容性补丁**并在此登记：

| 日期 | 文件 | 补丁内容 | 原因 |
|---|---|---|---|
| 2026-12-28 | `shared/skills/upstream/mattpocock/pr/SKILL.md` | 将嵌套的 `metadata.credits` 对象拍平为 `metadata.credits.skill` 等平面字符串键值（`name:` / `description:` 未动） | opencode2 要求 frontmatter `metadata` 为 string→string 平面映射，嵌套对象会导致整个技能被**静默跳过**（frontmatter 校验失败），dev-bots 引用的 `pr` 会不可用 |
| 2026-12-28 | `shared/skills/upstream/pstack/env-setup/SKILL.md`、`shared/skills/upstream/pstack/skill-creator/` | 执行者中立化改写（移除绑定特定执行者运行环境的路径与表述），来源为本机 fallback（见 `upstream.lock.json` 的 `fallbackUsed`） | 上游仓库对应技能已不存在，fallback 副本含特定执行者的路径假设，在 Orca bot 环境下会造成"新建技能落错位置"等问题 |

注意：`scripts/sync-upstream.ps1` 按文件哈希对比，下次同步 mattpocock / pstack 时上述补丁会被上游内容覆盖，**需要重新应用**。
