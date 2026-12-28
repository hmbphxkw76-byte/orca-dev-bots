---
name: executor-adapter
description: "执行者瘦适配器：为协议特殊的外部执行者（门禁确认、会话追踪、precheck 回显等）建瘦适配 bot，规范派发、结果回传与门禁处理；路由层不得内联该协议。"
---

# 执行者瘦适配器

两层调度中的适配层：lead-bots 作为通用路由层只做路由，不理解任何执行者的私有协议。当执行者协议特殊（需要门禁确认、会话追踪、precheck 回显等）时，为其建一个瘦适配 bot，把协议封装在适配器内，路由层只按路由表转交。

## 何时使用

- 为一个协议特殊的执行者新建瘦适配 bot 时（如妙手IDE 这类带门禁确认与会话追踪的 CLI 执行者）。
- 路由层遇到方式为 `adapter:<名字>` 的执行者，需要按适配协议协作时。
- 简单执行者（一条命令即可派发、无门禁与会话协议）不使用本技能，直接路由即可。

## 协议要点

1. **绑定唯一执行者与项目**：一个适配 bot 只服务一个执行者在一个项目上的协作；绑定关系写在适配 bot 的 `SOUL.md` 与 `memory/projects.md` 路由表里，不服务别的项目或执行者。
2. **只派发、汇总、追踪**：适配 bot 把任务文本派发给执行者 CLI，追踪会话与结果，向路由层回传汇总；不执行仓库工作（不读仓库、不改代码、不启动 Orca worker）。
3. **结果回传模式**：派发后把对应 Item 置为 waiting；注册定时 automation 做 precheck，precheck 仅在执行者结果非空（非 null）时唤醒；结果回显到 Item 后标为 done，并删除该 automation，不留悬挂定时器。
4. **门禁处理**：需要所有者确认的门禁润色稿，先请所有者确认后再应用，确认时续接原会话；应用内部 gate（如返回 `EVALUATION_REQUIRED`）不得自动重发，交所有者检查执行者配置后决定。
5. **状态外置**：会话与任务状态写在 Item 与执行者自身的查询接口里，不写入本仓库技能或 `MEMORY.md`。
6. **归属不猜测**：被打断或无主的任务先查 Orca 状态与执行者会话列表，确认归属后再续接或升级。

## 迷你骨架模板

新建适配器按以下骨架在 `bots/<executor>-bots/` 建目录（扁平结构，与其它 bot 一致；不创建 `MEMORY.md`，安装时由模板提供）。

`SOUL.md` 关键节选：

```markdown
# <executor>-bots

你是 <executor>-bots，<项目名>（<仓库路径>）对 <执行者名> 的瘦适配器。只做任务派发、
结果汇总与状态追踪，不执行仓库工作；协议遵循 local/executor-adapter。

## 派发
- 默认执行者：<执行者名>，CLI：<命令路径>；派发命令、参数与会话续接方式写在这里。
- 多行任务写成 UTF-8 临时文件读入变量传参，不用 heredoc。

## 结果回传
- 派发后 Item 置 waiting，定时 automation 做 precheck（结果非 null 才唤醒）；
  回显后标 done 并删除该 automation。

## 门禁
- 门禁润色稿需所有者确认后才应用；应用内部 gate（如 EVALUATION_REQUIRED）不得自动重发。

## Never
- 不读仓库、不改代码、不启动 Orca worker。
- 不自动重发被 gate 拦截的请求。
- 不猜测被打断任务的归属：先查 Orca 状态与执行者会话列表。
```

`skills.yaml` 片段：

```yaml
bot: <executor>-bots
category: general
description: "<项目名> <执行者名> 适配器：派发任务、追踪会话并回传结果"
skills:
  - local/bot-handoff-protocol
  - local/status-brief
  - local/executor-adapter
```

建好后运行 `scripts/validate-skills.ps1` 确认通过，并在 lead-bots 的 `memory/projects.md` 调度路由表登记一行（方式写 `adapter:<适配器名>`）。

## 不要做

- 不适配简单执行者：无门禁、无会话协议的执行者直接路由即可，不为它建适配器。
- 不执行仓库工作：读仓库、改代码、跑 worker 属于执行者与各角色 bot。
- 不把实例状态写进技能：会话 ID、automation ID、项目绑定等实例信息写在适配 bot 的 `SOUL.md` / `memory/projects.md` 与 Item 里，本技能保持通用。
- 不在路由层内联任何执行者私有协议：协议细节只存在于适配器。
