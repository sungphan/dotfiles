# Run with pwsh -NoProfile -File tests/runtimes.ps1 on any platform.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$file = (Resolve-Path "$PSScriptRoot/../bin/install.ps1").Path
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$errors)
if ($errors) { throw $errors[0] }

# Exercise only the runtime setup in the standalone installer. No Scoop or network.
$source = Get-Content -Raw $file
$start = $source.IndexOf('$packages =')
$end = $source.IndexOf('$env:NVIM_APPNAME')
if ($start -lt 0 -or $end -le $start) { throw 'Runtime setup block missing' }
$setup = [scriptblock]::Create($source.Substring($start, $end - $start))
$scoopRoot = $PSScriptRoot
$appInfo = Get-Command -Name (Get-Process -Id $PID).Path -CommandType Application
$bin = Split-Path -Parent $appInfo.Path
function Get-Command { param($Name, $CommandType) $appInfo }
function Test-Path { param($LiteralPath) $LiteralPath -eq (Join-Path $bin 'python.exe') }
function Invoke-Native($Command, $Arguments) {
    if ($Command -eq 'scoop') {
        if (($Arguments -contains 'maven') -ne $WithMaven) { throw 'Unexpected Maven selection' }
    } elseif ($Command -eq 'mise.exe') {
        switch ($Arguments[0]) {
            latest { if ($Arguments[2] -eq 'node@24') { '24.1.0' } }
            install { if (($Arguments -join ' ') -ne 'install --yes node@24.1.0 pnpm@12') { throw 'Wrong version' } }
            bin-paths { $jsBin }
        }
    } elseif ($Command -eq 'uv.exe' -and $Arguments[1] -eq 'find') {
        Join-Path $bin 'python.exe'
    }
}
$saved = @{}
foreach ($key in 'PATH', 'JAVA_HOME', 'SUNGP_INSTALL_JAVA_HOME', 'SUNGP_INSTALL_PATH') {
    $saved[$key] = [Environment]::GetEnvironmentVariable($key)
}
try {
    $jsBin = $bin
    foreach ($WithMaven in @($false, $true)) { & $setup }
    $jsBin = $PSScriptRoot
    try {
        & $setup
        throw 'Accepted a Node executable outside mise'
    } catch {
        if ($_.Exception.Message -notlike 'Expected node.exe from mise*') { throw }
    }
} finally {
    foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
}
'Runtime checks passed'
