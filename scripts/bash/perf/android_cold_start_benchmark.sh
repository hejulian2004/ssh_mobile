#!/usr/bin/env bash
# Linux/WSL Bash 版 Android 冷启动基线测量，与
# scripts/powershell/perf/android_cold_start_benchmark.ps1 逐条对齐：参数集合与默认
# 值、adb 探测顺序、设备选择规则、步骤顺序、轮询与超时口径、输出口径、失败即非零
# 退出。原生 Windows 主机用 PowerShell 版，Linux/WSL 主机用本脚本；任一侧改动都必须
# 同步另一侧。
#
# 采集方式：force-stop 后逐次 am start -W 启动 Full App，采集系统 Displayed/TotalTime
# 与 profile 构建的 startup_timings Dart 阶段耗时，输出 JSON/CSV 记录（设备、构建
# 模式、commit 与逐次数据）。
# 口径：点图标（近似 T0）到启动壳移除（首页或电源引导首帧）。
# 模拟器/设备的文件系统缓存不会在 force-stop 时清空，基线是“进程冷启动”，不是重启后
# 的首启；对比优化前后必须使用同一设备、同一构建模式与相同迭代数。
set -euo pipefail

script_name="$(basename -- "${BASH_SOURCE[0]}")"
repository_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"

device=''
build_mode='profile'
iterations=5
apk=''
package='com.example.ssh_mobile'
output_dir=''
settle_seconds=2
# 与 PowerShell 版一样：该参数只为对齐参数面而保留，测量回路目前固定 30 秒轮询截止。
# 任一侧让它生效时，另一侧与这个 30 秒硬编码必须一起改。
launch_timeout='90s'
use_aliyun_maven=false
optional_timings=false
skip_install=false

die() {
  echo "$script_name: $*" >&2
  exit 1
}

usage() {
  cat <<'USAGE'
用法：android_cold_start_benchmark.sh [--device <serial>] [--build-mode <profile|release>]
                                     [--iterations <n>] [--apk <file>] [--package <id>]
                                     [--output-dir <dir>] [--settle-seconds <n>]
                                     [--launch-timeout <90s>] [--use-aliyun-maven]
                                     [--optional-timings] [--skip-install]
对齐 PowerShell 版参数：-Device -BuildMode -Iterations -Apk -Package -OutputDir
-SettleSeconds -LaunchTimeout -UseAliyunMaven -OptionalTimings -SkipInstall
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device) device="${2:-}"; shift 2 ;;
    --build-mode) build_mode="${2:-}"; shift 2 ;;
    --iterations) iterations="${2:-}"; shift 2 ;;
    --apk) apk="${2:-}"; shift 2 ;;
    --package) package="${2:-}"; shift 2 ;;
    --output-dir) output_dir="${2:-}"; shift 2 ;;
    --settle-seconds) settle_seconds="${2:-}"; shift 2 ;;
    --launch-timeout) launch_timeout="${2:-}"; shift 2 ;;
    --use-aliyun-maven) use_aliyun_maven=true; shift ;;
    --optional-timings) optional_timings=true; shift ;;
    --skip-install) skip_install=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
done

# PowerShell 用 [ValidateSet('profile','release')] 拒绝其他值：这里等价地终止退出。
case "$build_mode" in
  profile|release) ;;
  *) die "build mode must be 'profile' or 'release': $build_mode" ;;
esac
[[ "$iterations" =~ ^[1-9][0-9]*$ ]] || die "--iterations must be a positive integer: $iterations"
[[ "$settle_seconds" =~ ^[0-9]+$ ]] || die "--settle-seconds must be a non-negative integer: $settle_seconds"

activity="$package/.MainActivity"
# PowerShell 侧用 [regex]::Escape($Package) 匹配 logcat，这里同样把点号转义掉。
package_pattern="${package//./\\.}"

# adb 探测顺序与 PowerShell 版一致：PATH 优先，其次 ANDROID_HOME/ANDROID_SDK_ROOT，
# 最后默认 SDK 目录（PowerShell 侧是 %LOCALAPPDATA%\Android\Sdk，这里是 $HOME 等价路径）。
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

# 等价于 PowerShell 的 ConvertTo-DisplayedMs：在行内找第一个 '+'，其后可选 `<num>s`
# 与 `<num>ms`，缺省记 0；整行没有 '+' 时视为解析失败（PowerShell 返回 $null）。
# 注意 PowerShell 的正向预设在两段之间没有分隔符，因此 `+1s+234ms` 在两侧都只算
# 1000ms；Android 实际输出是 `+1s234ms`，改动前不要"顺手修正"这个口径。
parse_displayed_ms() {
  local line="$1" tail seconds=0 millis=0
  tail="${line#*+}"
  [[ "$tail" != "$line" ]] || return 1
  if [[ "$tail" =~ ^([0-9]+)s ]]; then
    seconds="${BASH_REMATCH[1]}"
    tail="${tail#"${BASH_REMATCH[0]}"}"
  fi
  if [[ "$tail" =~ ^([0-9]+)ms ]]; then
    millis="${BASH_REMATCH[1]}"
  fi
  printf '%s\n' "$((seconds * 1000 + millis))"
}

# 等价于 PowerShell [math]::Round：四舍六入五成双（banker's rounding）。两个主机的
# 统计口径必须一致，所以这里不复刻“逢五进一”。
round_half_even() {
  awk -v value="$1" 'BEGIN {
    floor = int(value)
    if (value < 0 && floor != value) { floor -= 1 }
    delta = value - floor
    if (delta > 0.5) { print floor + 1; exit }
    if (delta < 0.5) { print floor; exit }
    if (floor % 2 == 0) { print floor } else { print floor + 1 }
  }'
}

# 等价于 PowerShell 的 Get-MedianMs：忽略空值、数值排序，奇数取中位数，偶数取中间两数
# 平均后按上面的 round_half_even 取整；无数据时输出空。
median_ms() {
  local values="$1" sorted count middle lower upper average
  sorted="$(printf '%s\n' "$values" | sed '/^$/d' | LC_ALL=C sort -n)"
  count="$(printf '%s\n' "$sorted" | sed '/^$/d' | wc -l | tr -d ' ')"
  if [[ "$count" -eq 0 ]]; then
    return 0
  fi
  middle="$((count / 2))"
  if ((count % 2 == 1)); then
    printf '%s\n' "$sorted" | sed -n "$((middle + 1))p"
    return 0
  fi
  lower="$(printf '%s\n' "$sorted" | sed -n "${middle}p")"
  upper="$(printf '%s\n' "$sorted" | sed -n "$((middle + 1))p")"
  average="$(awk -v a="$lower" -v b="$upper" 'BEGIN { printf "%.6f\n", (a + b) / 2 }')"
  round_half_even "$average"
}

json_escape() {
  local text="$1"
  text="${text//\\/\\\\}"
  text="${text//\"/\\\"}"
  text="${text//$'\t'/\\t}"
  text="${text//$'\r'/}"
  text="${text//$'\n'/ }"
  printf '%s' "$text"
}

json_number_or_null() {
  # 空串 → JSON null；否则原样输出设备给出的数值 token。
  if [[ -z "${1:-}" ]]; then
    printf 'null'
  else
    printf '%s' "$1"
  fi
}

# 从 startup_timings 原始 JSON 里取一个数值字段；缺失时输出空（等价 PowerShell 侧
# 解析后访问不存在的属性得到 $null）。
timing_field() {
  local raw="$1" key="$2"
  [[ -n "$raw" ]] || return 0
  printf '%s' "$raw" |
    grep -oE "\"$key\"[[:space:]]*:[[:space:]]*-?[0-9][0-9.]*" |
    head -n 1 |
    sed -E 's/.*:[[:space:]]*//' || true
}

adb="$(resolve_adb)" || die 'adb is unavailable; install Android platform-tools or set ANDROID_HOME.'

# 在线设备列表：跳过表头、只认 device/emulator 状态，与 PowerShell 版一致。
online_devices=()
while IFS= read -r serial; do
  [[ -n "$serial" ]] && online_devices+=("$serial")
done < <("$adb" devices | awk 'NR > 1 && NF >= 2 && ($2 == "device" || $2 == "emulator") { print $1 }')
online_list=''
for serial in ${online_devices[@]+"${online_devices[@]}"}; do
  [[ -z "$online_list" ]] || online_list+=', '
  online_list+="$serial"
done
if [[ -z "$device" ]]; then
  if [[ "${#online_devices[@]}" -ne 1 ]]; then
    die "Exactly one online device is required when --device is omitted; found: $online_list"
  fi
  device="${online_devices[0]}"
else
  device_online=false
  for serial in ${online_devices[@]+"${online_devices[@]}"}; do
    [[ "$serial" == "$device" ]] && device_online=true
  done
  if [[ "$device_online" == false ]]; then
    die "Device '$device' is not online; found: $online_list"
  fi
fi

model="$("$adb" -s "$device" shell getprop ro.product.model | head -n 1 |
  sed -e 's/[[:space:]]*$//' -e 's/^[[:space:]]*//')"

if [[ -z "$apk" ]]; then
  if ! command -v flutter >/dev/null 2>&1; then
    die 'flutter is unavailable on PATH; pass --apk to skip the build.'
  fi
  app_dir="$repository_root/apps/ssh_mobile_full"
  if [[ "$use_aliyun_maven" == true ]]; then
    # 仓库内置开关：settings/build.gradle.kts 据此优先使用阿里云 Maven 镜像。
    export USE_ALIYUN_MAVEN='true'
  fi
  build_status=0
  (cd -- "$app_dir" && flutter build apk "--$build_mode" --no-pub) || build_status=$?
  [[ "$build_status" -eq 0 ]] || die "flutter exited with code $build_status."
  apk="$app_dir/build/app/outputs/flutter-apk/app-$build_mode.apk"
fi
[[ -f "$apk" ]] || die "APK not found: $apk"

if [[ "$skip_install" == true ]]; then
  echo 'install skipped (--skip-install): measuring the currently installed/compiled state'
else
  install_status=0
  "$adb" -s "$device" install -r "$apk" >/dev/null || install_status=$?
  [[ "$install_status" -eq 0 ]] || die "adb exited with code $install_status."
fi

commit="$(git -C "$repository_root" rev-parse --short HEAD | tr -d '[:space:]')"
if [[ -n "$(git -C "$repository_root" status --porcelain)" ]]; then
  dirty=true
else
  dirty=false
fi
if [[ -z "$output_dir" ]]; then
  output_dir="$repository_root/build/cold_start/$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p -- "$output_dir"

need_timings=false
if [[ "$build_mode" == 'profile' ]]; then
  need_timings=true
fi
require_timings=false
if [[ "$need_timings" == true && "$optional_timings" == false ]]; then
  require_timings=true
fi

r_iteration=()
r_am_total=()
r_displayed=()
r_run_app_start=()
r_core_ready=()
r_runtime_ready=()
r_home_ready=()
r_cold_to_home=()
r_timings_raw=()

for ((index = 1; index <= iterations; index++)); do
  "$adb" -s "$device" shell am force-stop "$package" >/dev/null
  sleep "$settle_seconds"
  "$adb" -s "$device" logcat -c >/dev/null

  launch_status=0
  launch_out="$("$adb" -s "$device" shell am start -W -n "$activity")" || launch_status=$?
  if [[ "$launch_status" -ne 0 ]]; then
    joined="$(printf '%s\n' "$launch_out" | awk '{ printf "%s%s", (NR > 1 ? " / " : ""), $0 }')"
    die "am start failed: $joined"
  fi
  am_total=''
  while IFS= read -r line; do
    if [[ "$line" =~ ^TotalTime:[[:space:]]*([0-9]+) ]]; then
      am_total="${BASH_REMATCH[1]}"
    fi
  done <<<"$launch_out"

  displayed_ms=''
  displayed_ts=''
  timings=''
  timings_ts=''
  # Android 16 的 am -W 在异步转场时可能只回 WaitTime；此时以 logcat Displayed 为准。
  deadline="$((SECONDS + 30))"
  while ((SECONDS < deadline)); do
    if [[ "$need_timings" == false && -n "$displayed_ms" ]]; then break; fi
    if [[ "$need_timings" == true && -n "$displayed_ms" && -n "$timings" ]]; then break; fi
    log_dump="$("$adb" -s "$device" logcat -d -v epoch)"
    while IFS= read -r line; do
      if [[ -z "$displayed_ms" && "$line" =~ ^[[:space:]]*([0-9]+\.[0-9]+).*Displayed\ $package_pattern ]]; then
        line_ts="${BASH_REMATCH[1]}"
        parsed="$(parse_displayed_ms "$line" || true)"
        if [[ -n "$parsed" ]]; then
          displayed_ts="$line_ts"
          displayed_ms="$parsed"
        fi
      fi
      if [[ -z "$timings" && "$line" =~ ^[[:space:]]*([0-9]+\.[0-9]+).*startup_timings\ (\{.*)$ ]]; then
        timings_ts="${BASH_REMATCH[1]}"
        timings="${BASH_REMATCH[2]}"
      fi
    done <<<"$log_dump"
    sleep 0.5
  done

  if [[ -z "$displayed_ms" ]]; then
    die "Iteration ${index}: Displayed line not found in logcat."
  fi
  if [[ -z "$am_total" ]]; then
    am_total="$displayed_ms"
  fi
  if [[ "$require_timings" == true && -z "$timings" ]]; then
    die "Iteration ${index}: startup_timings line not found; run a profile build with --build-mode profile."
  fi

  cold_to_home=''
  if [[ -n "$timings_ts" ]]; then
    # T0 ≈ Displayed 时刻 - Displayed 时长；冷启动到首页 ≈ 就绪日志时刻 - T0。
    averaged="$(awk -v ts="$timings_ts" -v dts="$displayed_ts" -v dms="$displayed_ms" \
      'BEGIN { printf "%.6f\n", (ts - (dts - dms / 1000)) * 1000 }')"
    cold_to_home="$(round_half_even "$averaged")"
  fi

  run_app_start="$(timing_field "$timings" run_app_start)"
  core_ready="$(timing_field "$timings" core_ready)"
  runtime_ready="$(timing_field "$timings" runtime_ready)"
  home_ready="$(timing_field "$timings" home_ready)"

  r_iteration+=("$index")
  r_am_total+=("$am_total")
  r_displayed+=("$displayed_ms")
  r_run_app_start+=("$run_app_start")
  r_core_ready+=("$core_ready")
  r_runtime_ready+=("$runtime_ready")
  r_home_ready+=("$home_ready")
  r_cold_to_home+=("$cold_to_home")
  r_timings_raw+=("$timings")

  echo "iteration ${index}: total=${am_total}ms displayed=${displayed_ms}ms home_ready=${home_ready}ms cold_to_home=${cold_to_home}ms"
done

summary_am_total="$(median_ms "$(printf '%s\n' "${r_am_total[@]}")")"
summary_cold_to_home="$(median_ms "$(printf '%s\n' "${r_cold_to_home[@]}")")"
summary_runtime_ready="$(median_ms "$(printf '%s\n' "${r_runtime_ready[@]}")")"
summary_home_ready="$(median_ms "$(printf '%s\n' "${r_home_ready[@]}")")"

json_path="$output_dir/cold_start.json"
csv_path="$output_dir/cold_start.csv"
captured_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
apk_absolute="$(cd -- "$(dirname -- "$apk")" && printf '%s/%s\n' "$(pwd)" "$(basename -- "$apk")")"

csv_quote() {
  # PowerShell 的 ConvertTo-Csv 给每个字段加引号并把内部引号翻倍，这里保持一致；
  # startup_timings 单元格保留设备原始 JSON（PowerShell 那侧是解析后的对象渲染）。
  local text="${1:-}"
  text="${text//\"/\"\"}"
  printf '"%s"' "$text"
}

# JSON 与 PowerShell 的 ConvertTo-Json 输出结构对齐：字段顺序、null 语义、嵌套的
# startup_timings 对象都保持一致，便于两个主机的产物直接 diff。
{
  echo '{'
  echo "  \"captured_at\": \"$(json_escape "$captured_at")\","
  echo "  \"device\": \"$(json_escape "$device")\","
  echo "  \"model\": \"$(json_escape "$model")\","
  echo "  \"build_mode\": \"$(json_escape "$build_mode")\","
  echo "  \"package\": \"$(json_escape "$package")\","
  echo "  \"apk\": \"$(json_escape "$apk_absolute")\","
  echo "  \"commit\": \"$(json_escape "$commit")\","
  echo "  \"worktree_dirty\": $dirty,"
  echo '  "iterations": ['
  for ((index = 0; index < ${#r_iteration[@]}; index++)); do
    [[ "$index" -eq 0 ]] || echo ','
    echo '    {'
    echo "      \"iteration\": ${r_iteration[index]},"
    echo "      \"am_total_ms\": $(json_number_or_null "${r_am_total[index]}"),"
    echo "      \"displayed_ms\": $(json_number_or_null "${r_displayed[index]}"),"
    echo "      \"run_app_start_ms\": $(json_number_or_null "${r_run_app_start[index]}"),"
    echo "      \"core_ready_ms\": $(json_number_or_null "${r_core_ready[index]}"),"
    echo "      \"runtime_ready_ms\": $(json_number_or_null "${r_runtime_ready[index]}"),"
    echo "      \"home_ready_ms\": $(json_number_or_null "${r_home_ready[index]}"),"
    echo "      \"cold_to_home_ms\": $(json_number_or_null "${r_cold_to_home[index]}"),"
    if [[ -n "${r_timings_raw[index]}" ]]; then
      echo "      \"startup_timings\": ${r_timings_raw[index]}"
    else
      echo '      "startup_timings": null'
    fi
    printf '    }'
  done
  echo ''
  echo '  ],'
  echo '  "summary": {'
  echo "    \"am_total_median_ms\": $(json_number_or_null "$summary_am_total"),"
  echo "    \"cold_to_home_median_ms\": $(json_number_or_null "$summary_cold_to_home"),"
  echo "    \"runtime_ready_median_ms\": $(json_number_or_null "$summary_runtime_ready"),"
  echo "    \"home_ready_median_ms\": $(json_number_or_null "$summary_home_ready")"
  echo '  }'
  echo '}'
} >"$json_path"

{
  echo 'iteration,am_total_ms,displayed_ms,run_app_start_ms,core_ready_ms,runtime_ready_ms,home_ready_ms,cold_to_home_ms,startup_timings'
  for ((index = 0; index < ${#r_iteration[@]}; index++)); do
    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
      "$(csv_quote "${r_iteration[index]}")" \
      "$(csv_quote "${r_am_total[index]}")" \
      "$(csv_quote "${r_displayed[index]}")" \
      "$(csv_quote "${r_run_app_start[index]}")" \
      "$(csv_quote "${r_core_ready[index]}")" \
      "$(csv_quote "${r_runtime_ready[index]}")" \
      "$(csv_quote "${r_home_ready[index]}")" \
      "$(csv_quote "${r_cold_to_home[index]}")" \
      "$(csv_quote "${r_timings_raw[index]}")"
  done
} >"$csv_path"

echo "device=$model ($device) build=$build_mode commit=$commit dirty=$dirty iterations=$iterations"
echo "am_total_median_ms: $summary_am_total"
echo "cold_to_home_median_ms: $summary_cold_to_home"
echo "runtime_ready_median_ms: $summary_runtime_ready"
echo "home_ready_median_ms: $summary_home_ready"
echo "report: $json_path"
echo "csv: $csv_path"
