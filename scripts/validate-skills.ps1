[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

$errors = New-Object System.Collections.ArrayList

function Add-ValidationError {
  param([string]$Message)
  [void]$errors.Add($Message)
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

# 1. Validate every skill reference in bot definitions.
$yamlFiles = @(Get-BotYamlFiles)
if ($yamlFiles.Count -eq 0) {
  Add-ValidationError "no bot skills.yaml files found under bots/*/skills.yaml or domains/*/bots/*/skills.yaml"
}

$checkedSkills = @{}
foreach ($yaml in $yamlFiles) {
  $relYaml = $yaml.Substring($RepoRoot.Length).TrimStart('\')
  $refs = @(Read-SkillsYaml -Path $yaml)
  if ($refs.Count -eq 0) {
    Add-ValidationError ("{0}: skills list is empty" -f $relYaml)
    continue
  }

  foreach ($ref in $refs) {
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

if ($errors.Count -gt 0) {
  Write-Output ("FAIL: {0} error(s)" -f $errors.Count)
  foreach ($err in $errors) {
    Write-Output ("ERROR: {0}" -f $err)
  }
  exit 1
}

Write-Output ("PASS: validated {0} bot definition(s), {1} referenced skill(s), upstream.lock.json, and install.ps1" -f $yamlFiles.Count, $checkedSkills.Count)
exit 0
