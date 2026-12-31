[CmdletBinding()]
param()

# Repository guard for the P0 team rules. Read-only; exits non-zero on any violation.
# Note: new projects use docs/templates/ci/check-skill-boundary.ps1 instead; this script guards THIS repo.

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

$errors = New-Object System.Collections.ArrayList

function Add-RuleError {
  param([string]$Message)
  [void]$errors.Add($Message)
}

function Get-RelativePath {
  param([string]$Path)
  if ($Path.StartsWith($RepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $Path.Substring($RepoRoot.Length).TrimStart('\', '/')
  }
  return $Path
}

function ConvertTo-NormalizedText {
  param([string]$Text)
  return (($Text -replace "`r`n", "`n") -replace "`r", "`n")
}

function Get-CharString {
  param([int[]]$Codes)
  return -join ([char[]]$Codes)
}

$ruleFile = Join-Path $RepoRoot 'shared\rules\TEAM-RULES.md'
$blockPattern = '(?s)<!-- BEGIN team-rules -->.*?<!-- END team-rules -->'

# 1. Load the canonical managed block from the single source of truth.
if (-not (Test-Path -LiteralPath $ruleFile)) {
  Add-RuleError 'missing rule source: shared/rules/TEAM-RULES.md'
  $canonicalBlock = $null
} else {
  $ruleRaw = ConvertTo-NormalizedText ([System.IO.File]::ReadAllText($ruleFile, [System.Text.Encoding]::UTF8))
  $ruleMatch = [regex]::Match($ruleRaw, $blockPattern)
  if (-not $ruleMatch.Success) {
    Add-RuleError 'shared/rules/TEAM-RULES.md: managed block markers not found'
    $canonicalBlock = $null
  } else {
    $canonicalBlock = $ruleMatch.Value.TrimEnd("`n")
    $p0Word = Get-CharString @(0x9996, 0x8981, 0x89C4, 0x5219)
    if ($canonicalBlock -notmatch ('## ' + $p0Word)) {
      Add-RuleError 'shared/rules/TEAM-RULES.md: managed block must start with the P0 heading'
    }
  }
}

# 2. Check every bot SOUL.md (including bots/_template): block present, canonical, and near the top.
$soulFiles = New-Object System.Collections.ArrayList
$botsDir = Join-Path $RepoRoot 'bots'
if (Test-Path -LiteralPath $botsDir) {
  Get-ChildItem -LiteralPath $botsDir -Directory | ForEach-Object {
    $soul = Join-Path $_.FullName 'SOUL.md'
    if (Test-Path -LiteralPath $soul) { [void]$soulFiles.Add($soul) }
    else { Add-RuleError ("missing SOUL.md: {0}" -f (Get-RelativePath $soul)) }
  }
}
$domainsDir = Join-Path $RepoRoot 'domains'
if (Test-Path -LiteralPath $domainsDir) {
  Get-ChildItem -LiteralPath $domainsDir -Directory | ForEach-Object {
    $domainBots = Join-Path $_.FullName 'bots'
    if (Test-Path -LiteralPath $domainBots) {
      Get-ChildItem -LiteralPath $domainBots -Directory | ForEach-Object {
        $soul = Join-Path $_.FullName 'SOUL.md'
        if (Test-Path -LiteralPath $soul) { [void]$soulFiles.Add($soul) }
        else { Add-RuleError ("missing SOUL.md: {0}" -f (Get-RelativePath $soul)) }
      }
    }
  }
}
if ($soulFiles.Count -eq 0) { Add-RuleError 'no bot SOUL.md files found' }

foreach ($soul in $soulFiles) {
  $relSoul = Get-RelativePath $soul
  $text = ConvertTo-NormalizedText ([System.IO.File]::ReadAllText($soul, [System.Text.Encoding]::UTF8))
  $match = [regex]::Match($text, $blockPattern)
  if (-not $match.Success) {
    Add-RuleError ("{0}: missing team-rules managed block" -f $relSoul)
    continue
  }
  if ($canonicalBlock) {
    $soulBlock = $match.Value.TrimEnd("`n")
    if ($soulBlock -ne $canonicalBlock) {
      Add-RuleError ("{0}: managed block content differs from shared/rules/TEAM-RULES.md" -f $relSoul)
    }
  }

  $before = $text.Substring(0, $match.Index)
  $beginLineIndex = ($before -split "`n").Count - 1 # 0-based line of BEGIN marker
  if ($beginLineIndex -gt 20) {
    Add-RuleError ("{0}: managed block is too deep (line {1}, must be near the top after the title)" -f $relSoul, ($beginLineIndex + 1))
  }

  $lines = $text -split "`n"
  $firstH2 = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^##\s') { $firstH2 = $i; break }
  }
  $blockHeadingLine = $beginLineIndex + 1
  if ($firstH2 -ne $blockHeadingLine) {
    Add-RuleError ("{0}: managed block must be the first '##' section (title line -> block -> rest)" -f $relSoul)
  }
}

# 3. Scan local skills and SOUL text for project-specific names / absolute instance paths.
$docWord = Get-CharString @(0x6587, 0x6863)
$forbiddenPattern = 'tech-context-digest|jp-life-work|deploy-ops|aisec-slides|redteam-forge|D:[/\\]' + [regex]::Escape($docWord) + '|C:[/\\]Users\b|C:/Users\b|D:/' + [regex]::Escape($docWord)
$scanFiles = New-Object System.Collections.ArrayList
foreach ($soul in $soulFiles) { [void]$scanFiles.Add($soul) }
$localSkillsDir = Join-Path $RepoRoot 'shared\skills\local'
if (Test-Path -LiteralPath $localSkillsDir) {
  Get-ChildItem -LiteralPath $localSkillsDir -Recurse -File | Where-Object {
    @('.md', '.txt', '.ps1', '.sh', '.py', '.json', '.yaml', '.yml') -contains $_.Extension.ToLowerInvariant()
  } | ForEach-Object { [void]$scanFiles.Add($_.FullName) }
}
$scanViolations = 0
foreach ($file in $scanFiles) {
  $relFile = Get-RelativePath $file
  if ($relFile.StartsWith('docs\', [System.StringComparison]::OrdinalIgnoreCase) -or $relFile.StartsWith('docs/', [System.StringComparison]::OrdinalIgnoreCase)) { continue }
  try {
    $content = ConvertTo-NormalizedText ([System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8))
  } catch {
    continue
  }
  $lineNo = 0
  foreach ($line in ($content -split "`n")) {
    $lineNo++
    if ([regex]::IsMatch($line, $forbiddenPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
      Add-RuleError ("{0}:{1}: forbidden project-specific term/absolute instance path (team rules must stay project-agnostic)" -f $relFile, $lineNo)
      $scanViolations++
    }
  }
}

# 4. Project AGENTS template must contain the four required blocks.
$templatePath = Join-Path $RepoRoot 'docs\templates\PROJECT-AGENTS-TEMPLATE.md'
if (-not (Test-Path -LiteralPath $templatePath)) {
  Add-RuleError 'missing project template: docs/templates/PROJECT-AGENTS-TEMPLATE.md'
} else {
  $templateText = ConvertTo-NormalizedText ([System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8))
  $requiredBlocks = @(
    @{ Name = 'stage routing table'; Pattern = (Get-CharString @(0x9636, 0x6BB5, 0x8DEF, 0x7531, 0x8868)) },
    @{ Name = 'gate commands';       Pattern = (Get-CharString @(0x95E8, 0x7981, 0x547D, 0x4EE4)) },
    @{ Name = 'project skill list';  Pattern = (Get-CharString @(0x9879, 0x76EE, 0x4E13, 0x5C5E, 0x6280, 0x80FD, 0x6E05, 0x5355)) },
    @{ Name = 'wake word table';     Pattern = (Get-CharString @(0x5524, 0x9192, 0x8BCD, 0x8868)) }
  )
  foreach ($block in $requiredBlocks) {
    if (-not $templateText.Contains($block.Pattern)) {
      Add-RuleError ("docs/templates/PROJECT-AGENTS-TEMPLATE.md: missing required section ({0})" -f $block.Name)
    }
  }
}

# 5. install.ps1 must contain managed block injection logic and rules copy logic.
$installPath = Join-Path $RepoRoot 'install.ps1'
if (-not (Test-Path -LiteralPath $installPath)) {
  Add-RuleError 'missing install.ps1'
} else {
  $installText = [System.IO.File]::ReadAllText($installPath, [System.Text.Encoding]::UTF8)
  foreach ($needle in @('BEGIN team-rules', 'END team-rules', 'Set-SoulTeamRulesBlock', 'TEAM-RULES.md')) {
    if (-not $installText.Contains($needle)) {
      Add-RuleError ("install.ps1: missing managed-block injection logic marker '{0}'" -f $needle)
    }
  }
}

# 6. Required docs exist and README indexes them + has the P0 rules block at the top.
$requiredDocs = @(
  'docs\NEW-PROJECT-BOOTSTRAP.md',
  'docs\SKILL-BOUNDARY.md',
  'docs\templates\PROJECT-AGENTS-TEMPLATE.md',
  'shared\rules\TEAM-RULES.md'
)
foreach ($docRel in $requiredDocs) {
  if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $docRel))) {
    Add-RuleError ("missing required doc: {0}" -f $docRel)
  }
}

$readmePath = Join-Path $RepoRoot 'README.md'
if (-not (Test-Path -LiteralPath $readmePath)) {
  Add-RuleError 'missing README.md'
} else {
  $readmeText = ConvertTo-NormalizedText ([System.IO.File]::ReadAllText($readmePath, [System.Text.Encoding]::UTF8))
  $p0Word = Get-CharString @(0x9996, 0x8981, 0x89C4, 0x5219)
  if ($readmeText -notmatch ($p0Word + '[*_\s]*[\uFF08(]P0')) {
    Add-RuleError 'README.md: missing top-level P0 team-rules block'
  }
  foreach ($needle in @('docs/SKILL-BOUNDARY.md', 'shared/rules/TEAM-RULES.md', 'docs/templates/PROJECT-AGENTS-TEMPLATE.md', 'docs/NEW-PROJECT-BOOTSTRAP.md')) {
    if (-not $readmeText.Contains($needle)) {
      Add-RuleError ("README.md: missing index link to {0}" -f $needle)
    }
  }
}

# 7. Top-of-file P0 reference in key docs.
$topDocs = @('docs\WORKFLOW.md', 'docs\INSTALL.md', 'docs\NEW-PROJECT-BOOTSTRAP.md', 'docs\SKILL-BOUNDARY.md')
$p0WordTop = Get-CharString @(0x9996, 0x8981, 0x89C4, 0x5219)
foreach ($docRel in $topDocs) {
  $docPath = Join-Path $RepoRoot $docRel
  if (-not (Test-Path -LiteralPath $docPath)) { continue }
  $docText = ConvertTo-NormalizedText ([System.IO.File]::ReadAllText($docPath, [System.Text.Encoding]::UTF8))
  $docLines = @($docText -split "`n" | Select-Object -First 30)
  if (-not (($docLines -join "`n").Contains($p0WordTop))) {
    Add-RuleError ("{0}: missing P0 team-rules reference near the top" -f $docRel)
  }
}

if ($errors.Count -gt 0) {
  Write-Output ("FAIL: {0} team-rules violation(s)" -f $errors.Count)
  foreach ($err in $errors) { Write-Output ("ERROR: {0}" -f $err) }
  exit 1
}

Write-Output ("PASS: team-rules managed block canonical and at top of {0} SOUL files; scanned {1} files for project-specific leaks; template/CI/install/README checks OK" -f $soulFiles.Count, $scanFiles.Count)
exit 0
