---
name: env-setup
description: "Inspect, install, configure, or uninstall Node.js, Python, and PowerShell environments on macOS and Windows. Distinguishes protected executor-managed runtimes from system/user installations. Use for environment inventory/version/path questions, install/setup/configuration, uninstall/removal requests, npm/pip mirrors, or command-not-found errors involving node/python/npm/pnpm/pwsh."
---

# Environment Setup — Install Node.js, Python & PowerShell

## Step 0: Check Managed Runtimes First (MANDATORY)

If your executor exposes managed runtimes via environment variables (e.g. `<EXECUTOR>_MANAGED_NODE`, `<EXECUTOR>_MANAGED_PYTHON`, and `<EXECUTOR>_MANAGED_POWERSHELL`), check them **independently**. For each non-empty variable, verify that its path exists and run that exact executable (`--version` for Node/Python; `-NoProfile -Command '$PSVersionTable.PSVersion.ToString()'` for PowerShell). If it succeeds, report the managed runtime as ready and skip that runtime's system installation and restart requirement, but continue system detection when the user asks for an inventory, comparison, or uninstall so both installations are visible. If the variable is set but its path is missing or the version command fails, explicitly report the managed runtime as damaged, then continue with the system fallback for that runtime only. If a variable is unset, use the existing system flow for that runtime. Never require all three managed runtimes to succeed together.

## Managed Runtime Inventory & Uninstall Guard (MANDATORY)

- Treat every executable identified by `<EXECUTOR>_MANAGED_*` as a protected executor application component, not as a normal system/user installation.
- For environment inventory questions, report managed and system/user installations separately. For each, show source (`executor managed` vs system manager such as nvm/uv/MSI), version, exact executable path, and which one the Agent shell uses. Never report only the system copy when a managed copy exists.
- Never delete a managed executable or any parent runtime directory, never invoke an uninstaller against it, and never provide commands that would remove it. Do not use recursive deletion as a substitute for uninstalling.
- If the user asks to uninstall/remove Node, Python, or PowerShell and a managed copy exists, first issue a prominent warning: it is a protected executor-managed runtime; removing it independently is unsupported and would break executor capabilities and dependent Skills. State that it will not be removed.
- A distinct system/user installation may still be uninstalled, but first identify and display its exact path and installer/manager, clearly state that the managed copy will remain, and obtain explicit confirmation before executing the uninstall.
- Do not claim that a generic installer can restore a managed runtime. Managed runtimes are restored only by repairing/reinstalling/updating the executor or by its own runtime preparation flow.

**Flow**: detect → skip or install → verify → prompt restart → ask about registries. Strictly linear, never jump backwards.

**IMPORTANT: Execute each step as a separate command** — do NOT chain download + install + verify into one block. Split into individual tool calls (e.g. download → install → verify) so the user sees progress at each stage instead of waiting with no feedback.

## Key Constraints

- Agent shell is **fresh non-interactive** — does NOT source `~/.zshrc` / `~/.bashrc`.
- **Detect by file path**, not `node -v` / `python3 --version` (PATH is incomplete).
- After install, user must **restart the executor application** for PATH to take effect.
- If existing nvm/fnm/volta/pyenv/conda found, use that instead of reinstalling.
- nvm and uv are **zero-privilege** (no sudo/admin). They don't affect system installs.
- On failure: try fallback **once**, then **stop and report**. Never retry in a loop.

## China Mirrors

| Target             | Mirror URL                                                                                                      | Env/Config                                              |
| ------------------ | --------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| nvm script (macOS) | `https://gitee.com/mirrors/nvm/raw/v0.40.3/install.sh`                                                          | fallback to GitHub                                      |
| Node.js binary     | `https://npmmirror.com/mirrors/node/`                                                                           | `NVM_NODEJS_ORG_MIRROR` / `node_mirror` in settings.txt |
| Python binary      | `https://registry.npmmirror.com/-/binary/python-build-standalone/`                                              | `UV_PYTHON_INSTALL_MIRROR`                              |
| pip packages       | `https://pypi.tuna.tsinghua.edu.cn/simple`                                                                      | `pip config set global.index-url`                       |
| PowerShell MSI/ZIP | `https://mirrors.tuna.tsinghua.edu.cn/github-release/PowerShell/PowerShell/v{VER}%20Release%20of%20PowerShell/` | direct download, fallback to GitHub                     |

> If your organization provides additional internal mirrors (npm/pip/PowerShell binaries), see the [Mirror Configuration (Optional)](#mirror-configuration-optional) section below.

## Step 1: Detect Installed Tools (MANDATORY)

### macOS / Linux

```bash
echo "=== Node.js Detection ==="
NVM_NODE_DIR="$HOME/.nvm/versions/node"
NODE_FOUND=""
if [ -d "$NVM_NODE_DIR" ]; then
  NVM_LATEST=$(ls -d "$NVM_NODE_DIR"/v* 2>/dev/null | sort -t. -k1,1 -k2,2n -k3,3n | tail -1)
  [ -n "$NVM_LATEST" ] && [ -x "$NVM_LATEST/bin/node" ] && NODE_FOUND="$NVM_LATEST/bin/node" && echo "Found (nvm): $NODE_FOUND → $($NODE_FOUND --version)"
fi
[ -z "$NODE_FOUND" ] && [ -x "$HOME/.volta/bin/node" ] && NODE_FOUND="$HOME/.volta/bin/node" && echo "Found (volta): $NODE_FOUND → $($NODE_FOUND --version)"
[ -z "$NODE_FOUND" ] && [ -x "$HOME/.local/share/fnm/aliases/default/bin/node" ] && NODE_FOUND="$HOME/.local/share/fnm/aliases/default/bin/node" && echo "Found (fnm): $NODE_FOUND → $($NODE_FOUND --version)"
for p in /opt/homebrew/bin/node /usr/local/bin/node; do
  [ -z "$NODE_FOUND" ] && [ -x "$p" ] && NODE_FOUND="$p" && echo "Found (system): $NODE_FOUND → $($NODE_FOUND --version)"
done
[ -z "$NODE_FOUND" ] && echo "Node.js: NOT FOUND"

PNPM_FOUND=""
[ -n "$NODE_FOUND" ] && [ -x "$(dirname "$NODE_FOUND")/pnpm" ] && PNPM_FOUND="$(dirname "$NODE_FOUND")/pnpm"
[ -z "$PNPM_FOUND" ] && [ -x "$HOME/.local/bin/pnpm" ] && PNPM_FOUND="$HOME/.local/bin/pnpm"
[ -n "$PNPM_FOUND" ] && echo "pnpm: $($PNPM_FOUND --version 2>/dev/null)" || echo "pnpm: NOT FOUND"

echo ""
echo "=== Python Detection ==="
PYTHON_FOUND=""
UV_BIN="$HOME/.local/bin/uv"
if [ -x "$UV_BIN" ]; then
  echo "uv: $($UV_BIN --version 2>/dev/null)"
  UV_PYTHON=$($UV_BIN python find 2>/dev/null)
  [ -n "$UV_PYTHON" ] && [ -x "$UV_PYTHON" ] && PYTHON_FOUND="$UV_PYTHON" && echo "Found (uv): $PYTHON_FOUND → $($PYTHON_FOUND --version)"
fi
if [ -z "$PYTHON_FOUND" ]; then
  for p in /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
    [ -x "$p" ] && PYTHON_FOUND="$p" && echo "Found (system): $PYTHON_FOUND → $($PYTHON_FOUND --version)" && break
  done
fi
[ -z "$PYTHON_FOUND" ] && echo "Python: NOT FOUND"
```

### Windows (PowerShell)

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
Write-Host "=== Node.js ===" ; node -v 2>$null ; if (!$?) { Write-Host "NOT FOUND" }
Write-Host "=== pnpm ===" ; pnpm -v 2>$null ; if (!$?) { Write-Host "NOT FOUND" }
Write-Host "=== Python ===" ; python --version 2>$null ; if (!$?) { Write-Host "NOT FOUND" }
Write-Host "=== uv ===" ; uv --version 2>$null ; if (!$?) { Write-Host "NOT FOUND" }
```

### Decision

- Node.js found **≥ 18** → skip. Python found **≥ 3.8** → skip. pnpm found → skip.
- `uv python find` is the primary Python detection (uv doesn't create a `python3` symlink).
- Only install what is missing or too old.

## Step 2: Install Node.js via nvm

### macOS / Linux

**Step A — Install nvm** (run as one command):

```bash
export NVM_DIR="$HOME/.nvm"
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
  curl -o- https://gitee.com/mirrors/nvm/raw/v0.40.3/install.sh | bash \
    || curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
fi
```

**Step B — Install Node.js LTS** (separate command so user sees download progress):

```bash
export NVM_DIR="$HOME/.nvm" && . "$NVM_DIR/nvm.sh"
export NVM_NODEJS_ORG_MIRROR=https://npmmirror.com/mirrors/node/
nvm install --lts
nvm alias default node
```

**Step C — Install pnpm** (separate command):

```bash
export NVM_DIR="$HOME/.nvm" && . "$NVM_DIR/nvm.sh"
command -v pnpm >/dev/null 2>&1 || npm install -g pnpm
```

**Verify** (check binary on disk, not `node -v`):

```bash
NVM_LATEST=$(ls -d "$HOME/.nvm/versions/node"/v* 2>/dev/null | sort -t. -k1,1 -k2,2n -k3,3n | tail -1)
if [ -n "$NVM_LATEST" ] && [ -x "$NVM_LATEST/bin/node" ]; then
  echo "✅ Node.js: $($NVM_LATEST/bin/node --version) at $NVM_LATEST/bin/node"
else
  echo "❌ Node.js install FAILED"; exit 1
fi
```

**Use in subsequent commands** — prepend PATH each time:

```bash
NVM_LATEST=$(ls -d "$HOME/.nvm/versions/node"/v* 2>/dev/null | sort -t. -k1,1 -k2,2n -k3,3n | tail -1)
export PATH="$NVM_LATEST/bin:$PATH"
```

### Windows (PowerShell)

**Step A — Download & extract nvm-windows** (run as one command):

```powershell
$nvmDir = "$env:APPDATA\nvm"
$nvmSymlink = "$env:APPDATA\nvm\nodejs"
if (!(Test-Path "$nvmDir\nvm.exe")) {
    $nvmZip = "$env:TEMP\nvm-noinstall.zip"
    Write-Host "Downloading nvm-windows..."
    Invoke-WebRequest -Uri "https://github.com/coreybutler/nvm-windows/releases/download/1.2.2/nvm-noinstall.zip" -OutFile $nvmZip
    Write-Host "Extracting..."
    New-Item -ItemType Directory -Force -Path $nvmDir | Out-Null
    Expand-Archive -Path $nvmZip -DestinationPath $nvmDir -Force
    Remove-Item $nvmZip
    Write-Host "nvm-windows installed to $nvmDir"
} else { Write-Host "nvm-windows already installed" }
@("root: $nvmDir", "path: $nvmSymlink", "node_mirror: https://npmmirror.com/mirrors/node/") | Set-Content "$nvmDir\settings.txt"
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
$newPaths = @($nvmSymlink, $nvmDir) | Where-Object { $userPath -notlike "*$_*" }
if ($newPaths) { [Environment]::SetEnvironmentVariable("Path", ($newPaths -join ";") + ";$userPath", "User") }
```

**Step B — Install Node.js LTS** (separate command — downloads Node binary, may take a while):

```powershell
$nvmDir = "$env:APPDATA\nvm"
$nvmSymlink = "$env:APPDATA\nvm\nodejs"
$env:Path = "$nvmSymlink;$nvmDir;$env:Path"
nvm install lts
nvm use lts
```

**Step C — Install pnpm** (separate command):

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
if (!(Get-Command pnpm -ErrorAction SilentlyContinue)) { npm install -g pnpm }
```

**Use in subsequent commands**: `$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")`

## Step 3: Install Python via uv

### macOS / Linux

**Step A — Install uv** (run as one command):

```bash
export PATH="$HOME/.local/bin:$PATH"
if ! command -v uv >/dev/null 2>&1; then
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
fi
uv --version
```

**Step B — Install Python via uv** (separate command — downloads Python binary):

```bash
export PATH="$HOME/.local/bin:$PATH"

# 持久化 python-install-mirror 到 ~/.config/uv/uv.toml（跨重启生效；grep -q 保证幂等）
UV_CONFIG="$HOME/.config/uv/uv.toml"
mkdir -p "$(dirname "$UV_CONFIG")"
grep -q 'python-install-mirror' "$UV_CONFIG" 2>/dev/null || \
  printf '\npython-install-mirror = "https://registry.npmmirror.com/-/binary/python-build-standalone/"\n' >> "$UV_CONFIG"

# 同时设当前进程，本次立即生效
export UV_PYTHON_INSTALL_MIRROR="https://registry.npmmirror.com/-/binary/python-build-standalone/"
# --force 覆盖上次残留（残留旧二进制会让 uv 只 warning 且 uv python find 返回空）
uv python install --force
```

**Step C — Configure pip mirror** (separate command):

```bash
export PATH="$HOME/.local/bin:$PATH"

# 持久化 pip 索引源到 ~/.config/uv/uv.toml（uv 官方格式为 [[index]] 数组，非 index-url=）
UV_CONFIG="$HOME/.config/uv/uv.toml"
mkdir -p "$(dirname "$UV_CONFIG")"
grep -q '\[\[index\]\]' "$UV_CONFIG" 2>/dev/null || cat >> "$UV_CONFIG" << 'EOF'

[[index]]
url = "https://pypi.tuna.tsinghua.edu.cn/simple"
default = true

[[index]]
url = "https://pypi.org/simple"

[[index]]
url = "https://mirrors.cloud.tencent.com/pypi/simple"
EOF
```

**Verify** (use `uv python find`, not `python3 --version`):

```bash
export PATH="$HOME/.local/bin:$PATH"
UV_PYTHON=$(uv python find 2>/dev/null)
[ -n "$UV_PYTHON" ] && [ -x "$UV_PYTHON" ] && echo "✅ Python: $($UV_PYTHON --version)" || echo "❌ Python install FAILED"
```

**Use in subsequent commands**: `export PATH="$HOME/.local/bin:$PATH"` then `uv run python` or `$(uv python find)`.

**Last resort** (if uv + npmmirror both fail): direct installer from `https://www.python.org/downloads/` — macOS `.pkg` (requires sudo), Windows `.exe` (run with `/quiet InstallAllUsers=0 PrependPath=1`).

### Windows (PowerShell)

**Step A — Install uv** (run as one command):

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
if (!(Get-Command uv -ErrorAction SilentlyContinue)) {
    # 直连 astral.sh（实测代理 ghproxy/gitmirror 在国内网络多不可达、反成负收益）。
    # 5s 超时快速失败 → catch 走 iex 兜底（irm|iex 用 PowerShell 内置下载路线，兼容边缘网络）。
    $tempScript = "$env:TEMP\uv_install.ps1"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Write-Host "正在安装 uv（直连 astral.sh）..."
        Invoke-WebRequest -Uri "https://astral.sh/uv/install.ps1" -OutFile $tempScript -UseBasicParsing -TimeoutSec 5
        & $tempScript
    } catch {
        Write-Host "直连失败，启用 iex 兜底..."
        powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
    } finally {
        Remove-Item $tempScript -Force -ErrorAction SilentlyContinue
        $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
    }
}
uv --version
```

**Step B — Install Python via uv** (separate command — downloads Python binary):

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")

# 持久化 python-install-mirror 到 %APPDATA%\uv\uv.toml（跨应用 / 终端重启生效）
$uvConfigDir = "$env:APPDATA\uv"
$uvConfigFile = "$uvConfigDir\uv.toml"
New-Item -ItemType Directory -Force -Path $uvConfigDir | Out-Null
$existing = if (Test-Path $uvConfigFile) { Get-Content $uvConfigFile -Raw } else { "" }
if ($existing -notmatch 'python-install-mirror') {
    Add-Content -Path $uvConfigFile -Value "`npython-install-mirror = ""https://registry.npmmirror.com/-/binary/python-build-standalone/"""
    Write-Host "已写入 python-install-mirror -> $uvConfigFile"
}

# 同时设当前进程，本次立即生效
$env:UV_PYTHON_INSTALL_MIRROR = "https://registry.npmmirror.com/-/binary/python-build-standalone/"
# --force 覆盖上次残留的 python3.14.exe（残留会让 uv 只 warning 且 uv python find 返回空）
uv python install --force
```

**Step C — Configure pip mirror & fix PATH** (separate command):

```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")

# 持久化 pip 索引源到 %APPDATA%\uv\uv.toml（uv 官方格式为 [[index]] 数组，非 index-url=）
$uvConfigDir = "$env:APPDATA\uv"
$uvConfigFile = "$uvConfigDir\uv.toml"
New-Item -ItemType Directory -Force -Path $uvConfigDir | Out-Null
$existing = if (Test-Path $uvConfigFile) { Get-Content $uvConfigFile -Raw } else { "" }
if ($existing -notmatch '\[\[index\]\]') {
    # 主源清华(default) → fallback 官方 PyPI → 腾讯；某源 403 时 uv 自动尝试下一个
    $indexBlock = @"

[[index]]
url = "https://pypi.tuna.tsinghua.edu.cn/simple"
default = true

[[index]]
url = "https://pypi.org/simple"

[[index]]
url = "https://mirrors.cloud.tencent.com/pypi/simple"
"@
    Add-Content -Path $uvConfigFile -Value $indexBlock
    Write-Host "已写入 [[index]] 源 -> $uvConfigFile"
}
# uv doesn't add Python to PATH on Windows — fix it
$uvPython = uv python find 2>$null
if ($uvPython) {
    $pyDir = Split-Path $uvPython
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$pyDir*") {
        [Environment]::SetEnvironmentVariable("Path", "$pyDir;$userPath", "User")
    }
    $env:Path = "$pyDir;$env:Path"
}
```

**Verify (Windows)**: `$env:Path = ...(refresh)...` then `uv run python --version` and `python --version`.

**Use in subsequent commands (Windows)**: refresh PATH then `python` or `uv run python`.

## Step 4: Post-install — Prompt Restart

After **any** successful install (Node.js, Python, and/or PowerShell), always tell the user:

> ✅ 安装完成！请**重启 Agent 宿主应用**（完全退出后重新打开）让环境变量生效。
>
> - macOS/Linux 独立终端：运行 `source ~/.zshrc` 或新开窗口
> - Windows 独立终端：新开一个 PowerShell 窗口

## Step 5: Mirror Configuration (Optional)

Tsinghua pip mirror is already configured (see Step 3). Public defaults are in effect:

- npm: `https://registry.npmjs.org/` (no config needed)
- pip: Tsinghua mirror configured in Step 3
- PowerShell: GitHub releases (used by Step 6 with Tsinghua fallback)

## Step 6: Install PowerShell 7 (Windows only)

PS7 (`pwsh.exe`) coexists with built-in 5.1 — never remove 5.1. **必须用 MSI 安装**：Agent CLI 只识别 `C:\Program Files\PowerShell\7\pwsh.exe`；winget 默认装的 MSIX 版位于 `WindowsApps\` 会被 CLI 忽略。MSI 需要一次 UAC 确认。

**版本选择（基于 Win10 CET 兼容性）** — Step B 自动按 OS build 选版本：

| OS build                       | 版本           | 原因                                              |
| ------------------------------ | -------------- | ------------------------------------------------- |
| ≥ 19045（Win11 / Win10 22H2+） | **7.6.0**      | 最新稳定                                          |
| < 19045（Win10 21H2 及更早）   | **7.2.24 LTS** | 基于 .NET 6，无 CET-IBT 指令，规避 `#CP` 启动崩溃 |

### Detect

```powershell
$pwshMsiPath = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
$pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
if (Test-Path $pwshMsiPath) {
    Write-Host "PowerShell 7: MSI install at $pwshMsiPath ($(& $pwshMsiPath -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>$null))"
} elseif ($pwshCmd -and $pwshCmd.Source -like '*WindowsApps*') {
    Write-Host "PowerShell 7: MSIX_ONLY ($($pwshCmd.Source)) — CLI 无法识别，需改装 MSI"
} elseif ($pwshCmd) {
    Write-Host "PowerShell 7: $(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>$null) at $($pwshCmd.Source)"
} else {
    Write-Host "PowerShell 7: NOT FOUND"
}
```

**Decision**：MSI 已装且 ≥ 7.2 → skip；`MSIX_ONLY` → Step A 先卸 MSIX，再 B+C；`NOT FOUND` → 直接 B+C。

### Install (MSI — requires UAC)

**Step A — Uninstall MSIX**（仅 Detect 显示 `MSIX_ONLY` 时执行）：

```powershell
if ((Get-Command winget -ErrorAction SilentlyContinue) -and
    ((winget list Microsoft.PowerShell --disable-interactivity 2>$null | Out-String) -match 'Microsoft\.PowerShell')) {
    winget uninstall Microsoft.PowerShell --silent --disable-interactivity 2>$null
    Start-Sleep -Seconds 2
    Write-Host "✅ MSIX 已卸载"
} else { Write-Host "跳过 MSIX 卸载" }
```

**Step B — 选版本并下载 MSI**（下载源优先级：清华镜像 → GitHub。可选追加内部镜像 — 见下文）：

```powershell
$ProgressPreference = 'SilentlyContinue'

# 1. 按 OS build 选版本
$osBuild = [Environment]::OSVersion.Version.Build
if ($osBuild -ge 19045) { $psVersion = "7.6.0" }
else                    { $psVersion = "7.2.24" }
Write-Host "OS build $osBuild → PowerShell $psVersion"

# 2. 构造文件名 + 下载源
$arch = if ([Environment]::Is64BitOperatingSystem) { "x64" } else { "arm64" }
$msiName = "PowerShell-$psVersion-win-$arch.msi"
$msiPath = "$env:TEMP\$msiName"
$sources = @()
# 内部镜像可在此插入(见下文 Tenant mirror)
if ($psVersion -like "7.6.*") { $sources += @{ name = "清华镜像"; url = "https://mirrors.tuna.tsinghua.edu.cn/github-release/PowerShell/PowerShell/v$psVersion%20Release%20of%20PowerShell/$msiName" } }
$sources += @{ name = "GitHub"; url = "https://github.com/PowerShell/PowerShell/releases/download/v$psVersion/$msiName" }

# 3. 依次尝试直到成功
$ok = $false
foreach ($src in $sources) {
    Write-Host "正在从 $($src.name) 下载 $msiName ..."
    try { Invoke-WebRequest -Uri $src.url -OutFile $msiPath -UseBasicParsing; Write-Host "✅ $($src.name) 成功"; $ok = $true; break }
    catch { Write-Host "⚠️ $($src.name) 失败，尝试下一个..." }
}
if ($ok) {
    Write-Host "MSI: $msiPath ($('{0:N1} MB' -f ((Get-Item $msiPath).Length/1MB)))"
    Set-Content -Path "$env:TEMP\pwsh_install_version.txt" -Value $psVersion
} else { Write-Host "❌ 所有下载源均失败" }
```

> **Tenant mirror**: If your organization provides a faster MSI mirror (e.g. via the optional `<tenant>-mirror-config` skill — see [Step 5](#step-5-mirror-configuration-optional)), prepend its URL to the `$sources` array before the public ones. The skill, if present, lists the exact URL.

**Step C — 安装 MSI**（弹 UAC，用户点"是"后静默安装）：

> ⚠️ `Start-Process -Verb RunAs` 不能与 `-NoNewWindow` 同用；`$LASTEXITCODE` 不可靠，以磁盘文件存在与否为准。

```powershell
$ProgressPreference = 'SilentlyContinue'
$psVersion = if (Test-Path "$env:TEMP\pwsh_install_version.txt") { (Get-Content "$env:TEMP\pwsh_install_version.txt" -Raw).Trim() } else { "7.6.0" }
$arch = if ([Environment]::Is64BitOperatingSystem) { "x64" } else { "arm64" }
$msiPath = "$env:TEMP\PowerShell-$psVersion-win-$arch.msi"
$pwshExpected = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
if (!(Test-Path $msiPath)) { Write-Host "❌ MSI 不存在，先跑 Step B"; return }
Write-Host "正在安装 PowerShell $psVersion（弹出 UAC 请点'是'）..."
$proc = Start-Process msiexec.exe -ArgumentList "/i","`"$msiPath`"","/quiet","/norestart","ADD_PATH=1","REGISTER_MANIFEST=1","ADD_EXPLORER_CONTEXT_MENU_OPENPOWERSHELL=1" -Wait -Verb RunAs -PassThru
Remove-Item $msiPath,"$env:TEMP\pwsh_install_version.txt" -Force -ErrorAction SilentlyContinue
if (Test-Path $pwshExpected) { Write-Host "✅ 安装成功 — $pwshExpected" }
else                         { Write-Host "❌ 安装失败 (exit=$($proc.ExitCode))" }
```

### Verify

```powershell
$pwshMsiPath = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
if (Test-Path $pwshMsiPath) {
    Write-Host "✅ PowerShell 7: $(& $pwshMsiPath -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>$null) at $pwshMsiPath"
} else { Write-Host "❌ pwsh.exe not found at MSI path" }
```

安装成功后提示用户重启 Agent 宿主应用（同 Step 4）。

### Uninstall (按需)

```powershell
$pwshMsiPath = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
if (Test-Path $pwshMsiPath) {
    Start-Process msiexec.exe -ArgumentList "/x","{DD740601-FA57-4ACC-9293-8C7B928E7F64}","/quiet","/norestart" -Wait -Verb RunAs
    if (!(Test-Path $pwshMsiPath)) { Write-Host "✅ 卸载成功" } else { Write-Host "❌ 卸载失败" }
} elseif (Get-Command winget -ErrorAction SilentlyContinue) {
    winget uninstall Microsoft.PowerShell --silent --disable-interactivity
} else { Write-Host "未找到已安装的 PowerShell 7" }
```

## Error Handling

On failure: try fallback **once** → stop and report. Never loop or jump backwards.

| Failure                                                               | Action                                                                                                                                                                                     |
| --------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Download fails (nvm/uv/PowerShell)                                    | Try fallback mirror once. If all fail, stop.                                                                                                                                               |
| Install command fails                                                 | Report error, suggest manual install.                                                                                                                                                      |
| Verify fails (binary not on disk)                                     | Report "FAILED" with path checked. Do NOT re-detect.                                                                                                                                       |
| UAC denied / cancelled (Windows)                                      | User clicked "No" on the UAC prompt. Cannot install to `Program Files` without admin. Report and suggest the user re-run or run the host application as administrator.              |
| `CreateFile() Error: 5` (Windows)                                     | `ERROR_ACCESS_DENIED` — harmless if from `WindowsApps` ACL. If MSI install failed, it means UAC was denied.                                                                                |
| MSIX installed but CLI uses PS5.1                                     | winget without admin installs MSIX (into `WindowsApps`). CLI only checks MSI path. Uninstall MSIX, then install MSI version (Step A → B → C).                                              |
| PS7 启动即 crash / `0xC0000409` / STATUS_STACK_BUFFER_OVERRUN (Win10) | Win10 build < 19045 不完全支持 CET，与 PS 7.4+ (.NET 8/9) 的 CET-IBT 指令冲突。Step B 已按 OS build 自动降级到 7.2.24 LTS；若机器上已装 7.4+ 版本，先从控制面板卸载再重跑 Step A → B → C。 |