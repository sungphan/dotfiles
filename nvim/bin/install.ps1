# Run in a regular Windows PowerShell 5.1+ or PowerShell 7 window.
param([switch]$WithMaven)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Invoke-Native {
    param([string]$Command, [string[]]$Arguments)
    $global:LASTEXITCODE = 0
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed with exit code $LASTEXITCODE" }
}

if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'This installer supports Windows x64. Use the Linux installer inside WSL2.'
}
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($admin) { throw 'Open a regular PowerShell window, without Administrator privileges.' }

$scoopRoot = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $env:USERPROFILE 'scoop' }
$env:PATH = "$(Join-Path $scoopRoot 'shims');$env:PATH"
if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) {
    $installer = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName() + '.ps1')
    Invoke-WebRequest 'https://get.scoop.sh' -UseBasicParsing -OutFile $installer
    try { & $installer } finally { Remove-Item $installer }
}
Invoke-Native scoop @('install', 'git')
foreach ($bucket in @('java', 'extras')) {
    if (-not (Test-Path (Join-Path $scoopRoot "buckets\$bucket"))) { Invoke-Native scoop @('bucket', 'add', $bucket) }
}
Invoke-Native scoop @('install', 'extras/vcredist2022')
$packages = @('neovim', 'ripgrep', 'fd', 'fzf', 'lazygit', 'make', 'zig', 'gcc', 'llvm', 'mise', 'uv', 'go', 'unzip', 'gzip', 'curl', 'temurin25-jdk')
if ($WithMaven) { $packages += 'maven' }
Invoke-Native scoop (@('install') + $packages)
Invoke-Native scoop (@('update') + $packages)
$env:JAVA_HOME = Join-Path $scoopRoot 'apps\temurin25-jdk\current'
$env:PATH = "$env:JAVA_HOME\bin;$(Join-Path $scoopRoot 'shims');$env:PATH"
$env:SUNGP_INSTALL_JAVA_HOME = $env:JAVA_HOME
# Resolve outside the caller's project without changing global runtime defaults.
Push-Location -LiteralPath $scoopRoot
try {
    $tools = foreach ($tool in 'node@24', 'pnpm@12') {
        $version = Invoke-Native mise.exe @('latest', '--installed', $tool)
        if ($version) { $tool -replace '@.*$', "@$version" } else { $tool }
    }
    Invoke-Native mise.exe (@('install', '--yes') + $tools)
    $jsPaths = @(Invoke-Native mise.exe (@('bin-paths') + $tools))
    Invoke-Native uv.exe @('python', 'install', '3.13', '--no-bin', '--no-registry')
    $python = Invoke-Native uv.exe @('python', 'find', '--system', '--managed-python', '--no-project', '3.13')
    $pythonDir = Split-Path -LiteralPath $python
    if (-not $jsPaths.Count -or -not (Test-Path -LiteralPath (Join-Path $pythonDir 'python.exe'))) {
        throw 'Could not locate the mise or uv runtimes.'
    }
    $runtimePaths = @('apps\llvm\current\bin', 'apps\gcc\current\bin', 'shims') | ForEach-Object { Join-Path $scoopRoot $_ }
    $env:SUNGP_INSTALL_PATH = (@("$env:JAVA_HOME\bin", $pythonDir) + $jsPaths + $runtimePaths) -join ';'
    $env:PATH = "$env:SUNGP_INSTALL_PATH;$env:PATH"
    foreach ($name in @('node.exe', 'npm.cmd', 'pnpm')) {
        $app = Get-Command $name -CommandType Application | Select-Object -First 1
        if ($jsPaths -notcontains (Split-Path -Parent $app.Path)) {
            throw "Expected $name from mise. Check mise bin-paths node@24 pnpm@12."
        }
        Invoke-Native $app.Path @('--version')
    }
    Invoke-Native python.exe @('--version')
} finally {
    Pop-Location
}

$env:NVIM_APPNAME = 'nvim'
Remove-Item -Path @('Env:VIMINIT', 'Env:EXINIT') -ErrorAction SilentlyContinue
$configDir = (Invoke-Native nvim @('--headless', '-u', 'NONE', '-i', 'NONE', '--cmd', "lua io.stdout:write(vim.fn.stdpath('config'))", '+qa')) -join ''
$dataDir = (Invoke-Native nvim @('--headless', '-u', 'NONE', '-i', 'NONE', '--cmd', "lua io.stdout:write(vim.fn.stdpath('data'))", '+qa')) -join ''
if (-not $configDir -or -not $dataDir) { throw 'Could not determine Neovim directories' }
New-Item -ItemType Directory -Force -Path (Split-Path $configDir -Parent) | Out-Null
$reuse = $false
if (Test-Path (Join-Path $configDir '.git')) {
    $origin = & git -C $configDir remote get-url origin
    $reuse = $LASTEXITCODE -eq 0 -and $origin -match 'github\.com[:/]sung2708/nvim-config(\.git)?$'
}
$backup = $null
$activated = $false
$pluginBackup = $null
$pluginsStarted = $false
$installLock = Join-Path $dataDir 'install.lock'
New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
try {
    New-Item -ItemType Directory -Path $installLock | Out-Null
} catch {
    throw "Could not lock the install. Check for another installer before removing $installLock. $_"
}
try {
    if ($reuse) {
        if (-not (Test-Path (Join-Path $configDir 'bin\bootstrap.lua'))) { throw 'Update this checkout to include bin/bootstrap.lua, then rerun.' }
    } else {
        $staging = Join-Path (Split-Path $configDir -Parent) ('nvim-install-' + [guid]::NewGuid())
        Invoke-Native git @('clone', 'https://github.com/sung2708/nvim-config.git', $staging)
        if (-not (Test-Path (Join-Path $staging 'bin\bootstrap.lua'))) { throw 'Repository does not contain the installer yet.' }
        if (Test-Path $configDir) {
            $backup = $configDir + '.backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid()
            Move-Item $configDir $backup
            Write-Host "Previous config: $backup"
        }
        Move-Item $staging $configDir
        $activated = $true
    }

    $toolchain = Join-Path $dataDir 'nvim-config\toolchain'
    Invoke-Native npm.cmd @('install', '--prefix', $toolchain, '--no-audit', '--no-fund', '--save-exact', 'tree-sitter-cli@0.26.11')
    $env:PATH = "$toolchain\node_modules\tree-sitter-cli;$toolchain\node_modules\.bin;$env:PATH"
    $env:SUNGP_INSTALL_PATH = "$toolchain\node_modules\tree-sitter-cli;$toolchain\node_modules\.bin;$env:SUNGP_INSTALL_PATH"
    $plugins = Join-Path $dataDir 'lazy'
    $pluginBackup = Join-Path $dataDir ('lazy-backup-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $pluginBackup | Out-Null
    $previousPlugins = Join-Path $pluginBackup 'lazy'
    if (Test-Path -LiteralPath $plugins) {
        Move-Item -LiteralPath $plugins -Destination $previousPlugins
        Write-Host "Previous plugins saved at: $previousPlugins"
    }
    $pluginsStarted = $true
    # No Python remote plugins are used, so no pynvim provider is installed.
    Invoke-Native nvim @('--headless', '-u', 'NONE', '-i', 'NONE', '-l', (Join-Path $configDir 'bin\bootstrap.lua'), '--plugins')
    Invoke-Native nvim @('--headless', '-u', 'NONE', '-i', 'NONE', '-l', (Join-Path $configDir 'bin\bootstrap.lua'))
} catch {
    if ($pluginsStarted) {
        try {
            if (Test-Path -LiteralPath $plugins) {
                Move-Item -LiteralPath $plugins -Destination (Join-Path $pluginBackup 'failed')
            }
            if (Test-Path -LiteralPath $previousPlugins) {
                Move-Item -LiteralPath $previousPlugins -Destination $plugins
                Write-Host "Restored previous plugins: $plugins"
            }
        } catch {
            Write-Warning "Plugin rollback failed. Check $plugins and $pluginBackup. $_"
        }
    }
    if ($activated -and (Test-Path -LiteralPath $configDir)) {
        $failed = $configDir + '.install-failed-' + [guid]::NewGuid()
        Move-Item -LiteralPath $configDir -Destination $failed
        Write-Host "Incomplete config saved at: $failed"
    }
    if ($backup -and (Test-Path -LiteralPath $backup)) {
        Move-Item -LiteralPath $backup -Destination $configDir
        Write-Host "Restored previous config: $configDir"
    }
    throw
} finally {
    if ($pluginBackup -and (Test-Path -LiteralPath $pluginBackup) -and
        -not (Get-ChildItem -LiteralPath $pluginBackup -Force)) {
        Remove-Item -LiteralPath $pluginBackup -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $installLock -ErrorAction SilentlyContinue
}
Write-Host 'Installed. Open a new terminal and run: nvim .'
