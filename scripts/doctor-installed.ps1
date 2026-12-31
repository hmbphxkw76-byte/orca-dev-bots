[CmdletBinding()]
param(
  [string]$BotsRoot = (Join-Path $env:USERPROFILE '.orca\bots'),
  [switch]$FailOnDrift
)

# Read-only doctor: compare installed bot skills under <BotsRoot>\<instance>\skills
# against the repository template skills.yaml declarations. It never writes or deletes.

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

function Read-SkillsYaml {
  param([string]$Path)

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
  }

  return @($skills)
}

function Get-TemplateSkills {
  $result = @{}

  $searchRoots = @(
    @{ Path = (Join-Path $RepoRoot 'bots'); Nested = $false },
    @{ Path = (Join-Path $RepoRoot 'domains'); Nested = $true }
  )
  foreach ($root in $searchRoots) {
    if (-not (Test-Path -LiteralPath $root.Path)) { continue }
    if (-not $root.Nested) {
      Get-ChildItem -LiteralPath $root.Path -Directory | ForEach-Object {
        if ($_.Name -eq '_template') { return }
        $yaml = Join-Path $_.FullName 'skills.yaml'
        if (Test-Path -LiteralPath $yaml) {
          $result[$_.Name] = @(Read-SkillsYaml -Path $yaml)
        }
      }
    } else {
      Get-ChildItem -LiteralPath $root.Path -Directory | ForEach-Object {
        $domainBots = Join-Path $_.FullName 'bots'
        if (-not (Test-Path -LiteralPath $domainBots)) { return }
        Get-ChildItem -LiteralPath $domainBots -Directory | ForEach-Object {
          $yaml = Join-Path $_.FullName 'skills.yaml'
          if (Test-Path -LiteralPath $yaml) {
            $result[$_.Name] = @(Read-SkillsYaml -Path $yaml)
          }
        }
      }
    }
  }

  return $result
}

function Get-SkillName {
  param([string]$Ref)
  $idx = $Ref.LastIndexOf('/')
  if ($idx -ge 0 -and $idx -lt ($Ref.Length - 1)) { return $Ref.Substring($idx + 1) }
  return $Ref
}

$templateSkills = Get-TemplateSkills
$instanceMap = @(
  [pscustomobject]@{ Instance = '2-dev';     Templates = @('dev-bots');                    ExplicitSkills = @(); Note = 'dev-bots' },
  [pscustomobject]@{ Instance = '3-plan';    Templates = @('lead-bots', 'architect-bots'); ExplicitSkills = @(); Note = 'lead-bots + architect-bots extension' },
  [pscustomobject]@{ Instance = '4-review';  Templates = @('review-bots');                 ExplicitSkills = @(); Note = 'review-bots' },
  [pscustomobject]@{ Instance = '5-security'; Templates = @('security-bots');              ExplicitSkills = @(); Note = 'security-bots' },
  [pscustomobject]@{ Instance = '6-qa';      Templates = @('qa-bots');                     ExplicitSkills = @(); Note = 'qa-bots' },
  [pscustomobject]@{ Instance = '7-devops';  Templates = @('devops-bots');                 ExplicitSkills = @(); Note = 'devops-bots' },
  [pscustomobject]@{ Instance = '8-paw';     Templates = @();                              ExplicitSkills = @('local/bot-handoff-protocol', 'local/status-brief', 'local/executor-adapter'); Note = 'thin adapter protocol skills' }
)

$mappedNames = @{}
foreach ($m in $instanceMap) { $mappedNames[$m.Instance.ToLowerInvariant()] = $true }

$totalOk = 0
$totalDrift = 0
$totalMissingHome = 0

Write-Output ("doctor-installed: repo={0}" -f $RepoRoot)
Write-Output ("doctor-installed: botsRoot={0} (read-only, no files will be modified)" -f $BotsRoot)
if (-not (Test-Path -LiteralPath $BotsRoot)) {
  Write-Output ("ERROR: bots root not found: {0}" -f $BotsRoot)
  exit 1
}

foreach ($item in $instanceMap) {
  $expected = [ordered]@{}
  foreach ($tpl in $item.Templates) {
    if (-not $templateSkills.ContainsKey($tpl)) {
      Write-Output ("ERROR: [{0}] template bot not found in repo: {1}" -f $item.Instance, $tpl)
      $totalDrift++
      continue
    }
    foreach ($ref in @($templateSkills[$tpl])) {
      $name = Get-SkillName -Ref $ref
      if (-not $expected.Contains($name)) { $expected[$name] = $ref }
    }
  }
  foreach ($ref in @($item.ExplicitSkills)) {
    $name = Get-SkillName -Ref $ref
    if (-not $expected.Contains($name)) { $expected[$name] = $ref }
  }

  $botHome = Join-Path $BotsRoot $item.Instance
  $skillsDir = Join-Path $botHome 'skills'
  $header = "=== {0} <- {1} ({2}; expected={3})" -f $item.Instance, (($item.Templates -join '+') -replace '^$', 'adapter-skeleton'), $item.Note, $expected.Count

  if (-not (Test-Path -LiteralPath $botHome)) {
    Write-Output ($header + " MISSING_BOT_HOME")
    $totalMissingHome++
    continue
  }
  if (-not (Test-Path -LiteralPath $skillsDir)) {
    Write-Output ($header + " MISSING_SKILLS_DIR")
    $totalDrift++
    continue
  }

  $actual = [ordered]@{}
  $actualDirs = @(Get-ChildItem -LiteralPath $skillsDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
  foreach ($d in $actualDirs) {
    $markerPath = Join-Path $d.FullName '.installed-from'
    $markerRef = $null
    if (Test-Path -LiteralPath $markerPath) {
      $raw = Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8
      if ($raw) {
        $trimmed = ([string]$raw).Trim()
        if ($trimmed -ne '') { $markerRef = $trimmed }
      }
    }
    $actual[$d.Name] = $markerRef
  }

  $lines = New-Object System.Collections.ArrayList
  $drift = 0

  foreach ($name in $expected.Keys) {
    $expectedRef = $expected[$name]
    if (-not $actual.Contains($name)) {
      [void]$lines.Add(("  MISSING    {0} (expected from {1})" -f $name, $expectedRef))
      $drift++
      continue
    }
    $actualRef = $actual[$name]
    if (-not $actualRef) {
      [void]$lines.Add(("  NO_MARKER  {0} (expected {1}; directory exists but .installed-from is missing)" -f $name, $expectedRef))
      $drift++
    } elseif ($actualRef -ne $expectedRef) {
      [void]$lines.Add(("  MISMATCH   {0}: installed-from={1} expected={2}" -f $name, $actualRef, $expectedRef))
      $drift++
    }
  }

  foreach ($name in $actual.Keys) {
    if ($expected.Contains($name)) { continue }
    $actualRef = $actual[$name]
    $markerText = if ($actualRef) { $actualRef } else { '(no marker)' }
    [void]$lines.Add(("  EXTRA      {0} (installed-from: {1}) [instance increment or undeclared skill]" -f $name, $markerText))
    $drift++
  }

  if ($drift -eq 0) {
    Write-Output ($header + " OK")
    $totalOk++
  } else {
    Write-Output ($header + (" DRIFT={0} (expected={1}, actual={2})" -f $drift, $expected.Count, $actual.Count))
    foreach ($line in $lines) { Write-Output $line }
    $totalDrift++
  }
}

$unmapped = @()
Get-ChildItem -LiteralPath $BotsRoot -Directory | Sort-Object Name | ForEach-Object {
  if (-not $mappedNames.ContainsKey($_.Name.ToLowerInvariant())) { $unmapped += $_.Name }
}
if ($unmapped.Count -gt 0) {
  Write-Output ("Unmapped bot homes (not compared): {0}" -f ($unmapped -join ', '))
}

Write-Output ("Doctor summary: instances={0}, ok={1}, drift={2}, missingBotHome={3}; read-only, nothing modified" -f $instanceMap.Count, $totalOk, $totalDrift, $totalMissingHome)
if ($FailOnDrift -and ($totalDrift -gt 0 -or $totalMissingHome -gt 0)) { exit 1 }
exit 0
