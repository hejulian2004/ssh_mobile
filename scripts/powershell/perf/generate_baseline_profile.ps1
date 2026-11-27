[CmdletBinding()]
param(
  [string]$Device = '',
  [string]$Package = 'com.example.ssh_mobile',
  [int]$Iterations = 5,
  [int]$SettleSeconds = 4,
  [string]$OutputPath = ''
)

# Baseline Profile 采集：逐次冷启动目标 App，读取 ART 运行时 method-usage 档案
# （pm dump-profiles，无需 root，API 33+），聚合为人类可读规则文件，落到 AGP
# 内置打包目录 app/src/main/generate/baselineProfiles/。
# 口径与 android_cold_start_benchmark.ps1 一致：force-stop 后 am start -W 冷启动，
# 覆盖“图标点击 → 首页/电源引导就绪”的 Java/Kotlin/Embedding 热路径。
# 生成后需重新 assemble 才会把 assets/dexopt/baseline.prof 打进 APK；收益验证
# 必须使用非 debuggable 构建（debuggable 目标 ART 走 JIT，基线不生效）。

. (Join-Path $PSScriptRoot '..\common\powershell_common.ps1')
Assert-NativeWindowsPowerShell
$root = Get-RepositoryRoot

function Resolve-AdbPath {
  $cmd = Get-Command adb -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $candidates = @()
  if ($env:ANDROID_HOME) { $candidates += Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe' }
  if ($env:LOCALAPPDATA) { $candidates += Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe' }
  $candidates += 'D:\Android\Sdk\platform-tools\adb.exe'
  foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
  throw 'adb not found; install Android platform-tools or set ANDROID_HOME.'
}

$adb = Resolve-AdbPath
if (-not $Device) {
  $lines = & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -and $_.Trim() }
  $online = @($lines | ForEach-Object {
    $parts = $_ -split '\s+'
    if ($parts.Count -ge 2 -and @('device', 'emulator') -contains $parts[1]) { $parts[0] }
  })
  if ($online.Count -ne 1) { throw "Expected exactly one online device, found $($online.Count): $($online -join ', ')" }
  $Device = $online[0]
}
if (-not $OutputPath) {
  $OutputPath = Join-Path $root 'apps\ssh_mobile_full\android\app\src\main\generate\baselineProfiles\startup-baseline-prof.txt'
}
$activity = "$Package/.MainActivity"
$profOnDevice = "/data/misc/profman/$Package-primary.prof.txt"

for ($i = 1; $i -le $Iterations; $i++) {
  & $adb -s $Device shell am force-stop $Package | Out-Null
  Start-Sleep -Seconds 2
  & $adb -s $Device shell am start -W -n $activity | Out-Null
  Start-Sleep -Seconds $SettleSeconds
  & $adb -s $Device shell pm dump-profiles --dump-classes-and-methods $Package | Out-Null
  $ruleCount = (& $adb -s $Device exec-out cat $profOnDevice | Measure-Object -Line).Lines
  Write-Host "iteration ${i}: rule lines = $ruleCount"
}

$rules = & $adb -s $Device exec-out cat $profOnDevice
if (-not $rules) { throw "pm dump-profiles produced no rules; is the app installed and started?" }
$unique = @($rules | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_.Trim() } | Sort-Object -Unique)
New-Item -ItemType Directory -Path (Split-Path -Parent $OutputPath) -Force | Out-Null
$header = @(
  '# Android Baseline Profile (human readable)。由 scripts/powershell/perf/generate_baseline_profile.ps1',
  "# 在采集设备上以 `"$Package`" 冷启动 $Iterations 次后导出；重新生成会整体覆盖本文件。",
  "# 更新冷启动采集步骤见 docs/STARTUP_INITIALIZATION.md。"
)
Set-Content -LiteralPath $OutputPath -Value ($header + $unique) -Encoding utf8
Write-Host "baseline profile: $OutputPath ($($unique.Count) rules)"
