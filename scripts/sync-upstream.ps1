[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('mattpocock', 'pstack', 'all')]
  [string]$Pack,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir
$LockPath = Join-Path $RepoRoot 'upstream.lock.json'

if (-not (Test-Path -LiteralPath $LockPath)) {
  Write-Host "ERROR: upstream.lock.json not found at $LockPath"
  exit 1
}

$lock = Get-Content -LiteralPath $LockPath -Raw -Encoding UTF8 | ConvertFrom-Json
$packs = @()
if ($Pack -eq 'all') {
  $packs = @('mattpocock', 'pstack')
} else {
  $packs = @($Pack)
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'orca-dev-bots-upstream'
if (-not (Test-Path -LiteralPath $tempRoot)) {
  New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
}

function Invoke-Git {
  param([string[]]$Arguments)

  $ErrorActionPreference = 'Continue'
  $output = & git @Arguments 2>&1
  $code = $LASTEXITCODE
  foreach ($line in $output) {
    Write-Host ("  {0}" -f $line)
  }
  if ($code -ne 0) {
    throw ("git {0} failed with exit code {1}" -f ($Arguments -join ' '), $code)
  }
}

function Update-UpstreamClone {
  param(
    [string]$RepoUrl,
    [string]$Dir
  )

  if (Test-Path -LiteralPath $Dir) {
    if (Test-Path -LiteralPath (Join-Path $Dir '.git')) {
      Write-Host ("Fetching upstream: {0}" -f $RepoUrl)
      Invoke-Git -Arguments @('-C', $Dir, 'fetch', '--depth', '1', 'origin')
      Invoke-Git -Arguments @('-C', $Dir, 'reset', '--hard', 'FETCH_HEAD')
      return
    }
    Remove-Item -LiteralPath $Dir -Recurse -Force
  }

  Write-Host ("Cloning upstream: {0}" -f $RepoUrl)
  Invoke-Git -Arguments @('clone', '--depth', '1', $RepoUrl, $Dir)
}

function Find-UpstreamSkillDir {
  param(
    [string]$RepoDir,
    [string]$Name
  )

  $direct = Join-Path $RepoDir ("skills\{0}" -f $Name)
  if (Test-Path -LiteralPath (Join-Path $direct 'SKILL.md')) {
    return $direct
  }

  $skillsRoot = Join-Path $RepoDir 'skills'
  if (Test-Path -LiteralPath $skillsRoot) {
    $hit = Get-ChildItem -LiteralPath $skillsRoot -Recurse -Directory -ErrorAction SilentlyContinue |
      Where-Object {
        $_.Name -eq $Name -and (Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md'))
      } |
      Sort-Object FullName |
      Select-Object -First 1
    if ($hit) { return $hit.FullName }
  }

  return $null
}

function Get-FileHashMap {
  param([string]$Root)

  $map = @{}
  if (-not (Test-Path -LiteralPath $Root)) { return $map }

  $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')
  Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force | ForEach-Object {
    $rel = $_.FullName.Substring($rootFull.Length + 1)
    $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    $map[$rel] = $hash
  }
  return $map
}

$lockChanged = $false

foreach ($packName in $packs) {
  $packInfo = $lock.upstreams.$packName
  if (-not $packInfo) {
    Write-Host ("ERROR: pack '{0}' not found in upstream.lock.json" -f $packName)
    exit 1
  }

  Write-Host ("== {0} ({1}) ==" -f $packName, $packInfo.repo)
  $cloneDir = Join-Path $tempRoot ("upstream-" + $packName)

  try {
    Update-UpstreamClone -RepoUrl ([string]$packInfo.repo) -Dir $cloneDir
  } catch {
    Write-Host ("ERROR: {0}" -f $_.Exception.Message)
    exit 1
  }

  $newCommit = ([string](& git -C $cloneDir rev-parse HEAD | Select-Object -First 1)).Trim()
  Write-Host ("Upstream commit: {0} (locked: {1})" -f $newCommit, $packInfo.commit)

  $packChanged = $false
  if ($packInfo.commit -ne $newCommit) {
    Write-Host ("  lock commit differs: {0} -> {1}" -f $packInfo.commit, $newCommit)
    $packChanged = $true
    if (-not $DryRun) {
      $packInfo.commit = $newCommit
    }
  }

  foreach ($skill in @($packInfo.skills)) {
    $src = Find-UpstreamSkillDir -RepoDir $cloneDir -Name ([string]$skill)
    $dst = Join-Path $RepoRoot ("shared\skills\upstream\{0}\{1}" -f $packName, $skill)

    if (-not $src) {
      Write-Host ("  [{0}] not found in upstream; keeping existing vendored copy" -f $skill)
      continue
    }

    $srcMap = Get-FileHashMap -Root $src
    $dstMap = Get-FileHashMap -Root $dst

    $diffLines = New-Object System.Collections.ArrayList
    foreach ($rel in ($srcMap.Keys | Sort-Object)) {
      if (-not $dstMap.ContainsKey($rel)) {
        [void]$diffLines.Add(("    + {0}" -f $rel))
      } elseif ($dstMap[$rel] -ne $srcMap[$rel]) {
        [void]$diffLines.Add(("    ~ {0}" -f $rel))
      }
    }
    foreach ($rel in ($dstMap.Keys | Sort-Object)) {
      if (-not $srcMap.ContainsKey($rel)) {
        [void]$diffLines.Add(("    - {0}" -f $rel))
      }
    }

    if ($diffLines.Count -eq 0) { continue }

    $packChanged = $true
    Write-Host ("  [{0}] {1} file difference(s)" -f $skill, $diffLines.Count)
    foreach ($line in $diffLines) {
      Write-Host $line
    }

    if (-not $DryRun) {
      if (Test-Path -LiteralPath $dst) {
        Remove-Item -LiteralPath $dst -Recurse -Force
      }
      $parent = Split-Path -Parent $dst
      if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
      }
      Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
    }
  }

  if (-not $DryRun) {
    $licenseSrc = Join-Path $cloneDir 'LICENSE'
    if (Test-Path -LiteralPath $licenseSrc) {
      $licenseDst = Join-Path $RepoRoot ("shared\skills\upstream\{0}\LICENSE" -f $packName)
      $licenseChanged = $true
      if (Test-Path -LiteralPath $licenseDst) {
        if ((Get-FileHash -LiteralPath $licenseSrc -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $licenseDst -Algorithm SHA256).Hash) {
          $licenseChanged = $false
        }
      }
      if ($licenseChanged) {
        Copy-Item -LiteralPath $licenseSrc -Destination $licenseDst -Force
        $packChanged = $true
        Write-Host "  updated LICENSE"
      }
    }
  }

  if (-not $packChanged) {
    Write-Host "  no changes"
  }
  if ($packChanged) {
    $lockChanged = $true
  }
}

if ($DryRun) {
  Write-Host "Dry run complete; no files changed."
  exit 0
}

if ($lockChanged) {
  $ordered = [ordered]@{
    generatedAt = (Get-Date -Format 'yyyy-MM-dd')
    upstreams   = [ordered]@{}
  }
  foreach ($packName in @('mattpocock', 'pstack')) {
    $src = $lock.upstreams.$packName
    $ordered.upstreams[$packName] = [ordered]@{
      repo         = [string]$src.repo
      license      = [string]$src.license
      commit       = [string]$src.commit
      skills       = @($src.skills | ForEach-Object { [string]$_ })
      fallbackUsed = @($src.fallbackUsed | ForEach-Object { [string]$_ })
    }
  }

  $json = $ordered | ConvertTo-Json -Depth 8
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($LockPath, $json + "`n", $utf8NoBom)

  Write-Host ("Updated upstream.lock.json (generatedAt={0})." -f $ordered.generatedAt)
  Write-Host "Review the diff (including THIRD-PARTY-NOTICES.md), then commit manually:"
  Write-Host "  git add shared/skills/upstream upstream.lock.json THIRD-PARTY-NOTICES.md"
  Write-Host "  git commit -m 'chore: sync upstream skills'"
} else {
  Write-Host "Already up to date; nothing to commit."
}

exit 0
