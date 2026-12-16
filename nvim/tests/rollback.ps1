# Exercise the standalone installer's recovery block in an isolated directory.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$source = Get-Content -Raw "$PSScriptRoot/../bin/install.ps1"
$install = [scriptblock]::Create($source.Substring($source.IndexOf('$backup = $null')))
$root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$configDir = Join-Path $root 'config'
$dataDir = Join-Path $root 'data'
$plugins = Join-Path $dataDir 'lazy'
$lock = Join-Path $dataDir 'install.lock'
$reuse = $false
function Invoke-Native($Command, $Arguments) {
    if ($Command -eq 'git') {
        New-Item -ItemType File -Force -Path (Join-Path $Arguments[-1] 'bin/bootstrap.lua') | Out-Null
    } elseif ($Command -eq 'nvim') {
        New-Item -ItemType Directory -Force -Path $plugins | Out-Null
        if ($stage -eq 'plugins' -or $Arguments[-1] -ne '--plugins') { throw 'simulated failure' }
    } elseif ($Command -ne 'npm.cmd') { throw "Unexpected command $Command" }
}
$oldPath = $env:PATH
$oldInstall = $env:SUNGP_INSTALL_PATH
try {
    foreach ($dir in $configDir, $plugins) {
        New-Item -ItemType File -Force -Path (Join-Path $dir 'previous') | Out-Null
    }
    foreach ($stage in 'plugins', 'verify', 'locked') {
        if ($stage -eq 'locked') { New-Item -ItemType Directory $lock | Out-Null }
        try {
            & $install
            throw 'Unexpected success'
        } catch {
            $expected = if ($stage -eq 'locked') { 'Could not lock*' } else { 'simulated failure' }
            if ($_.Exception.Message -notlike $expected) { throw }
        }
        foreach ($dir in $configDir, $plugins) {
            if (-not (Test-Path (Join-Path $dir 'previous'))) { throw "Lost $dir" }
        }
        if ((Test-Path $lock) -ne ($stage -eq 'locked')) { throw 'Incorrect lock state' }
    }
} finally {
    $env:PATH = $oldPath
    $env:SUNGP_INSTALL_PATH = $oldInstall
    Remove-Item -LiteralPath $root -Recurse -Force
}
'Rollback checks passed'
