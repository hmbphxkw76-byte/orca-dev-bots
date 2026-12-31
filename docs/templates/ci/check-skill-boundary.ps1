[CmdletBinding()]
param(
  [string]$ProjectRoot = (Get-Location).Path,
  [string]$AgentsFile = 'AGENTS.md',
  [string]$GenericNamesFile = '',
  [string]$VerifyCommand = '',
  [switch]$RequireVerifyCommand
)

# Project-side guard for the skill-boundary rule (copy this file into the project's scripts/).
# It checks the project AGENTS.md contract and blocks shadow copies of bot-team generic skills.
# PowerShell 5.1+ compatible; read-only; exits non-zero on violations.
# Note: this guards the PROJECT. The orca-dev-bots repo guards itself with scripts/check-team-rules.ps1.

$ErrorActionPreference = 'Stop'

$errors = New-Object System.Collections.ArrayList

function Add-BoundaryError {
  param([string]$Message)
  [void]$errors.Add($Message)
}

function Get-CharString {
  param([int[]]$Codes)
  return -join ([char[]]$Codes)
}

# Embedded snapshot of docs/bot-generic-skill-names.txt from orca-dev-bots.
# Project extensions are allowed when they use a distinct name, e.g. <name>-project or project-<name>.
$GenericSkillNames = @(
  'a11y-checklist',
  'acceptance-evidence-check',
  'alignment-traceability',
  'api-doc-style',
  'approval-gate',
  'architect',
  'arena',
  'async-campaign-ops',
  'autonomous-dispatch',
  'benchmark-checklist',
  'benchmark-management',
  'blast-radius',
  'bot-handoff-protocol',
  'change-control-gate',
  'chief-of-staff',
  'ci-failure-triage',
  'codebase-design',
  'code-review',
  'correct',
  'coverage-declaration',
  'create-formal-verification-skill',
  'create-verification-skill',
  'data-modeling',
  'dependency-upgrade',
  'design-system',
  'diagnosing-bugs',
  'docs-sync',
  'domain-modeling',
  'drift-register',
  'engagement-planning',
  'env-setup',
  'evidence-chain-audit',
  'figure-it-out',
  'framework-mapping',
  'git-closeout',
  'governance-close-loop',
  'grilling',
  'grill-me',
  'grill-with-docs',
  'guardrail-checklist',
  'handoff',
  'how',
  'implement',
  'implement-spec',
  'improve-codebase-architecture',
  'interrogate',
  'kill-switch',
  'llm-cost-review',
  'maintain-verification-skill',
  'metric-definition',
  'opsec-budget',
  'ops-improvement-loop',
  'payload-registry',
  'pr',
  'principle-attack-the-premise',
  'principle-boundary-discipline',
  'principle-encode-lessons-in-structure',
  'principle-exhaust-the-design-space',
  'principle-fix-root-causes',
  'principle-make-operations-idempotent',
  'principle-migrate-callers-then-delete-legacy-apis',
  'principle-minimize-reader-load',
  'principle-model-the-domain',
  'principle-never-block-on-the-human',
  'principle-outcome-oriented-execution',
  'principle-prove-it-works',
  'principle-subtract-before-you-add',
  'principle-test-behavior-not-implementation',
  'prompt-eval',
  'proof-card',
  'prototype',
  'rag-quality-review',
  'reflect',
  'reframe',
  'release-readiness',
  'report-gate',
  'research',
  'research-brief',
  'retro',
  'review-report',
  'roe-authoring',
  'scope-authorization',
  'security-checklist',
  'setup-matt-pocock-skills',
  'setup-pre-commit',
  'sharpen',
  'show-me-your-work',
  'skill-admission',
  'skill-creator',
  'sql-migration-review',
  'ssot-governance',
  'status-brief',
  'swarm',
  'tdd',
  'tech-debt-audit',
  'technical-writing',
  'threat-modeling',
  'to-questionnaire',
  'to-spec',
  'to-tickets',
  'triage',
  'typescript-best-practices',
  'unslop',
  'ux-review',
  'version-anchor-sync',
  'wayfinder',
  'why',
  'workflow-ledger',
  'writing-for-agents'
)

$root = $ProjectRoot
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
  Write-Output ("FAIL: project root not found: {0}" -f $root)
  exit 1
}

# 1. AGENTS.md must exist and contain the four required contract blocks.
$agentsPath = $AgentsFile
if (-not [System.IO.Path]::IsPathRooted($agentsPath)) {
  $agentsPath = Join-Path $root $AgentsFile
}
if (-not (Test-Path -LiteralPath $agentsPath)) {
  Add-BoundaryError ("missing required project contract: {0}" -f $AgentsFile)
  $agentsText = ''
} else {
  $agentsText = ([System.IO.File]::ReadAllText($agentsPath, [System.Text.Encoding]::UTF8) -replace "`r`n", "`n")
}

if ($agentsText -ne '') {
  $requiredSections = @(
    @{ Key = 'stage routing table'; Pattern = ((Get-CharString @(0x9636, 0x6BB5)) + '.{0,12}' + (Get-CharString @(0x8DEF, 0x7531, 0x8868))) },
    @{ Key = 'gate commands';       Pattern = (Get-CharString @(0x95E8, 0x7981, 0x547D, 0x4EE4)) },
    @{ Key = 'project skill list';  Pattern = (Get-CharString @(0x9879, 0x76EE, 0x4E13, 0x5C5E, 0x6280, 0x80FD, 0x6E05, 0x5355)) },
    @{ Key = 'wake word table';     Pattern = (Get-CharString @(0x5524, 0x9192, 0x8BCD, 0x8868)) }
  )
  foreach ($section in $requiredSections) {
    if (-not [regex]::IsMatch($agentsText, $section.Pattern)) {
      Add-BoundaryError ("{0}: missing required section ({1})" -f $AgentsFile, $section.Key)
    }
  }
}

# 2. Project verify command check (configurable).
$verifyCandidates = New-Object System.Collections.ArrayList
foreach ($line in ($agentsText -split "`n")) {
  $trimmed = $line.Trim()
  if ($trimmed -eq '' -or $trimmed.StartsWith('#') -or $trimmed.StartsWith('>') -or $trimmed.StartsWith('```')) { continue }
  if ($trimmed -match '<[^>]+>') { continue }
  if ($trimmed -match '(?i)\bverify\b') { [void]$verifyCandidates.Add($trimmed) }
}
if ($VerifyCommand -ne '') {
  if ($agentsText.Contains($VerifyCommand)) {
    Write-Output ("INFO: configured verify command found in {0}: {1}" -f $AgentsFile, $VerifyCommand)
  } else {
    Add-BoundaryError ("{0}: configured verify command not found: {1}" -f $AgentsFile, $VerifyCommand)
  }
} elseif ($verifyCandidates.Count -gt 0) {
  Write-Output ("INFO: project verify command candidate(s) in {0}: {1}" -f $AgentsFile, ($verifyCandidates -join ' | '))
} else {
  $msg = ("{0}: no concrete verify command found (replace template placeholders with a real command)" -f $AgentsFile)
  if ($RequireVerifyCommand) { Add-BoundaryError $msg } else { Write-Output ("WARN: " + $msg) }
}

# 3. Block shadow copies of bot-team generic skills in project skill directories.
$genericNames = New-Object System.Collections.Generic.HashSet[string]
if ($GenericNamesFile -ne '' -and (Test-Path -LiteralPath $GenericNamesFile)) {
  foreach ($raw in (Get-Content -LiteralPath $GenericNamesFile -Encoding UTF8)) {
    $name = ([string]$raw).Trim()
    if ($name -eq '' -or $name.StartsWith('#')) { continue }
    [void]$genericNames.Add($name.ToLowerInvariant())
  }
} else {
  foreach ($name in $GenericSkillNames) {
    if ($name -and $name -notmatch '^__') { [void]$genericNames.Add($name.ToLowerInvariant()) }
  }
}
if ($genericNames.Count -eq 0) {
  Add-BoundaryError 'generic skill name list is empty (embedded list missing and -GenericNamesFile not provided)'
}

$skillRoots = @(
  (Join-Path $root 'skills'),
  (Join-Path $root '.planning\skills'),
  (Join-Path $root '.agents\skills')
)
$checkedSkillDirs = 0
foreach ($skillRoot in $skillRoots) {
  if (-not (Test-Path -LiteralPath $skillRoot -PathType Container)) { continue }
  $dirs = @(Get-ChildItem -LiteralPath $skillRoot -Recurse -Directory -ErrorAction SilentlyContinue)
  foreach ($dir in $dirs) {
    $skillMd = Join-Path $dir.FullName 'SKILL.md'
    if (-not (Test-Path -LiteralPath $skillMd)) { continue }
    $checkedSkillDirs++
    $dirName = $dir.Name
    if ($genericNames.Contains($dirName.ToLowerInvariant())) {
      $rel = $dir.FullName.Substring($root.Length).TrimStart('\', '/')
      Add-BoundaryError ("shadow copy of bot-team generic skill '{0}' in project skill dir: {1}" -f $dirName, $rel)
      continue
    }
    # Also check frontmatter name: (a renamed directory can still declare a generic skill name).
    $skillText = [System.IO.File]::ReadAllText($skillMd, [System.Text.Encoding]::UTF8) -replace "`r`n", "`n"
    $fmMatch = [regex]::Match($skillText, '(?s)\A---\s*\n(.*?)\n---')
    if ($fmMatch.Success) {
      $nameMatch = [regex]::Match($fmMatch.Groups[1].Value, '(?m)^name\s*:\s*([^\s#]+)')
      if ($nameMatch.Success) {
        $fmName = $nameMatch.Groups[1].Value.Trim().Trim('"').Trim("'")
        if ($genericNames.Contains($fmName.ToLowerInvariant())) {
          $rel = $skillMd.Substring($root.Length).TrimStart('\', '/')
          Add-BoundaryError ("shadow copy declares bot-team generic skill name '{0}' in frontmatter: {1}" -f $fmName, $rel)
        }
      }
    }
  }
}

if ($errors.Count -gt 0) {
  Write-Output ("FAIL: {0} skill-boundary violation(s) in {1}" -f $errors.Count, $root)
  foreach ($err in $errors) { Write-Output ("ERROR: {0}" -f $err) }
  exit 1
}

Write-Output ("PASS: skill-boundary guard OK for {0} (AGENTS.md sections=4, project skill dirs checked={1}, generic names={2})" -f $root, $checkedSkillDirs, $genericNames.Count)
exit 0
