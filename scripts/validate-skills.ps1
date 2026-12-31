[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

$errors = New-Object System.Collections.ArrayList
$warnings = New-Object System.Collections.ArrayList

function Add-ValidationError {
  param([string]$Message)
  [void]$errors.Add($Message)
}

function Add-ValidationWarning {
  param([string]$Message)
  [void]$warnings.Add($Message)
}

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

function Get-BotYamlFiles {
  $files = New-Object System.Collections.ArrayList

  $botsRoot = Join-Path $RepoRoot 'bots'
  if (Test-Path -LiteralPath $botsRoot) {
    Get-ChildItem -LiteralPath $botsRoot -Directory | ForEach-Object {
      if ($_.Name -eq '_template') { return }
      $yaml = Join-Path $_.FullName 'skills.yaml'
      if (Test-Path -LiteralPath $yaml) {
        [void]$files.Add($yaml)
      } else {
        Add-ValidationError ("bots/{0}: missing skills.yaml" -f $_.Name)
      }
    }
  }

  $domainsRoot = Join-Path $RepoRoot 'domains'
  if (Test-Path -LiteralPath $domainsRoot) {
    Get-ChildItem -LiteralPath $domainsRoot -Directory | ForEach-Object {
      $domainName = $_.Name
      $domainBots = Join-Path $_.FullName 'bots'
      if (Test-Path -LiteralPath $domainBots) {
        Get-ChildItem -LiteralPath $domainBots -Directory | ForEach-Object {
          $yaml = Join-Path $_.FullName 'skills.yaml'
          if (Test-Path -LiteralPath $yaml) {
            [void]$files.Add($yaml)
          } else {
            Add-ValidationError ("domains/{0}/bots/{1}: missing skills.yaml" -f $domainName, $_.Name)
          }
        }
      }
    }
  }

  return @($files)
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
      Error = "invalid skill reference '$Ref' (expected <source>/<name>)"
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
      Error = "unknown skill source '$source' in '$Ref' (expected mattpocock/, pstack/ or local/)"
    }
  }

  if (-not $dir) {
    return [pscustomobject]@{
      Ok    = $false
      Name  = $name
      Path  = $null
      Error = "skill not found: $Ref"
    }
  }

  if (-not (Test-Path -LiteralPath (Join-Path $dir 'SKILL.md'))) {
    return [pscustomobject]@{
      Ok    = $false
      Name  = $name
      Path  = $dir
      Error = "skill directory has no SKILL.md: $Ref ($dir)"
    }
  }

  return [pscustomobject]@{
    Ok    = $true
    Name  = $name
    Path  = $dir
    Error = $null
  }
}

function Test-SkillFrontmatter {
  param([string]$SkillMd)

  $lines = @(Get-Content -LiteralPath $SkillMd -Encoding UTF8)
  if ($lines.Count -lt 2) { return "SKILL.md is too short" }
  if ($lines[0].Trim() -ne '---') { return "SKILL.md must start with '---' frontmatter" }

  $end = -1
  for ($i = 1; $i -lt $lines.Count; $i++) {
    if ($lines[$i].Trim() -eq '---') {
      $end = $i
      break
    }
  }
  if ($end -lt 0) { return "SKILL.md frontmatter has no closing '---'" }

  $hasName = $false
  $hasDescription = $false
  for ($i = 1; $i -lt $end; $i++) {
    if ($lines[$i] -match '^name\s*:\s*\S') { $hasName = $true }
    if ($lines[$i] -match '^description\s*:\s*\S') { $hasDescription = $true }
  }

  if (-not $hasName) { return "SKILL.md frontmatter is missing 'name:'" }
  if (-not $hasDescription) { return "SKILL.md frontmatter is missing 'description:'" }
  return $null
}

function Read-StrictUtf8 {
  param([string]$Path)

  try {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $strict = New-Object System.Text.UTF8Encoding($false, $true)
    return $strict.GetString($bytes)
  } catch {
    return $null
  }
}

# 1. Validate every skill reference in bot definitions.
$yamlFiles = @(Get-BotYamlFiles)
if ($yamlFiles.Count -eq 0) {
  Add-ValidationError "no bot skills.yaml files found under bots/*/skills.yaml or domains/*/bots/*/skills.yaml"
}

$checkedSkills = @{}
$refToBots = @{}
foreach ($yaml in $yamlFiles) {
  $relYaml = $yaml.Substring($RepoRoot.Length).TrimStart('\')
  $botDir = Split-Path -Parent $yaml
  $botName = Split-Path -Leaf $botDir
  $refs = @(Read-SkillsYaml -Path $yaml)
  if ($refs.Count -eq 0) {
    Add-ValidationError ("{0}: skills list is empty" -f $relYaml)
    continue
  }

  foreach ($ref in $refs) {
    if (-not $refToBots.ContainsKey($ref)) {
      $refToBots[$ref] = New-Object System.Collections.ArrayList
    }
    if (@($refToBots[$ref]) -notcontains $botName) {
      [void]$refToBots[$ref].Add($botName)
    }

    $resolved = Resolve-SkillRef -Ref $ref
    if (-not $resolved.Ok) {
      Add-ValidationError ("{0}: {1}" -f $relYaml, $resolved.Error)
      continue
    }

    $key = $resolved.Path.ToLowerInvariant()
    if ($checkedSkills.ContainsKey($key)) { continue }
    $checkedSkills[$key] = $true

    $frontmatterError = Test-SkillFrontmatter -SkillMd (Join-Path $resolved.Path 'SKILL.md')
    if ($frontmatterError) {
      Add-ValidationError ("{0}: {1} ({2})" -f $relYaml, $frontmatterError, $resolved.Path.Substring($RepoRoot.Length).TrimStart('\'))
    }
  }

  # 1b. SOUL.md skill mentions must resolve to this bot's skills.yaml and to the repo.
  $soulPath = Join-Path $botDir 'SOUL.md'
  if (-not (Test-Path -LiteralPath $soulPath)) {
    Add-ValidationError ("{0}: missing SOUL.md" -f $relYaml)
  } else {
    $soulLines = @(Get-Content -LiteralPath $soulPath -Encoding UTF8)
    $sourceMap = @{ 'Matt Pocock' = 'mattpocock'; 'pstack' = 'pstack'; 'local' = 'local' }
    foreach ($soulLine in $soulLines) {
      # Fullwidth colon (\uFF1A) is used in the "installed skills" list.
      if ($soulLine -match '^\s*-\s*(Matt Pocock|pstack|local)\s*[\uFF1A:]\s*(.*)$') {
        $src = $sourceMap[$Matches[1]]
        $rest = $Matches[2].Trim()
        if ($rest -eq '' -or $rest -match '^[\s\u2014\u2013\u65E0-]+$') { continue }
        foreach ($part in ($rest -split '[,\uFF0C]')) {
          $skillName = $part.Trim()
          if ($skillName -eq '') { continue }
          $mentionRef = "{0}/{1}" -f $src, $skillName
          if (@($refs) -notcontains $mentionRef) {
            Add-ValidationError ("{0}: SOUL.md mentions '{1}' not declared in skills.yaml" -f $relYaml, $mentionRef)
          }
        }
      }
    }

    $soulRaw = ($soulLines -join "`n")
    foreach ($m in [regex]::Matches($soulRaw, '`((?:local|mattpocock|pstack)/[A-Za-z0-9_-]+)`')) {
      $mentionRef = $m.Groups[1].Value
      $resolvedMention = Resolve-SkillRef -Ref $mentionRef
      if (-not $resolvedMention.Ok) {
        Add-ValidationError ("{0}: SOUL.md references unresolvable skill '{1}': {2}" -f $relYaml, $mentionRef, $resolvedMention.Error)
      }
    }
  }
}

# 1c. Local skills: every skill directory has SKILL.md, no orphan local skill (warn).
$localRoot = Join-Path $RepoRoot 'shared\skills\local'
$localSkillDirs = @()
if (Test-Path -LiteralPath $localRoot) {
  $localSkillDirs = @(Get-ChildItem -LiteralPath $localRoot -Recurse -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') } |
    Sort-Object FullName)

  $localAllDirs = @(Get-ChildItem -LiteralPath $localRoot -Recurse -Directory -ErrorAction SilentlyContinue)
  foreach ($dir in $localAllDirs) {
    $isSkillDir = $false
    foreach ($sd in $localSkillDirs) {
      if ($sd.FullName -ieq $dir.FullName) { $isSkillDir = $true; break }
    }
    if ($isSkillDir) { continue }
    if ($dir.Parent.FullName -ieq $localRoot) { continue } # group directory (e.g. local/ops)
    $isAncestor = $false
    $isDescendant = $false
    foreach ($sd in $localSkillDirs) {
      if ($sd.FullName.StartsWith($dir.FullName + '\', [System.StringComparison]::OrdinalIgnoreCase)) { $isAncestor = $true }
      if ($dir.FullName.StartsWith($sd.FullName + '\', [System.StringComparison]::OrdinalIgnoreCase)) { $isDescendant = $true }
    }
    if ($isAncestor -or $isDescendant) { continue } # group-like dir or auxiliary dir inside a skill
    $relDir = $dir.FullName.Substring($RepoRoot.Length).TrimStart('\')
    Add-ValidationError ("local skill directory has no SKILL.md: {0}" -f $relDir)
  }

  $referencedLocalNames = @{}
  foreach ($ref in $refToBots.Keys) {
    if ($ref -match '^local/(.+)$') { $referencedLocalNames[$Matches[1]] = $true }
  }
  $onDemandLocalAllowlist = @('executor-adapter')
  $seenLocalNames = @{}
  foreach ($sd in $localSkillDirs) {
    $relDir = $sd.FullName.Substring($RepoRoot.Length).TrimStart('\')
    $nameKey = $sd.Name.ToLowerInvariant()
    if ($seenLocalNames.ContainsKey($nameKey)) {
      Add-ValidationError ("duplicate local skill name '{0}': {1}" -f $sd.Name, $relDir)
    }
    $seenLocalNames[$nameKey] = $true

    $skillKey = $sd.FullName.ToLowerInvariant()
    if (-not $checkedSkills.ContainsKey($skillKey)) {
      $fmError = Test-SkillFrontmatter -SkillMd (Join-Path $sd.FullName 'SKILL.md')
      if ($fmError) { Add-ValidationError ("{0}: {1}" -f $relDir, $fmError) }
    }

    if (-not $referencedLocalNames.ContainsKey($sd.Name)) {
      if ($onDemandLocalAllowlist -contains $sd.Name) {
        Add-ValidationWarning ("local skill '{0}' is not referenced by template bots (allowlisted on-demand skill: {1})" -f $sd.Name, $relDir)
      } else {
        Add-ValidationWarning ("orphan local skill not referenced by any bot skills.yaml: local/{0} ({1})" -f $sd.Name, $relDir)
      }
    }
  }
}

# 1d. Skill scripts: any skill directory with scripts/ is checked file by file:
#     script files exist, are strictly UTF-8 readable, and repo-authored local skill
#     scripts contain no hardcoded drive-letter absolute paths (regex [A-Za-z]:\).
#     Vendored upstream scripts are checked for existence and UTF-8 only: they are
#     read-only upstream copies and some contain regex/escape text that would
#     false-positive a raw drive-letter scan.
$sharedSkillsRoot = Join-Path $RepoRoot 'shared\skills'
if (Test-Path -LiteralPath $sharedSkillsRoot) {
  $allSkillDirs = @(Get-ChildItem -LiteralPath $sharedSkillsRoot -Recurse -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') } |
    Sort-Object FullName)
  $localPrefix = ($localRoot.TrimEnd('\', '/') + '\')
  $drivePathPattern = '[A-Za-z]:\\'
  $scriptFileCount = 0
  foreach ($skillDir in $allSkillDirs) {
    $scriptsDir = Join-Path $skillDir.FullName 'scripts'
    if (-not (Test-Path -LiteralPath $scriptsDir -PathType Container)) { continue }
    $scriptFiles = @(Get-ChildItem -LiteralPath $scriptsDir -Recurse -File -ErrorAction SilentlyContinue | Sort-Object FullName)
    if ($scriptFiles.Count -eq 0) {
      Add-ValidationError ("{0}: scripts directory has no script files" -f $scriptsDir.Substring($RepoRoot.Length).TrimStart('\'))
      continue
    }
    $isLocalSkill = $skillDir.FullName.StartsWith($localPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or ($skillDir.FullName -ieq $localRoot)
    foreach ($scriptFile in $scriptFiles) {
      $scriptFileCount++
      $relScript = $scriptFile.FullName.Substring($RepoRoot.Length).TrimStart('\')
      if (-not (Test-Path -LiteralPath $scriptFile.FullName -PathType Leaf)) {
        Add-ValidationError ("{0}: script file is missing" -f $relScript)
        continue
      }
      $text = Read-StrictUtf8 -Path $scriptFile.FullName
      if ($null -eq $text) {
        Add-ValidationError ("{0}: script is not readable as UTF-8" -f $relScript)
        continue
      }
      if (-not $isLocalSkill) { continue }
      $lineNo = 0
      foreach ($line in ($text -split "`n")) {
        $lineNo++
        if ($line -match $drivePathPattern) {
          Add-ValidationError ("{0}:{1}: script hardcodes a drive-letter absolute path" -f $relScript, $lineNo)
        }
      }
    }
  }
}

# 2. Validate upstream.lock.json and its pack/skill directories.
$lockPath = Join-Path $RepoRoot 'upstream.lock.json'
if (-not (Test-Path -LiteralPath $lockPath)) {
  Add-ValidationError "upstream.lock.json is missing"
} else {
  try {
    $lock = Get-Content -LiteralPath $lockPath -Raw -Encoding UTF8 | ConvertFrom-Json
  } catch {
    Add-ValidationError ("upstream.lock.json is not valid JSON: {0}" -f $_.Exception.Message)
    $lock = $null
  }

  if ($lock) {
    if (-not $lock.upstreams) {
      Add-ValidationError "upstream.lock.json: missing 'upstreams' object"
    } else {
      foreach ($packProp in $lock.upstreams.PSObject.Properties) {
        $packName = $packProp.Name
        $pack = $packProp.Value
        if (-not $pack.skills -or @($pack.skills).Count -eq 0) {
          Add-ValidationError ("upstream.lock.json: pack '{0}' has no skills" -f $packName)
          continue
        }
        foreach ($skill in @($pack.skills)) {
          $skillDir = Join-Path $RepoRoot ("shared\skills\upstream\{0}\{1}" -f $packName, $skill)
          if (-not (Test-Path -LiteralPath $skillDir -PathType Container)) {
            Add-ValidationError ("upstream.lock.json: missing skill directory shared/skills/upstream/{0}/{1}" -f $packName, $skill)
            continue
          }
          if (-not (Test-Path -LiteralPath (Join-Path $skillDir 'SKILL.md'))) {
            Add-ValidationError ("upstream.lock.json: skill directory has no SKILL.md: shared/skills/upstream/{0}/{1}" -f $packName, $skill)
          }
        }
      }
    }
  }
}

# 3. install.ps1 consumes skills.yaml for every bot; it must exist and parse cleanly.
$installPath = Join-Path $RepoRoot 'install.ps1'
if (-not (Test-Path -LiteralPath $installPath)) {
  Add-ValidationError "install.ps1 is missing"
} else {
  $parseTokens = $null
  $parseErrors = $null
  $null = [System.Management.Automation.Language.Parser]::ParseFile($installPath, [ref]$parseTokens, [ref]$parseErrors)
  if ($parseErrors) {
    foreach ($parseError in @($parseErrors)) {
      Add-ValidationError ("install.ps1: syntax error: {0}" -f $parseError.Message)
    }
  }
}

# 4. Duplicate skill matrix and owner report (read-only output).
$ownerMap = @{}
$ownerPath = Join-Path $RepoRoot 'docs\skill-owners.json'
if (Test-Path -LiteralPath $ownerPath) {
  try {
    $ownerJson = Get-Content -LiteralPath $ownerPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($ownerJson.owners) {
      foreach ($ownerProp in $ownerJson.owners.PSObject.Properties) {
        $ownerMap[$ownerProp.Name] = [string]$ownerProp.Value
      }
    }
  } catch {
    Add-ValidationError ("docs/skill-owners.json is not valid JSON: {0}" -f $_.Exception.Message)
  }
} else {
  Add-ValidationWarning "docs/skill-owners.json is missing; duplicate skills will show owner as (unassigned)"
}

Write-Output "Duplicate skill matrix and owners (read-only):"
$duplicateRefs = @($refToBots.Keys | Where-Object { @($refToBots[$_] | Sort-Object -Unique).Count -gt 1 } | Sort-Object)
foreach ($dupRef in $duplicateRefs) {
  $dupBots = @($refToBots[$dupRef] | Sort-Object -Unique)
  $owner = '(unassigned)'
  if ($ownerMap.ContainsKey($dupRef)) {
    $owner = $ownerMap[$dupRef]
    if ($dupBots -notcontains $owner) {
      Add-ValidationWarning ("owner '{0}' of duplicate skill '{1}' does not reference it in skills.yaml" -f $owner, $dupRef)
    }
  } else {
    Add-ValidationWarning ("duplicate skill has no owner mapping: {0}" -f $dupRef)
  }
  Write-Output ("  {0} x{1} owner={2} bots={3}" -f $dupRef, $dupBots.Count, $owner, ($dupBots -join ','))
}
Write-Output ("  duplicated refs: {0}" -f $duplicateRefs.Count)

if ($warnings.Count -gt 0) {
  foreach ($warn in $warnings) {
    Write-Output ("WARN: {0}" -f $warn)
  }
}

if ($errors.Count -gt 0) {
  Write-Output ("FAIL: {0} error(s)" -f $errors.Count)
  foreach ($err in $errors) {
    Write-Output ("ERROR: {0}" -f $err)
  }
  exit 1
}

Write-Output ("PASS: validated {0} bot definition(s), {1} referenced skill(s), upstream.lock.json, and install.ps1" -f $yamlFiles.Count, $checkedSkills.Count)
Write-Output ("SUMMARY: local skill dirs={0}; duplicated refs={1}; warnings={2}" -f $localSkillDirs.Count, $duplicateRefs.Count, $warnings.Count)
exit 0
