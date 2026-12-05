[CmdletBinding()]
param(
  [string]$Device = '',
  [ValidateSet('profile', 'release')][string]$BuildMode = 'profile',
  [int]$Iterations = 5,
  [string]$Apk = '',
  [string]$Package = 'com.example.ssh_mobile',
  [string]$OutputDir = '',
  [int]$SettleSeconds = 2,
  [string]$LaunchTimeout = '90s',
  [switch]$UseAliyunMaven,
  [switch]$OptionalTimings,
  # A/B 已编译状态（如 speed-profile）时使用：重装会重置 dexopt 编译结果。
  [switch]$SkipInstall
)

# Android 冷启动基线测量：force-stop 后逐次 am start -W 启动 Full App，
# 采集系统 Displayed/TotalTime 与 profile 构建的 startup_timings Dart 阶段耗时，
# 输出 JSON/CSV 记录（设备、构建模式、commit 与逐次数据）。
# 口径：点图标（近似 T0）到启动壳移除（首页或电源引导首帧）。
# 模拟器/设备的文件系统缓存不会在 force-stop 时清空，基线是“进程冷启动”，
# 不是重启后的首启；对比优化前后必须使用同一设备、同一构建模式与相同迭代数。

. (Join-Path $PSScriptRoot '..\common\powershell_common.ps1')
Assert-NativeWindowsPowerShell
$root = Get-RepositoryRoot
$activity = "$Package/.MainActivity"

function Resolve-AdbPath {
  $cmd = Get-Command adb -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $candidates = @()
  if ($env:ANDROID_HOME) { $candidates += Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe' }
  if ($env:ANDROID_SDK_ROOT) { $candidates += Join-Path $env:ANDROID_SDK_ROOT 'platform-tools\adb.exe' }
  $candidates += Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
  foreach ($candidate in $candidates) {
    if (Test-Path -LiteralPath $candidate) { return $candidate }
  }
  throw 'adb is unavailable; install Android platform-tools or set ANDROID_HOME.'
}

function ConvertTo-DisplayedMs([string]$Line) {
  if ($Line -notmatch '\+(?:(?<s>\d+)s)?(?:(?<ms>\d+)ms)?') { return $null }
  $seconds = if ($Matches.s) { [int]$Matches.s } else { 0 }
  $millis = if ($Matches.ms) { [int]$Matches.ms } else { 0 }
  return $seconds * 1000 + $millis
}

$adb = Resolve-AdbPath

$onlineDevices = @()
foreach ($line in @(& $adb devices)) {
  $parts = @($line -split '\s+' | Where-Object { $_ })
  if ($parts.Count -ge 2 -and $parts[1] -in @('device', 'emulator')) {
    $onlineDevices += $parts[0]
  }
}
if (-not $Device) {
  if ($onlineDevices.Count -ne 1) {
    throw "Exactly one online device is required when -Device is omitted; found: $($onlineDevices -join ', ')"
  }
  $Device = $onlineDevices[0]
} elseif ($onlineDevices -notcontains $Device) {
  throw "Device '$Device' is not online; found: $($onlineDevices -join ', ')"
}

$model = (& $adb -s $Device shell getprop ro.product.model | Select-Object -First 1).Trim()

if (-not $Apk) {
  $flutter = Get-Command flutter -ErrorAction SilentlyContinue
  if (-not $flutter) { throw 'flutter is unavailable on PATH; pass -Apk to skip the build.' }
  $appDir = Join-Path $root 'apps\ssh_mobile_full'
  if ($UseAliyunMaven) {
    # 仓库内置开关：settings/build.gradle.kts 据此优先使用阿里云 Maven 镜像。
    $env:USE_ALIYUN_MAVEN = 'true'
  }
  Invoke-CommandChecked $flutter.Source @(
    'build', 'apk', "--$BuildMode", '--no-pub'
  ) $appDir
  $Apk = Join-Path $appDir "build\app\outputs\flutter-apk\app-$BuildMode.apk"
}
if (-not (Test-Path -LiteralPath $Apk)) { throw "APK not found: $Apk" }

if ($SkipInstall) {
  Write-Host 'install skipped (-SkipInstall): measuring the currently installed/compiled state'
} else {
  Invoke-CommandChecked $adb @('-s', $Device, 'install', '-r', $Apk)
}

$commit = (& git -C $root rev-parse --short HEAD).Trim()
$dirty = [bool](@(& git -C $root status --porcelain) | Where-Object { $_ })
if (-not $OutputDir) {
  $OutputDir = Join-Path $root "build\cold_start\$(Get-Date -Format 'yyyyMMdd-HHmmss')"
}
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

$needTimings = $BuildMode -eq 'profile'
# 精简 App（terminal/ssh）没有 StartupInstrumentation，允许缺失 startup_timings。
$requireTimings = $needTimings -and -not $OptionalTimings
$records = @()
for ($i = 1; $i -le $Iterations; $i++) {
  & $adb -s $Device shell am force-stop $Package | Out-Null
  Start-Sleep -Seconds $SettleSeconds
  & $adb -s $Device logcat -c | Out-Null

  $launchOut = @(& $adb -s $Device shell am start -W -n $activity)
  if ($LASTEXITCODE -ne 0) { throw "am start failed: $($launchOut -join ' / ')" }
  $totalMs = $null
  foreach ($line in $launchOut) {
    if ($line -match '^TotalTime:\s*(\d+)') { $totalMs = [int]$Matches[1] }
  }
  # Android 16 的 am -W 在异步转场时可能只回 WaitTime；此时以 logcat Displayed 为准。

  $displayedMs = $null
  $displayedTs = $null
  $timings = $null
  $timingsTs = $null
  $timingsRaw = $null
  $deadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $deadline) {
    if (-not $needTimings -and $null -ne $displayedMs) { break }
    if ($needTimings -and $null -ne $displayedMs -and $null -ne $timings) { break }
    $log = @(& $adb -s $Device logcat -d -v epoch)
    foreach ($line in $log) {
      if ($null -eq $displayedMs -and $line -match "^\s*([\d.]+).*Displayed $([regex]::Escape($Package))") {
        $displayedTs = [double]$Matches[1]
        $displayedMs = ConvertTo-DisplayedMs $line
      }
      if ($null -eq $timings -and $line -match '^\s*([\d.]+).*startup_timings (\{.*)$') {
        $timingsTs = [double]$Matches[1]
        $timingsRaw = $Matches[2]
        $timings = $Matches[2] | ConvertFrom-Json
      }
    }
    Start-Sleep -Milliseconds 500
  }
  if ($null -eq $displayedMs) { throw "Iteration ${i}: Displayed line not found in logcat." }
  if ($null -eq $totalMs) { $totalMs = $displayedMs }
  if ($requireTimings -and $null -eq $timings) {
    throw "Iteration ${i}: startup_timings line not found; run a profile build with -BuildMode profile."
  }

  $coldToHomeMs = $null
  if ($null -ne $timingsTs) {
    # T0 ≈ Displayed 时刻 - Displayed 时长；冷启动到首页 ≈ 就绪日志时刻 - T0。
    $t0 = $displayedTs - ($displayedMs / 1000.0)
    $coldToHomeMs = [math]::Round(($timingsTs - $t0) * 1000)
  }
  $records += [pscustomobject]@{
    iteration = $i
    am_total_ms = $totalMs
    displayed_ms = $displayedMs
    run_app_start_ms = if ($timings) { $timings.run_app_start } else { $null }
    core_ready_ms = if ($timings) { $timings.core_ready } else { $null }
    runtime_ready_ms = if ($timings) { $timings.runtime_ready } else { $null }
    home_ready_ms = if ($timings) { $timings.home_ready } else { $null }
    cold_to_home_ms = $coldToHomeMs
    startup_timings = if ($timingsRaw) { $timingsRaw | ConvertFrom-Json } else { $null }
  }
  Write-Host ("iteration {0}: total={1}ms displayed={2}ms home_ready={3}ms cold_to_home={4}ms" -f `
    $i, $totalMs, $displayedMs, $records[-1].home_ready_ms, $coldToHomeMs)
}

function Get-MedianMs($Values) {
  $numbers = @($Values | Where-Object { $null -ne $_ } | Sort-Object)
  if ($numbers.Count -eq 0) { return $null }
  $mid = [int][math]::Floor($numbers.Count / 2)
  if ($numbers.Count % 2 -eq 1) { return $numbers[$mid] }
  return [math]::Round(($numbers[$mid - 1] + $numbers[$mid]) / 2)
}

$summary = [ordered]@{
  am_total_median_ms = Get-MedianMs ($records | ForEach-Object am_total_ms)
  cold_to_home_median_ms = Get-MedianMs ($records | ForEach-Object cold_to_home_ms)
  runtime_ready_median_ms = Get-MedianMs ($records | ForEach-Object runtime_ready_ms)
  home_ready_median_ms = Get-MedianMs ($records | ForEach-Object home_ready_ms)
}
$report = [ordered]@{
  captured_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  device = $Device
  model = $model
  build_mode = $BuildMode
  package = $Package
  apk = (Resolve-Path -LiteralPath $Apk).ProviderPath
  commit = $commit
  worktree_dirty = $dirty
  iterations = $records
  summary = $summary
}
$jsonPath = Join-Path $OutputDir 'cold_start.json'
$csvPath = Join-Path $OutputDir 'cold_start.csv'
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $jsonPath -Encoding utf8
@($records | ConvertTo-Csv -NoTypeInformation) | Set-Content -LiteralPath $csvPath -Encoding utf8

Write-Host "device=$model ($Device) build=$BuildMode commit=$commit dirty=$dirty iterations=$Iterations"
$summary.GetEnumerator() | ForEach-Object { Write-Host ("{0}: {1}" -f $_.Key, $_.Value) }
Write-Host "report: $jsonPath"
Write-Host "csv: $csvPath"
