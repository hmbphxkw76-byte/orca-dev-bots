[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string]$Bot,
  [string]$Instance = '',
  [switch]$All,
  [switch]$Force,
  [switch]$Prune,
  [switch]$IncludeUnmarked,
  [string]$Skill,
  [string]$BotsRoot = (Join-Path $env:USERPROFILE '.orca\bots')
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = $ScriptDir

# Marker file written into every skill directory this script installs.
# -Prune only removes skill directories that carry this marker, so skills
# installed by hand (without the marker) are never touched.
$InstalledFromMarkerName = '.installed-from'

# Canonical managed block for the P0 team rules (source of truth: shared/rules/TEAM-RULES.md).
$TeamRulesSource = Join-Path $RepoRoot 'shared\rules\TEAM-RULES.md'
$TeamRulesBlockPattern = '(?s)<!-- BEGIN team-rules -->.*?<!-- END team-rules -->'

function Get-TeamRulesBlock {
  if (-not (Test-Path -LiteralPath $TeamRulesSource)) {
    throw ("team rules source not found: {0}" -f $TeamRulesSource)
  }
  $raw = [System.IO.File]::ReadAllText($TeamRulesSource, [System.Text.Encoding]::UTF8)
  $match = [regex]::Match($raw, $TeamRulesBlockPattern)
  if (-not $match.Success) {
    throw ("team-rules managed block markers not found in {0}" -f $TeamRulesSource)
  }
  return (($match.Value -replace "`r`n", "`n").TrimEnd("`n"))
}

function Set-SoulTeamRulesBlock {
  param(
    [string]$SoulPath,
    [string]$Block
  )

  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  $text = ''
  if (Test-Path -LiteralPath $SoulPath) {
    $text = [System.IO.File]::ReadAllText($SoulPath, [System.Text.Encoding]::UTF8)
  }
  $normalizedText = $text -replace "`r`n", "`n"
  $normalizedBlock = $Block -replace "`r`n", "`n"
  # Remove any existing block(s), then place the canonical block at the top
  # (after the title line) so it is always visible in the first screen.
  $normalizedText = [regex]::Replace($normalizedText, '(?s)\n?<!-- BEGIN team-rules -->.*?<!-- END team-rules -->\n?', "`n")
  $normalizedText = $normalizedText.TrimEnd("`n")
  $firstNewline = $normalizedText.IndexOf("`n")
  if ($firstNewline -ge 0) {
    $firstLine = $normalizedText.Substring(0, $firstNewline).TrimEnd()
    $rest = $normalizedText.Substring($firstNewline + 1).TrimStart("`n")
    if ($rest -ne '') {
      $normalizedText = $firstLine + "`n`n" + $normalizedBlock + "`n`n" + $rest + "`n"
    } else {
      $normalizedText = $firstLine + "`n`n" + $normalizedBlock + "`n"
    }
  } elseif ($normalizedText -ne '') {
    $normalizedText = $normalizedText.Trim() + "`n`n" + $normalizedBlock + "`n"
  } else {
    $normalizedText = $normalizedBlock + "`n"
  }
  $out = $normalizedText -replace "`n", "`r`n"
  [System.IO.File]::WriteAllText($SoulPath, $out, $utf8NoBom)
}

function Install-TeamRulesFiles {
  param(
    [string]$BotHome,
    [string]$Label,
    [string]$SoulTemplatePath = ''
  )

  $preview = $WhatIfPreference
  $soulDst = Join-Path $BotHome 'SOUL.md'
  $teamRulesBlock = Get-TeamRulesBlock

  if ($preview) {
    if (Test-Path -LiteralPath $soulDst) {
      Write-Host "  would update SOUL.md team-rules managed block (preserve existing content)"
    } else {
      Write-Host "  would install SOUL.md from template with team-rules managed block"
    }
    Write-Host "  would install TEAM-RULES.md (P0 team rules)"
    return $true
  }

  if (-not (Test-Path -LiteralPath $soulDst)) {
    if ($SoulTemplatePath -and (Test-Path -LiteralPath $SoulTemplatePath)) {
      Copy-Item -LiteralPath $SoulTemplatePath -Destination $soulDst -Force
    } else {
      Write-Host ("ERROR: [{0}] missing SOUL.md: {1}" -f $Label, $soulDst)
      return $false
    }
  }
  Set-SoulTeamRulesBlock -SoulPath $soulDst -Block $teamRulesBlock
  Write-Host "  updated SOUL.md team-rules managed block (preserved instance content)"

  if (-not (Test-Path -LiteralPath $TeamRulesSource)) {
    Write-Host ("ERROR: [{0}] missing team rules source: {1}" -f $Label, $TeamRulesSource)
    return $false
  }
  Copy-Item -LiteralPath $TeamRulesSource -Destination (Join-Path $BotHome 'TEAM-RULES.md') -Force
  $rulesNotice = -join ([char[]]@(0x5DF2, 0x5199, 0x5165, 0x9996, 0x8981, 0x89C4, 0x5219))
  Write-Host ("  installed TEAM-RULES.md (P0 team rules; {0})" -f $rulesNotice)
  return $true
}

function Read-SkillsYaml {
  param([string]$Path)

  $bot = $null
  $purpose = $null
  $skills = New-Object System.Collections.ArrayList
  $inSkills = $false

  foreach ($raw in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
    $line = [string]$raw
    $trimmed = $line.Trim()
    if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }

    if ($line -match '^\s*skills\s*:\s*(.*)$') {
      $rest = $Matches[1].Trim()
      if ($rest -eq '') {
        $inSkills = $true
      } else {
        $inSkills = $false
        if ($rest -match '^\[(.*)\]$') {
          $inner = $Matches[1].Trim()
          if ($inner -ne '') {
            foreach ($part in $inner.Split(',')) {
              $item = $part.Trim().Trim('"').Trim("'")
              if ($item -ne '') { [void]$skills.Add($item) }
            }
          }
        }
      }
      continue
    }

    if ($inSkills) {
      if ($line -match '^\s*-\s*(.+?)\s*$') {
        $item = $Matches[1].Trim().Trim('"').Trim("'")
        if ($item -ne '') { [void]$skills.Add($item) }
        continue
      } elseif ($line -match '^\s+') {
        continue
      } else {
        $inSkills = $false
      }
    }

    if ($line -match '^bot\s*:\s*(.+?)\s*$') {
      $bot = $Matches[1].Trim().Trim('"').Trim("'")
      continue
    }
    if ($line -match '^purpose\s*:\s*(.+?)\s*$') {
      $purpose = $Matches[1].Trim().Trim('"').Trim("'")
      continue
    }
  }

  return [pscustomobject]@{
    Bot     = $bot
    Purpose = $purpose
    Skills  = @($skills)
  }
}

function Find-BotDefinitions {
  $results = New-Object System.Collections.ArrayList

  $botsRoot = Join-Path $RepoRoot 'bots'
  if (Test-Path -LiteralPath $botsRoot) {
    Get-ChildItem -LiteralPath $botsRoot -Directory | ForEach-Object {
      $yaml = Join-Path $_.FullName 'skills.yaml'
      if (Test-Path -LiteralPath $yaml) {
        [void]$results.Add([pscustomobject]@{
          Name = $_.Name
          Dir  = $_.FullName
          Yaml = $yaml
        })
      }
    }
  }

  $domainsRoot = Join-Path $RepoRoot 'domains'
  if (Test-Path -LiteralPath $domainsRoot) {
    Get-ChildItem -LiteralPath $domainsRoot -Directory | ForEach-Object {
      $domainBots = Join-Path $_.FullName 'bots'
      if (Test-Path -LiteralPath $domainBots) {
        Get-ChildItem -LiteralPath $domainBots -Directory | ForEach-Object {
          $yaml = Join-Path $_.FullName 'skills.yaml'
          if (Test-Path -LiteralPath $yaml) {
            [void]$results.Add([pscustomobject]@{
              Name = $_.Name
              Dir  = $_.FullName
              Yaml = $yaml
            })
          }
        }
      }
    }
  }

  return @($results)
}

function Find-LocalSkillDir {
  param([string]$Name)

  $localRoot = Join-Path $RepoRoot 'shared\skills\local'
  if (-not (Test-Path -LiteralPath $localRoot)) { return $null }

  $hit = Get-ChildItem -LiteralPath $localRoot -Recurse -Directory -ErrorAction SilentlyContinue |
    Where-Object {
      $_.Name -eq $Name -and (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md'))
    } |
    Sort-Object FullName |
    Select-Object -First 1

  if ($hit) { return $hit.FullName }
  return $null
}

function Resolve-SkillRef {
  param([string]$Ref)

  if ($Ref -notmatch '^([^/]+)/([^/]+)$') {
    return [pscustomobject]@{
      Ok    = $false
      Name  = $Ref
      Path  = $null
      Error = "Invalid skill reference '$Ref' (expected <source>/<name>)"
    }
  }

  $source = $Matches[1]
  $name = $Matches[2]
  $dir = $null

  if ($source -eq 'mattpocock' -or $source -eq 'pstack') {
    $candidate = Join-Path $RepoRoot ("shared\skills\upstream\{0}\{1}" -f $source, $name)
    if (Test-Path -LiteralPath $candidate) { $dir = $candidate }
  } elseif ($source -eq 'local') {
    $dir = Find-LocalSkillDir -Name $name
  } else {
    return [pscustomobject]@{
      Ok    = $false
      Name  = $name
      Path  = $null
      Error = "Unknown skill source '$source' in '$Ref' (expected mattpocock/, pstack/ or local/)"
    }
  }

  if (-not $dir) {
    return [pscustomobject]@{
      Ok    = $false
      Name  = $name
      Path  = $null
      Error = "Skill not found: $Ref"
    }
  }

  if (-not (Test-Path -LiteralPath (Join-Path $dir 'SKILL.md'))) {
    return [pscustomobject]@{
      Ok    = $false
      Name  = $name
      Path  = $dir
      Error = "Skill directory has no SKILL.md: $Ref ($dir)"
    }
  }

  return [pscustomobject]@{
    Ok    = $true
    Name  = $name
    Path  = $dir
    Error = $null
  }
}

function Install-SkillRef {
  param(
    [string]$Ref,
    [pscustomobject]$Resolved,
    [string]$SkillsRoot
  )

  $target = Join-Path $SkillsRoot $Resolved.Name
  $existed = Test-Path -LiteralPath $target

  if ($WhatIfPreference) {
    if ($existed) {
      Write-Host ("  would update skill {0} (already installed)" -f $Ref)
    } else {
      Write-Host ("  would install skill {0} -> {1}" -f $Ref, $target)
    }
    return $true
  }

  if (-not (Test-Path -LiteralPath $SkillsRoot)) {
    New-Item -ItemType Directory -Path $SkillsRoot -Force | Out-Null
  }
  if ($existed) {
    Remove-Item -LiteralPath $target -Recurse -Force
  }
  Copy-Item -LiteralPath $Resolved.Path -Destination $target -Recurse -Force
  Set-Content -LiteralPath (Join-Path $target $InstalledFromMarkerName) -Value $Ref -Encoding UTF8
  Write-Host ("  installed skill {0} -> {1}" -f $Ref, $target)
  return $true
}

function Invoke-PruneSkills {
  param(
    [string]$BotName,
    [string]$SkillsRoot,
    [string[]]$DeclaredNames,
    [switch]$IncludeUnmarked
  )

  if (-not (Test-Path -LiteralPath $SkillsRoot)) { return }

  $skillDirs = @(Get-ChildItem -LiteralPath $SkillsRoot -Directory -ErrorAction SilentlyContinue)
  foreach ($dir in $skillDirs) {
    $dirName = $dir.Name
    if (@($DeclaredNames) -contains $dirName) { continue }

    $markerPath = Join-Path $dir.FullName $InstalledFromMarkerName
    $marked = Test-Path -LiteralPath $markerPath
    $markerRef = ''
    if ($marked) {
      $rawMarker = Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8
      if ($rawMarker) { $markerRef = ([string]$rawMarker).Trim() }
    }

    if (-not $marked -and -not $IncludeUnmarked) {
      Write-Host ("WARN: [{0}] undeclared skill directory 'skills/{1}' has no {2} marker; not managed by install.ps1, skipping (use -Prune -IncludeUnmarked to remove)" -f $BotName, $dirName, $InstalledFromMarkerName)
      continue
    }

    if ($WhatIfPreference) {
      if ($marked) {
        Write-Host ("  would prune skills/{0} (installed-from: {1})" -f $dirName, $markerRef)
      } else {
        Write-Host ("  would prune skills/{0} (unmarked; -IncludeUnmarked)" -f $dirName)
      }
      continue
    }

    if ($marked) {
      Write-Host ("  pruning skills/{0} (installed-from: {1})" -f $dirName, $markerRef)
    } else {
      Write-Host ("  pruning skills/{0} (unmarked; -IncludeUnmarked)" -f $dirName)
    }
    Remove-Item -LiteralPath $dir.FullName -Recurse -Force
  }
}

function Install-BotDefinition {
  param([pscustomobject]$Def)

  $name = $Def.Name
  $targetName = if ([string]::IsNullOrWhiteSpace($Instance)) { $name } else { $Instance.Trim() }
  $label = if ($targetName -ne $name) { "{0} <- {1}" -f $targetName, $name } else { $name }
  $botHome = Join-Path $BotsRoot $targetName
  $preview = $WhatIfPreference

  if (-not (Test-Path -LiteralPath $botHome -PathType Container)) {
    $parsedForPurpose = Read-SkillsYaml -Path $Def.Yaml
    $purpose = '<purpose>'
    if ($parsedForPurpose.Purpose) { $purpose = $parsedForPurpose.Purpose }
    Write-Host ("ERROR: [{0}] bot home does not exist: {1}" -f $label, $botHome)
    Write-Host "Create the bot first, then re-run install.ps1:"
    Write-Host ("  orca bot create --offer --name {0} --purpose '{1}'" -f $targetName, $purpose)
    return $false
  }

  if ($preview) {
    Write-Host ("WhatIf preview for bot '{0}' -> {1} (no files will be written)" -f $label, $botHome)
  } else {
    Write-Host ("Installing bot '{0}' -> {1}" -f $label, $botHome)
  }

  # SOUL.md + TEAM-RULES.md: preserve instance SOUL content, inject/replace only the
  # managed team-rules block at the top, and copy the single-source rules file.
  $soulSrc = Join-Path $Def.Dir 'SOUL.md'
  if (-not (Test-Path -LiteralPath $soulSrc)) {
    Write-Host ("ERROR: [{0}] missing SOUL.md: {1}" -f $label, $soulSrc)
    return $false
  }
  if (-not (Test-Path -LiteralPath $TeamRulesSource)) {
    Write-Host ("ERROR: [{0}] missing team rules source: {1}" -f $label, $TeamRulesSource)
    return $false
  }
  if (-not (Install-TeamRulesFiles -BotHome $botHome -Label $label -SoulTemplatePath $soulSrc)) {
    return $false
  }

  $templateDir = Join-Path $RepoRoot 'bots\_template'

  # MEMORY.md is skipped when it already exists unless -Force is given.
  $memorySrc = Join-Path $Def.Dir 'MEMORY.md'
  if (-not (Test-Path -LiteralPath $memorySrc)) {
    $memorySrc = Join-Path $templateDir 'MEMORY.md'
  }
  $memoryDst = Join-Path $botHome 'MEMORY.md'
  $memoryDstExists = Test-Path -LiteralPath $memoryDst
  if ($memoryDstExists -and (-not $Force)) {
    if ($preview) {
      Write-Host "  would skip MEMORY.md (already exists; use -Force to overwrite)"
    } else {
      Write-Host "  skipped MEMORY.md (already exists; use -Force to overwrite)"
    }
  } elseif (Test-Path -LiteralPath $memorySrc) {
    if ($preview) {
      if ($memoryDstExists) {
        Write-Host "  would overwrite MEMORY.md (-Force)"
      } else {
        Write-Host "  would install MEMORY.md"
      }
    } else {
      Copy-Item -LiteralPath $memorySrc -Destination $memoryDst -Force
      Write-Host "  installed MEMORY.md"
    }
  } else {
    Write-Host ("ERROR: [{0}] MEMORY.md source not found" -f $name)
    return $false
  }

  # memory/projects.md is skipped when it already exists unless -Force is given.
  $projectsSrc = Join-Path $Def.Dir 'memory\projects.md'
  if (-not (Test-Path -LiteralPath $projectsSrc)) {
    $projectsSrc = Join-Path $templateDir 'memory\projects.md'
  }
  $memoryDir = Join-Path $botHome 'memory'
  $projectsDst = Join-Path $memoryDir 'projects.md'
  $projectsDstExists = Test-Path -LiteralPath $projectsDst
  if ($projectsDstExists -and (-not $Force)) {
    if ($preview) {
      Write-Host "  would skip memory/projects.md (already exists; use -Force to overwrite)"
    } else {
      Write-Host "  skipped memory/projects.md (already exists; use -Force to overwrite)"
    }
  } elseif (Test-Path -LiteralPath $projectsSrc) {
    if ($preview) {
      if ($projectsDstExists) {
        Write-Host "  would overwrite memory/projects.md (-Force)"
      } else {
        Write-Host "  would install memory/projects.md"
      }
    } else {
      if (-not (Test-Path -LiteralPath $memoryDir)) {
        New-Item -ItemType Directory -Path $memoryDir -Force | Out-Null
      }
      Copy-Item -LiteralPath $projectsSrc -Destination $projectsDst -Force
      Write-Host "  installed memory/projects.md"
    }
  } else {
    Write-Host ("ERROR: [{0}] memory/projects.md source not found" -f $name)
    return $false
  }

  # Skills.
  $parsed = Read-SkillsYaml -Path $Def.Yaml
  $skillsRoot = Join-Path $botHome 'skills'
  $ok = $true
  $resolveFailed = $false
  $declaredNames = @()

  if (@($parsed.Skills).Count -eq 0) {
    Write-Host "  no skills referenced"
  } else {
    $seen = @{}
    foreach ($ref in @($parsed.Skills)) {
      $resolved = Resolve-SkillRef -Ref $ref
      if (-not $resolved.Ok) {
        Write-Host ("ERROR: [{0}] {1}" -f $name, $resolved.Error)
        $ok = $false
        $resolveFailed = $true
        continue
      }

      if ($seen.ContainsKey($resolved.Name)) {
        Write-Host ("WARN: [{0}] duplicate skill name '{1}' in skills.yaml; later reference overwrites earlier" -f $name, $resolved.Name)
      }
      $seen[$resolved.Name] = $true

      if (-not (Install-SkillRef -Ref $ref -Resolved $resolved -SkillsRoot $skillsRoot)) {
        $ok = $false
      }
    }
    $declaredNames = @($seen.Keys)
  }

  if ($Prune) {
    if ($resolveFailed) {
      Write-Host ("WARN: [{0}] skipping prune: some skill references failed to resolve; fix skills.yaml and re-run" -f $name)
    } else {
      Invoke-PruneSkills -BotName $name -SkillsRoot $skillsRoot -DeclaredNames $declaredNames -IncludeUnmarked:$IncludeUnmarked
    }
  }

  return $ok
}

if ($All -and (-not [string]::IsNullOrWhiteSpace($Bot) -or -not [string]::IsNullOrWhiteSpace($Instance))) {
  Write-Host "ERROR: specify either -Bot/-Instance or -All, not both."
  exit 2
}
if ($All -and -not [string]::IsNullOrWhiteSpace($Skill)) {
  Write-Host "ERROR: -Skill cannot be combined with -All."
  exit 2
}
if ($Prune -and -not [string]::IsNullOrWhiteSpace($Skill)) {
  Write-Host "ERROR: -Skill cannot be combined with -Prune."
  exit 2
}
if ($Prune -and [string]::IsNullOrWhiteSpace($Bot)) {
  Write-Host "ERROR: -Prune requires -Bot <template>."
  exit 2
}
if ((-not [string]::IsNullOrWhiteSpace($Skill)) -and [string]::IsNullOrWhiteSpace($Bot)) {
  Write-Host "ERROR: -Skill requires -Bot <template> (optionally with -Instance <botHomeName>)."
  exit 2
}
if ($IncludeUnmarked -and -not $Prune) {
  Write-Host "ERROR: -IncludeUnmarked is only valid together with -Prune."
  exit 2
}
if ((-not $All) -and [string]::IsNullOrWhiteSpace($Bot) -and [string]::IsNullOrWhiteSpace($Instance)) {
  Write-Host "Usage: install.ps1 -Bot <template> [-Instance <botHomeName>] [-Force] [-Prune [-IncludeUnmarked]] [-WhatIf] [-BotsRoot <path>]"
  Write-Host "       install.ps1 -Instance <botHomeName> [-WhatIf] [-BotsRoot <path>]   # rules-only: inject SOUL block + TEAM-RULES.md"
  Write-Host "       install.ps1 -All [-Force] [-Prune [-IncludeUnmarked]] [-WhatIf] [-BotsRoot <path>]"
  Write-Host "       install.ps1 -Bot <template> [-Instance <botHomeName>] -Skill <source>/<name> [-WhatIf] [-BotsRoot <path>]"
  exit 2
}

$definitions = @(Find-BotDefinitions)

# Rules-only install for existing bot homes without a template definition (e.g. thin adapters):
# inject/update the managed team-rules block in SOUL.md and install TEAM-RULES.md. Nothing else is touched.
if ([string]::IsNullOrWhiteSpace($Bot) -and -not [string]::IsNullOrWhiteSpace($Instance)) {
  $targetName = $Instance.Trim()
  $botHome = Join-Path $BotsRoot $targetName
  if (-not (Test-Path -LiteralPath $botHome -PathType Container)) {
    Write-Host ("ERROR: [{0}] bot home does not exist: {1}" -f $targetName, $botHome)
    Write-Host "Create the bot first, then re-run install.ps1:"
    Write-Host ("  orca bot create --offer --name {0} --purpose '<purpose>'" -f $targetName)
    exit 1
  }
  if ($WhatIfPreference) {
    Write-Host ("WhatIf preview for bot '{0}' -> {1} (no files will be written)" -f $targetName, $botHome)
  } else {
    Write-Host ("Installing team rules for bot '{0}' -> {1}" -f $targetName, $botHome)
  }
  if (-not (Install-TeamRulesFiles -BotHome $botHome -Label $targetName)) { exit 1 }
  exit 0
}

# Single-skill add-on install: resolve and install exactly one ref for one bot.
if (-not [string]::IsNullOrWhiteSpace($Skill)) {
  $skillTargetDef = $definitions | Where-Object { $_.Name -eq $Bot } | Select-Object -First 1
  if (-not $skillTargetDef) {
    Write-Host ("ERROR: bot '{0}' not found. Expected bots/{0}/skills.yaml or domains/*/bots/{0}/skills.yaml" -f $Bot)
    exit 1
  }

  $skillTargetName = if ([string]::IsNullOrWhiteSpace($Instance)) { $Bot } else { $Instance.Trim() }
  $skillBotHome = Join-Path $BotsRoot $skillTargetName
  if (-not (Test-Path -LiteralPath $skillBotHome -PathType Container)) {
    $parsedForPurpose = Read-SkillsYaml -Path $skillTargetDef.Yaml
    $purpose = '<purpose>'
    if ($parsedForPurpose.Purpose) { $purpose = $parsedForPurpose.Purpose }
    Write-Host ("ERROR: [{0}] bot home does not exist: {1}" -f $skillTargetName, $skillBotHome)
    Write-Host "Create the bot first, then re-run install.ps1:"
    Write-Host ("  orca bot create --offer --name {0} --purpose '{1}'" -f $skillTargetName, $purpose)
    exit 1
  }

  $resolvedSkill = Resolve-SkillRef -Ref $Skill
  if (-not $resolvedSkill.Ok) {
    Write-Host ("ERROR: [{0}] {1}" -f $skillTargetName, $resolvedSkill.Error)
    exit 2
  }

  if ($WhatIfPreference) {
    Write-Host ("WhatIf preview for bot '{0}' -> {1} (no files will be written)" -f $skillTargetName, $skillBotHome)
  } else {
    Write-Host ("Installing skill '{0}' for bot '{1}' -> {2}" -f $Skill, $skillTargetName, $skillBotHome)
  }
  if (-not (Install-SkillRef -Ref $Skill -Resolved $resolvedSkill -SkillsRoot (Join-Path $skillBotHome 'skills'))) { exit 1 }
  exit 0
}

if ($All) {
  $targets = @($definitions | Where-Object { $_.Name -ne '_template' })
  if ($targets.Count -eq 0) {
    Write-Host "ERROR: no bot definitions found under bots/*/skills.yaml or domains/*/bots/*/skills.yaml"
    exit 1
  }
  $allOk = $true
  foreach ($def in $targets) {
    if (-not (Install-BotDefinition -Def $def)) { $allOk = $false }
  }
  if (-not $allOk) { exit 1 }
  exit 0
}

$targetDef = $definitions | Where-Object { $_.Name -eq $Bot } | Select-Object -First 1
if (-not $targetDef) {
  Write-Host ("ERROR: bot '{0}' not found. Expected bots/{0}/skills.yaml or domains/*/bots/{0}/skills.yaml" -f $Bot)
  exit 1
}

if (-not (Install-BotDefinition -Def $targetDef)) { exit 1 }
exit 0
