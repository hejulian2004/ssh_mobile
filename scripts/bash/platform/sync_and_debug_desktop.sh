#!/usr/bin/env bash
# Syncs local macOS changes to a remote Windows checkout over SSH+Git,
# builds macOS and Windows desktop apps in parallel, and optionally launches
# or probes cross-subnet connectivity for joint debugging.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

WIN_HOST="${SSH_MOBILE_WIN_HOST:-vcc-h}"
WIN_REPO="${SSH_MOBILE_WIN_REPO:-D:\\coding\\ssh_mobile}"
BUILD_MODE="debug"
DO_SYNC=1
DO_BUILD=1
DO_MAC=1
DO_WIN=1
DO_LAUNCH=0
DO_PROBE=0
RESET_WIN=0

# Prints usage instructions and available flags.
usage() {
  cat <<'EOF'
Usage: sync_and_debug_desktop.sh [options]

Options:
  --host <alias>      SSH host alias for the Windows machine (default: vcc-h)
  --win-repo <path>   Repository path on Windows (default: D:\coding\ssh_mobile)
  --mode <mode>       Flutter build mode: debug or release (default: debug)
  --reset-win         Reset tracked changes under apps/ native/ packages/ on Windows before applying patch
  --no-sync           Skip Git patch sync to Windows
  --no-build          Skip building (useful with --launch to start existing builds)
  --no-mac            Skip macOS build/launch
  --no-win            Skip Windows build/launch
  --launch            Launch macOS and Windows apps after building
  --probe             Print Mac/Windows IPs, ping latency, and LAN Share port status
  -h, --help          Show this help message
EOF
}

# Parses command-line flags into script configuration variables.
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --host)
        WIN_HOST="$2"
        shift 2
        ;;
      --win-repo)
        WIN_REPO="$2"
        shift 2
        ;;
      --mode)
        BUILD_MODE="$2"
        shift 2
        ;;
      --reset-win)
        RESET_WIN=1
        shift
        ;;
      --no-sync)
        DO_SYNC=0
        shift
        ;;
      --no-build)
        DO_BUILD=0
        shift
        ;;
      --no-mac)
        DO_MAC=0
        shift
        ;;
      --no-win)
        DO_WIN=0
        shift
        ;;
      --launch)
        DO_LAUNCH=1
        shift
        ;;
      --probe)
        DO_PROBE=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        echo "Unknown argument: $1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done
  if [[ "${BUILD_MODE}" != "debug" && "${BUILD_MODE}" != "release" ]]; then
    echo "Unsupported build mode: ${BUILD_MODE} (use debug or release)" >&2
    exit 2
  fi
}

# Applies the Git diff from Windows HEAD to the local working tree onto Windows
# without touching unrelated paths such as third_party/.
sync_windows_repo() {
  local win_head
  win_head="$(ssh "${WIN_HOST}" "git -C \"${WIN_REPO}\" rev-parse HEAD" | tr -d '\r\n')"
  if [[ -z "${win_head}" ]]; then
    echo "Failed to read HEAD commit from ${WIN_HOST}:${WIN_REPO}" >&2
    exit 1
  fi
  if [[ "${RESET_WIN}" -eq 1 ]]; then
    echo "[sync] Resetting apps/ native/ packages/ on ${WIN_HOST}..."
    ssh "${WIN_HOST}" "git -C \"${WIN_REPO}\" checkout -- apps/ native/ packages/ && git -C \"${WIN_REPO}\" clean -fd -- apps/ native/ packages/"
  fi
  local patch_bytes
  patch_bytes="$(git -C "${REPO_ROOT}" diff "${win_head}" -- apps/ native/ packages/ | wc -c | tr -d ' ')"
  if [[ "${patch_bytes}" -ne 0 ]]; then
    echo "[sync] Applying ${patch_bytes}-byte diff (${win_head:0:8} -> local) to ${WIN_HOST}..."
    git -C "${REPO_ROOT}" diff "${win_head}" -- apps/ native/ packages/ \
      | ssh "${WIN_HOST}" "git -C \"${WIN_REPO}\" apply --check -"
    git -C "${REPO_ROOT}" diff "${win_head}" -- apps/ native/ packages/ \
      | ssh "${WIN_HOST}" "git -C \"${WIN_REPO}\" apply -"
  fi
  local untracked
  untracked="$(git -C "${REPO_ROOT}" ls-files --others --exclude-standard -- apps/ native/ packages/)"
  if [[ -n "${untracked}" ]]; then
    echo "[sync] Syncing untracked files under apps/ native/ packages/..."
    printf '%s\n' "${untracked}" | COPYFILE_DISABLE=1 tar -C "${REPO_ROOT}" -cf - -T - \
      | ssh "${WIN_HOST}" "tar -C \"${WIN_REPO}\" -xf -"
  fi
  echo "[sync] Sync completed cleanly."
}

# Stops any running ssh_mobile.exe on Windows and clears stale native_assets
# hook outputs so Rust changes are always rebuilt into network_ffi.dll.
stop_windows_app() {
  ssh "${WIN_HOST}" "powershell -NoProfile -Command \"Get-Process -Name ssh_mobile -ErrorAction SilentlyContinue | Stop-Process -Force; Remove-Item -Recurse -Force '${WIN_REPO}\\.dart_tool\\hooks_runner\\ssh_mobile_network_native' -ErrorAction SilentlyContinue; Remove-Item -Recurse -Force '${WIN_REPO}\\.dart_tool\\hooks_runner\\shared\\ssh_mobile_network_native' -ErrorAction SilentlyContinue; Remove-Item -Force '${WIN_REPO}\\apps\\ssh_mobile_full\\build\\windows\\x64\\runner\\Debug\\network_ffi.dll' -ErrorAction SilentlyContinue; Remove-Item -Force '${WIN_REPO}\\apps\\ssh_mobile_full\\build\\windows\\x64\\runner\\Release\\network_ffi.dll' -ErrorAction SilentlyContinue; exit 0\""
}

# Builds macOS and Windows desktop apps in parallel and waits for both results.
build_desktop_apps() {
  local mac_pid=""
  local win_pid=""
  local mac_status=0
  local win_status=0

  if [[ "${DO_MAC}" -eq 1 ]]; then
    echo "[build] Starting macOS (${BUILD_MODE}) build..."
    (
      cd "${REPO_ROOT}/apps/ssh_mobile_full"
      flutter build macos "--${BUILD_MODE}"
    ) &
    mac_pid=$!
  fi

  if [[ "${DO_WIN}" -eq 1 ]]; then
    echo "[build] Stopping old ssh_mobile.exe and starting Windows (${BUILD_MODE}) build..."
    stop_windows_app
    ssh "${WIN_HOST}" "cd /d \"${WIN_REPO}\\apps\\ssh_mobile_full\" && flutter build windows --${BUILD_MODE}" &
    win_pid=$!
  fi

  if [[ -n "${mac_pid}" ]]; then
    wait "${mac_pid}" || mac_status=$?
  fi
  if [[ -n "${win_pid}" ]]; then
    wait "${win_pid}" || win_status=$?
  fi

  if [[ "${mac_status}" -ne 0 || "${win_status}" -ne 0 ]]; then
    echo "[build] Failed (macOS=${mac_status}, Windows=${win_status})." >&2
    exit 1
  fi
  echo "[build] Completed successfully."
}

# Launches the built macOS app locally and starts the built Windows exe in the
# interactive desktop session via a one-shot scheduled task.
launch_apps() {
  local mac_dir="Debug"
  local win_dir="Debug"
  if [[ "${BUILD_MODE}" == "release" ]]; then
    mac_dir="Release"
    win_dir="Release"
  fi

  if [[ "${DO_MAC}" -eq 1 ]]; then
    local mac_app="${REPO_ROOT}/apps/ssh_mobile_full/build/macos/Build/Products/${mac_dir}/ssh_mobile.app"
    if [[ -d "${mac_app}" ]]; then
      echo "[launch] Opening ${mac_app}"
      open "${mac_app}"
    else
      echo "[launch] macOS app bundle not found: ${mac_app}" >&2
    fi
  fi

  if [[ "${DO_WIN}" -eq 1 ]]; then
    local win_exe="${WIN_REPO}\\apps\\ssh_mobile_full\\build\\windows\\x64\\runner\\${win_dir}\\ssh_mobile.exe"
    echo "[launch] Launching ${win_exe} on ${WIN_HOST} interactive desktop..."
    ssh "${WIN_HOST}" "powershell -NoProfile -Command \"\$task='SshMobileDebugLaunch'; schtasks /Create /TN \$task /TR '\\\"${win_exe}\\\"' /SC ONCE /ST 23:59 /F /IT | Out-Null; schtasks /Run /TN \$task | Out-Null; Start-Sleep -Seconds 2; schtasks /Delete /TN \$task /F | Out-Null\""
  fi
}

# Probes Mac/Windows RFC1918 IPv4 addresses, cross-subnet ICMP reachability,
# and whether LAN Share ports (53317/TCP, 53318/UDP) are listening on both sides.
probe_connectivity() {
  echo "=== macOS IPv4 interfaces ==="
  ifconfig | grep -E "^[a-z0-9]+:|inet " | grep -B1 "inet " || true

  echo "=== Windows (${WIN_HOST}) IPv4 interfaces ==="
  local win_ips
  win_ips="$(ssh "${WIN_HOST}" "powershell -NoProfile -Command \"[Console]::OutputEncoding=[Text.Encoding]::UTF8; Get-NetIPAddress -AddressFamily IPv4 | Where-Object { \$_.IPAddress -notlike '127.*' -and \$_.IPAddress -notlike '169.254.*' } | Select-Object InterfaceAlias,IPAddress,PrefixLength | Format-Table -AutoSize\"" | LC_ALL=C tr -d '\r')"
  echo "${win_ips}"

  echo "=== LAN Share listening ports (53317/TCP, 53318/UDP) ==="
  echo "[macOS]"
  lsof -nP -iTCP:53317 -sTCP:LISTEN -iUDP:53318 2>/dev/null || echo "  (not listening)"
  echo "[Windows]"
  ssh "${WIN_HOST}" "powershell -NoProfile -Command \"[Console]::OutputEncoding=[Text.Encoding]::UTF8; Get-NetTCPConnection -LocalPort 53317 -State Listen -ErrorAction SilentlyContinue | Select-Object LocalAddress,LocalPort,OwningProcess | Format-Table -AutoSize; Get-NetUDPEndpoint -LocalPort 53318 -ErrorAction SilentlyContinue | Select-Object LocalAddress,LocalPort,OwningProcess | Format-Table -AutoSize\"" | LC_ALL=C tr -d '\r' || true

  local target_ip=""
  target_ip="$(printf '%s\n' "${win_ips}" | awk '/172\.(1[6-9]|2[0-9]|3[0-1])\.|10\.|192\.168\./ && $0 !~ /WSL|192\.168\.137\./ {for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) {print $i; exit}}' || true)"
  if [[ -n "${target_ip}" ]]; then
    echo "=== Ping Windows (${target_ip}) from macOS ==="
    ping -c 2 -W 2000 "${target_ip}" || true
  fi
}

# Main entry point orchestrating sync, build, launch, and connectivity probe.
main() {
  parse_args "$@"
  if [[ "${DO_SYNC}" -eq 1 && "${DO_WIN}" -eq 1 ]]; then
    sync_windows_repo
  fi
  if [[ "${DO_BUILD}" -eq 1 && ( "${DO_MAC}" -eq 1 || "${DO_WIN}" -eq 1 ) ]]; then
    build_desktop_apps
  fi
  if [[ "${DO_LAUNCH}" -eq 1 ]]; then
    launch_apps
    if [[ "${DO_PROBE}" -eq 1 ]]; then
      sleep 4
    fi
  fi
  if [[ "${DO_PROBE}" -eq 1 ]]; then
    probe_connectivity
  fi
}

main "$@"
