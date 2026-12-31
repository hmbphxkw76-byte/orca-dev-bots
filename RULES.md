# 首要规则（P0）入口

> 规则本体与单一事实源：[`shared/rules/TEAM-RULES.md`](shared/rules/TEAM-RULES.md)

通用方法（怎么规划/改码/评审/验证/收口）由 bot 团队已装技能统一承载；项目仓库只放产品能力/领域技能、可执行门禁（verify 命令+CI）、领域规则（AGENTS.md）、项目专属审计方法与验收证据、唤醒词表；项目内不重复建设通用技能；bot 通用技能不内联项目名/项目路径，项目差异通过 AGENTS.md 参数注入；通用缺口上收 orca-dev-bots，项目不依赖本仓。

- 规则详情（边界/判定清单/反模式）：[`docs/SKILL-BOUNDARY.md`](docs/SKILL-BOUNDARY.md)
- 项目接入模板：[`docs/templates/PROJECT-AGENTS-TEMPLATE.md`](docs/templates/PROJECT-AGENTS-TEMPLATE.md)
- 新项目启动与技能沉淀：[`docs/NEW-PROJECT-BOOTSTRAP.md`](docs/NEW-PROJECT-BOOTSTRAP.md)
- 本仓守卫：`.\scripts\check-team-rules.ps1` + `.\scripts\validate-skills.ps1`
- 安装即生效：`install.ps1` 把 managed block 写到实例 `SOUL.md` 最顶部，并把 `shared/rules/TEAM-RULES.md` 复制为 `<botHome>/TEAM-RULES.md`
