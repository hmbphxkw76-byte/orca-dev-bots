# Third-Party Notices

本仓库 `shared/skills/upstream/` 下 vendored 的上游技能来自以下两个公开仓库。
两者均采用 MIT License。仅 vendored `upstream.lock.json` 中白名单列出的技能目录，
未包含上游仓库的其他内容；完整 LICENSE 文本随各 pack 一起保存：

- `shared/skills/upstream/mattpocock/LICENSE`
- `shared/skills/upstream/pstack/LICENSE`

这些目录中的文件均为上游原样拷贝，请勿直接手改；上游更新通过
`scripts/sync-upstream.ps1` 同步，本地定制请放到 `shared/skills/local/`。

## mattpocock/skills

- Repository: https://github.com/mattpocock/skills
- Commit: `a4351dd7ce7ab86cc94a183efb05abaccbae2470`
- License: MIT
- Copyright: Copyright (c) 2026 Matt Pocock
- Vendored path: `shared/skills/upstream/mattpocock/`
- Vendored skills (25): `chief-of-staff`, `code-review`, `codebase-design`, `diagnosing-bugs`,
  `domain-modeling`, `grill-me`, `grill-with-docs`, `grilling`, `handoff`, `implement`,
  `implement-spec`, `improve-codebase-architecture`, `pr`, `prototype`, `research`, `retro`,
  `setup-matt-pocock-skills`, `setup-pre-commit`, `tdd`, `to-questionnaire`, `to-spec`,
  `to-tickets`, `triage`, `wayfinder`, `writing-for-agents`

MIT License

```text
MIT License

Copyright (c) 2026 Matt Pocock

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## backnotprop/pstack

- Repository: https://github.com/backnotprop/pstack
- Commit: `8b6f0a1f7f2bb11009816b76701f03ed5ebb56c7`
- License: MIT
- Copyright: Copyright (c) 2026 Lauren Tan
- Vendored path: `shared/skills/upstream/pstack/`
- Vendored skills (39): `architect`, `arena`, `automate-me`, `benchmark-checklist`,
  `blast-radius`, `correct`, `create-formal-verification-skill`, `create-verification-skill`,
  `env-setup`, `figure-it-out`, `how`, `interrogate`, `maintain-verification-skill`,
  `no-comments`, `principle-attack-the-premise`, `principle-boundary-discipline`,
  `principle-encode-lessons-in-structure`, `principle-exhaust-the-design-space`,
  `principle-fix-root-causes`, `principle-make-operations-idempotent`,
  `principle-migrate-callers-then-delete-legacy-apis`, `principle-minimize-reader-load`,
  `principle-model-the-domain`, `principle-never-block-on-the-human`,
  `principle-outcome-oriented-execution`, `principle-prove-it-works`,
  `principle-subtract-before-you-add`, `principle-test-behavior-not-implementation`,
  `reflect`, `reframe`, `sharpen`, `show-me-your-work`, `skill-creator`, `statechart`,
  `swarm`, `technical-writing`, `typescript-best-practices`, `unslop`, `why`

MIT License

```text
MIT License

Copyright (c) 2026 Lauren Tan

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Fallback copies

以下技能在 vendoring 时已不在对应上游仓库 HEAD 中，改为从本机已安装副本拷贝，
记录在 `upstream.lock.json` 的 `fallbackUsed` 中：

- mattpocock: `chief-of-staff`, `setup-pre-commit`
- pstack: `env-setup`, `skill-creator`

其中 `shared/skills/upstream/pstack/skill-creator/` 内附带的 `LICENSE.txt`
为 Apache License 2.0，随原目录一并保留。
