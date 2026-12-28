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

## 新增本地技能

1. 在 `shared/skills/local/<group>/<name>/` 下创建技能目录，包含 `SKILL.md`。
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
4. 在需要的 bot `skills.yaml` 中写 `local/<name>`，然后运行 `.\scripts\validate-skills.ps1`。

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
