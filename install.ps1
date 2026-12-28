[CmdletBinding()]
param(
  [string]$Bot,
  [switch]$All,
  [switch]$Force
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = $ScriptDir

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

function Install-BotDefinition {
  param([pscustomobject]$Def)

  $name = $Def.Name
  $botHome = Join-Path $env:USERPROFILE (".orca\bots\{0}" -f $name)

  if (-not (Test-Path -LiteralPath $botHome -PathType Container)) {
    $parsedForPurpose = Read-SkillsYaml -Path $Def.Yaml
    $purpose = '<purpose>'
    if ($parsedForPurpose.Purpose) { $purpose = $parsedForPurpose.Purpose }
    Write-Host ("ERROR: [{0}] bot home does not exist: {1}" -f $name, $botHome)
    Write-Host "Create the bot first, then re-run install.ps1:"
    Write-Host ("  orca bot create --offer --name {0} --purpose '{1}'" -f $name, $purpose)
    return $false
  }

  Write-Host ("Installing bot '{0}' -> {1}" -f $name, $botHome)

  # SOUL.md is always updated.
  $soulSrc = Join-Path $Def.Dir 'SOUL.md'
  if (-not (Test-Path -LiteralPath $soulSrc)) {
    Write-Host ("ERROR: [{0}] missing SOUL.md: {1}" -f $name, $soulSrc)
    return $false
  }
  Copy-Item -LiteralPath $soulSrc -Destination (Join-Path $botHome 'SOUL.md') -Force
  Write-Host "  updated SOUL.md"

  $templateDir = Join-Path $RepoRoot 'bots\_template'

  # MEMORY.md is skipped when it already exists unless -Force is given.
  $memorySrc = Join-Path $Def.Dir 'MEMORY.md'
  if (-not (Test-Path -LiteralPath $memorySrc)) {
    $memorySrc = Join-Path $templateDir 'MEMORY.md'
  }
  $memoryDst = Join-Path $botHome 'MEMORY.md'
  if ((Test-Path -LiteralPath $memoryDst) -and (-not $Force)) {
    Write-Host "  skipped MEMORY.md (already exists; use -Force to overwrite)"
  } elseif (Test-Path -LiteralPath $memorySrc) {
    Copy-Item -LiteralPath $memorySrc -Destination $memoryDst -Force
    Write-Host "  installed MEMORY.md"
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
  if ((Test-Path -LiteralPath $projectsDst) -and (-not $Force)) {
    Write-Host "  skipped memory/projects.md (already exists; use -Force to overwrite)"
  } elseif (Test-Path -LiteralPath $projectsSrc) {
    if (-not (Test-Path -LiteralPath $memoryDir)) {
      New-Item -ItemType Directory -Path $memoryDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $projectsSrc -Destination $projectsDst -Force
    Write-Host "  installed memory/projects.md"
  } else {
    Write-Host ("ERROR: [{0}] memory/projects.md source not found" -f $name)
    return $false
  }

  # Skills.
  $parsed = Read-SkillsYaml -Path $Def.Yaml
  $skillsRoot = Join-Path $botHome 'skills'
  $ok = $true

  if (@($parsed.Skills).Count -eq 0) {
    Write-Host "  no skills referenced"
    return $true
  }

  $seen = @{}
  foreach ($ref in @($parsed.Skills)) {
    $resolved = Resolve-SkillRef -Ref $ref
    if (-not $resolved.Ok) {
      Write-Host ("ERROR: [{0}] {1}" -f $name, $resolved.Error)
      $ok = $false
      continue
    }

    if ($seen.ContainsKey($resolved.Name)) {
      Write-Host ("WARN: [{0}] duplicate skill name '{1}' in skills.yaml; later reference overwrites earlier" -f $name, $resolved.Name)
    }
    $seen[$resolved.Name] = $true

    if (-not (Test-Path -LiteralPath $skillsRoot)) {
      New-Item -ItemType Directory -Path $skillsRoot -Force | Out-Null
    }
    $target = Join-Path $skillsRoot $resolved.Name
    if (Test-Path -LiteralPath $target) {
      Remove-Item -LiteralPath $target -Recurse -Force
    }
    Copy-Item -LiteralPath $resolved.Path -Destination $target -Recurse -Force
    Write-Host ("  installed skill {0} -> {1}" -f $ref, $target)
  }

  return $ok
}

if ($All -and -not [string]::IsNullOrWhiteSpace($Bot)) {
  Write-Host "ERROR: specify either -Bot <name> or -All, not both."
  exit 2
}
if ((-not $All) -and [string]::IsNullOrWhiteSpace($Bot)) {
  Write-Host "Usage: install.ps1 -Bot <name> [-Force]"
  Write-Host "       install.ps1 -All [-Force]"
  exit 2
}

$definitions = @(Find-BotDefinitions)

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
