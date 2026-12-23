#!/usr/bin/env pwsh
<#
.SYNOPSIS
Syncs local changes to a remote Windows checkout over SSH+Git, builds macOS
and Windows desktop apps in parallel, and optionally launches or probes
cross-subnet connectivity for joint debugging.
#>

[CmdletBinding()]
param(
    [Alias('host')]
    [string]$WinHost = $(if ($env:SSH_MOBILE_WIN_HOST) { $env:SSH_MOBILE_WIN_HOST } else { 'vcc-h' }),
    [Alias('win-repo')]
    [string]$WinRepo = $(if ($env:SSH_MOBILE_WIN_REPO) { $env:SSH_MOBILE_WIN_REPO } else { 'D:\coding\ssh_mobile' }),
    [ValidateSet('debug', 'release')]
    [string]$Mode = 'debug',
    [Alias('reset-win')]
    [switch]$ResetWin,
    [Alias('no-sync')]
    [switch]$NoSync,
    [Alias('no-build')]
    [switch]$NoBuild,
    [Alias('no-mac')]
    [switch]$NoMac,
    [Alias('no-win')]
    [switch]$NoWin,
    [switch]$Launch,
    [switch]$Probe
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path

function Sync-WindowsRepo {
    $winHead = (& ssh $WinHost "git -C `"$WinRepo`" rev-parse HEAD").Trim()
    if ([string]::IsNullOrWhiteSpace($winHead)) {
        Write-Error "Failed to read HEAD commit from ${WinHost}:${WinRepo}"
        exit 1
    }
    if ($ResetWin) {
        Write-Host "[sync] Resetting apps/ native/ packages/ on $WinHost..."
        & ssh $WinHost "git -C `"$WinRepo`" checkout -- apps/ native/ packages/ && git -C `"$WinRepo`" clean -fd -- apps/ native/ packages/"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $patch = & git -C $RepoRoot diff $winHead -- apps/ native/ packages/
    if ($patch) {
        $patchText = ($patch -join "`n") + "`n"
        Write-Host "[sync] Applying diff ($($winHead.Substring(0, 8)) -> local) to $WinHost..."
        $patchText | & ssh $WinHost "git -C `"$WinRepo`" apply --check -"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $patchText | & ssh $WinHost "git -C `"$WinRepo`" apply -"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $untracked = & git -C $RepoRoot ls-files --others --exclude-standard -- apps/ native/ packages/
    if ($untracked) {
        Write-Host "[sync] Syncing untracked files under apps/ native/ packages/..."
        $listFile = [System.IO.Path]::GetTempFileName()
        try {
            $untracked | Set-Content -Path $listFile -Encoding utf8NoBOM
            & tar -C $RepoRoot -cf - -T $listFile | & ssh $WinHost "tar -C `"$WinRepo`" -xf -"
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        } finally {
            Remove-Item -Force -ErrorAction SilentlyContinue $listFile
        }
    }
    Write-Host "[sync] Sync completed cleanly."
}

function Stop-WindowsApp {
    $cmd = "Get-Process -Name ssh_mobile -ErrorAction SilentlyContinue | Stop-Process -Force; " +
        "Remove-Item -Recurse -Force '$WinRepo\.dart_tool\hooks_runner\ssh_mobile_network_native' -ErrorAction SilentlyContinue; " +
        "Remove-Item -Recurse -Force '$WinRepo\.dart_tool\hooks_runner\shared\ssh_mobile_network_native' -ErrorAction SilentlyContinue; " +
        "Remove-Item -Force '$WinRepo\apps\ssh_mobile_full\build\windows\x64\runner\Debug\network_ffi.dll' -ErrorAction SilentlyContinue; " +
        "Remove-Item -Force '$WinRepo\apps\ssh_mobile_full\build\windows\x64\runner\Release\network_ffi.dll' -ErrorAction SilentlyContinue; exit 0"
    & ssh $WinHost "powershell -NoProfile -Command `"$cmd`""
}

function Build-DesktopApps {
    $jobs = @()
    if (-not $NoMac -and $IsMacOS) {
        Write-Host "[build] Starting macOS ($Mode) build..."
        $jobs += Start-Job -ScriptBlock {
            param($root, $buildMode)
            Set-Location (Join-Path $root 'apps/ssh_mobile_full')
            & flutter build macos "--$buildMode"
            exit $LASTEXITCODE
        } -ArgumentList $RepoRoot, $Mode
    }
    if (-not $NoWin) {
        Write-Host "[build] Stopping old ssh_mobile.exe and starting Windows ($Mode) build..."
        Stop-WindowsApp
        $jobs += Start-Job -ScriptBlock {
            param($hostAlias, $repo, $buildMode)
            & ssh $hostAlias "cd /d `"$repo\apps\ssh_mobile_full`" && flutter build windows --$buildMode"
            exit $LASTEXITCODE
        } -ArgumentList $WinHost, $WinRepo, $Mode
    }
    if ($jobs.Count -gt 0) {
        Wait-Job $jobs | Out-Null
        $failed = $false
        foreach ($job in $jobs) {
            Receive-Job $job
            if ($job.State -ne 'Completed') { $failed = $true }
            Remove-Job $job
        }
        if ($failed) {
            Write-Error "[build] Desktop build failed."
            exit 1
        }
    }
    Write-Host "[build] Completed successfully."
}

function Start-DesktopApps {
    $dir = if ($Mode -eq 'release') { 'Release' } else { 'Debug' }
    if (-not $NoMac -and $IsMacOS) {
        $macApp = Join-Path $RepoRoot "apps/ssh_mobile_full/build/macos/Build/Products/$dir/ssh_mobile.app"
        if (Test-Path $macApp) {
            Write-Host "[launch] Opening $macApp"
            & open $macApp
        } else {
            Write-Warning "[launch] macOS app bundle not found: $macApp"
        }
    }
    if (-not $NoWin) {
        $winExe = "$WinRepo\apps\ssh_mobile_full\build\windows\x64\runner\$dir\ssh_mobile.exe"
        Write-Host "[launch] Launching $winExe on $WinHost interactive desktop..."
        $launchCmd = "`$task='SshMobileDebugLaunch'; schtasks /Create /TN `$task /TR '`"$winExe`"' /SC ONCE /ST 23:59 /F /IT | Out-Null; schtasks /Run /TN `$task | Out-Null; Start-Sleep -Seconds 2; schtasks /Delete /TN `$task /F | Out-Null"
        & ssh $WinHost "powershell -NoProfile -Command `"$launchCmd`""
    }
}

function Test-DesktopConnectivity {
    Write-Host "=== Windows ($WinHost) IPv4 interfaces ==="
    $ipCmd = "[Console]::OutputEncoding=[Text.Encoding]::UTF8; Get-NetIPAddress -AddressFamily IPv4 | Where-Object { `$_.IPAddress -notlike '127.*' -and `$_.IPAddress -notlike '169.254.*' } | Select-Object InterfaceAlias,IPAddress,PrefixLength | Format-Table -AutoSize"
    & ssh $WinHost "powershell -NoProfile -Command `"$ipCmd`""
    Write-Host "=== LAN Share listening ports (53317/TCP, 53318/UDP) ==="
    $portCmd = "[Console]::OutputEncoding=[Text.Encoding]::UTF8; Get-NetTCPConnection -LocalPort 53317 -State Listen -ErrorAction SilentlyContinue | Select-Object LocalAddress,LocalPort,OwningProcess | Format-Table -AutoSize; Get-NetUDPEndpoint -LocalPort 53318 -ErrorAction SilentlyContinue | Select-Object LocalAddress,LocalPort,OwningProcess | Format-Table -AutoSize"
    & ssh $WinHost "powershell -NoProfile -Command `"$portCmd`""
}

if (-not $NoSync -and -not $NoWin) {
    Sync-WindowsRepo
}
if (-not $NoBuild -and (-not $NoMac -or -not $NoWin)) {
    Build-DesktopApps
}
if ($Launch) {
    Start-DesktopApps
    if ($Probe) { Start-Sleep -Seconds 4 }
}
if ($Probe) {
    Test-DesktopConnectivity
}
