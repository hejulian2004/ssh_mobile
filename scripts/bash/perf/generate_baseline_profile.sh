#!/usr/bin/env bash
# Linux/WSL Bash 版 Baseline Profile 采集，与
# scripts/powershell/perf/generate_baseline_profile.ps1 逐条对齐：参数集合与默认值、
# adb 探测顺序、设备选择、步骤顺序、输出口径、失败即非零退出。原生 Windows 主机
# 用 PowerShell 版，Linux/WSL 主机用本脚本；两者都只依赖 adb，不依赖平台专属能力。
#
# 口径与 android_cold_start_benchmark.sh 一致：force-stop 后 am start -W 冷启动，
# 读取 ART 运行时 method-usage 档案（pm dump-profiles，无需 root，API 33+），聚合为
# 人类可读规则文件，落到 AGP 内置打包目录 app/src/main/generate/baselineProfiles/。
# 生成后需重新 assemble 才会把 assets/dexopt/baseline.prof 打进 APK；收益验证必须
# 使用非 debuggable 构建（debuggable 目标 ART 走 JIT，基线不生效）。
set -euo pipefail

repository_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"

device=''
package='com.example.ssh_mobile'
iterations=5
settle_seconds=4
output_path=''

die() {
  echo "$(basename -- "${BASH_SOURCE[0]}"): $*" >&2
  exit 1
}

usage() {
  cat <<'USAGE'
用法：generate_baseline_profile.sh [--device <serial>] [--package <id>]
                                  [--iterations <n>] [--settle-seconds <n>]
                                  [--output-path <file>]
对齐 PowerShell 版参数：-Device -Package -Iterations -SettleSeconds -OutputPath
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device) device="${2:-}"; shift 2 ;;
    --package) package="${2:-}"; shift 2 ;;
    --iterations) iterations="${2:-}"; shift 2 ;;
    --settle-seconds) settle_seconds="${2:-}"; shift 2 ;;
    --output-path) output_path="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
done

[[ "$iterations" =~ ^[1-9][0-9]*$ ]] || die "--iterations must be a positive integer: $iterations"
[[ "$settle_seconds" =~ ^[0-9]+$ ]] || die "--settle-seconds must be a non-negative integer: $settle_seconds"

# adb 探测顺序与 PowerShell 版一致：PATH 优先，其次 SDK 环境变量，最后默认 SDK 目录。
# PowerShell 版的 Windows 专属回退（%LOCALAPPDATA%\Android\Sdk、D:\Android\Sdk）在
# 这里是等价的 $HOME/Android/Sdk 与 $ANDROID_SDK_ROOT。
resolve_adb() {
  local candidate
  if command -v adb >/dev/null 2>&1; then
    command -v adb
    return 0
  fi
  for candidate in \
    "${ANDROID_HOME:+$ANDROID_HOME/platform-tools/adb}" \
    "${ANDROID_SDK_ROOT:+$ANDROID_SDK_ROOT/platform-tools/adb}" \
    "${HOME:+$HOME/Android/Sdk/platform-tools/adb}"; do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

adb="$(resolve_adb)" || die 'adb not found; install Android platform-tools or set ANDROID_HOME.'

if [[ -z "$device" ]]; then
  # 与 PowerShell 版一致：跳过表头，只认 device/emulator 状态，且必须恰好一台在线。
  # 显式传入 --device 时不校验在线状态（PowerShell 版同样不校验）。
  device="$(
    "$adb" devices | awk 'NR > 1 && NF >= 2 && ($2 == "device" || $2 == "emulator") { print $1 }'
  )"
  online_count="$(printf '%s\n' "$device" | sed '/^$/d' | wc -l | tr -d ' ')"
  if [[ "$online_count" -ne 1 ]]; then
    # 消息形状与 PowerShell 版的 `-join ', '` 一致，便于两个主机的日志对拍。
    joined="$(printf '%s\n' "$device" | sed '/^$/d' | paste -sd ',' - | sed 's/,/, /g')"
    die "Expected exactly one online device, found ${online_count}: ${joined}"
  fi
  device="$(printf '%s\n' "$device" | sed '/^$/d' | head -n 1)"
fi

if [[ -z "$output_path" ]]; then
  output_path="$repository_root/apps/ssh_mobile_full/android/app/src/main/generate/baselineProfiles/startup-baseline-prof.txt"
fi
activity="$package/.MainActivity"
prof_on_device="/data/misc/profman/$package-primary.prof.txt"

for ((index = 1; index <= iterations; index++)); do
  # 步骤顺序与 PowerShell 版逐行对应；2 秒稳定等待是写死的（与 PowerShell 版相同，
  # 只有 settle 秒数可配），改动必须两边同步。
  "$adb" -s "$device" shell am force-stop "$package" >/dev/null
  sleep 2
  "$adb" -s "$device" shell am start -W -n "$activity" >/dev/null
  sleep "$settle_seconds"
  "$adb" -s "$device" shell pm dump-profiles --dump-classes-and-methods "$package" >/dev/null
  rule_count="$("$adb" -s "$device" exec-out cat "$prof_on_device" | wc -l | tr -d ' ')"
  echo "iteration ${index}: rule lines = $rule_count"
done

rules="$("$adb" -s "$device" exec-out cat "$prof_on_device")"
if [[ -z "${rules//[[:space:]]/}" ]]; then
  die 'pm dump-profiles produced no rules; is the app installed and started?'
fi

# 去空白行、逐行 trim、排序去重。LC_ALL=C 固定为字节序，避免 locale 排序差异导致
# 两个主机生成顺序不同的规则文件。
unique_rules="$(printf '%s\n' "$rules" | sed -e 's/[[:space:]]\{1,\}$//' -e 's/^[[:space:]]\{1,\}//' -e '/^$/d' | LC_ALL=C sort -u)"
unique_count="$(printf '%s\n' "$unique_rules" | sed '/^$/d' | wc -l | tr -d ' ')"

mkdir -p -- "$(dirname -- "$output_path")"
{
  echo "# Android Baseline Profile (human readable)。由 scripts/bash/perf/generate_baseline_profile.sh"
  echo "# 在采集设备上以 \"$package\" 冷启动 $iterations 次后导出；重新生成会整体覆盖本文件。"
  echo '# 更新冷启动采集步骤见 docs/STARTUP_INITIALIZATION.md。'
  printf '%s\n' "$unique_rules"
} >"$output_path"

echo "baseline profile: $output_path ($unique_count rules)"
