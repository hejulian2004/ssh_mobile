#!/usr/bin/env bash

# Collect Network Protocol V2 coverage across the shared
# `packages/infrastructure/network_native_service` owner and the Full App's
# compatibility wrapper/trace adapter.

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
APP_DIR="$ROOT_DIR/apps/ssh_mobile_full"
SERVICE_DIR="$ROOT_DIR/packages/infrastructure/network_native_service"
MINIMUM="${CLIENT_COVERAGE_MINIMUM:-90}"
FLUTTER_TIMEOUT="${CLIENT_FLUTTER_COVERAGE_TIMEOUT:-30m}"
FLUTTER_BIN="${CLIENT_FLUTTER_BIN:-flutter}"
RUN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ssh-mobile-client-coverage.XXXXXX")"
FLUTTER_CONFIG_ROOT="$RUN_DIR/flutter-config"

cleanup() {
  rm -rf "$RUN_DIR"
}
trap cleanup EXIT

for argument in "$@"; do
  case "$argument" in
    --no-bootstrap)
      # Dependencies are intentionally not bootstrapped by this focused gate.
      ;;
    *)
      echo "Unknown client coverage option: $argument" >&2
      exit 64
      ;;
  esac
done

if ! [[ "$MINIMUM" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  echo "CLIENT_COVERAGE_MINIMUM must be numeric: $MINIMUM" >&2
  exit 64
fi
if [[ "$FLUTTER_BIN" == */* ]]; then
  if [[ ! -x "$FLUTTER_BIN" ]]; then
    echo "Flutter runner is not executable: $FLUTTER_BIN" >&2
    exit 69
  fi
elif ! command -v "$FLUTTER_BIN" >/dev/null 2>&1; then
  echo "Flutter runner is required for client coverage: $FLUTTER_BIN" >&2
  exit 69
fi
if ! command -v dart >/dev/null 2>&1; then
  echo 'dart is required for client coverage.' >&2
  exit 69
fi

mkdir -p "$FLUTTER_CONFIG_ROOT"

run_coverage_test() {
  local workdir="$1"
  local test_file="$2"
  local prefix="$3"
  local coverage_name="${prefix}-$(basename "${test_file%.dart}")-lcov.info"
  local coverage_file="$RUN_DIR/$coverage_name"
  echo "Running isolated coverage: $prefix/$test_file"
  local coverage_status=0
  if (
    cd "$workdir" && env \
      XDG_CONFIG_HOME="$FLUTTER_CONFIG_ROOT" \
      HTTP_PROXY= HTTPS_PROXY= http_proxy= https_proxy= \
      ALL_PROXY= all_proxy= \
      SSH_MOBILE_WINDOWS_PROXY= \
      NO_PROXY=localhost,127.0.0.1,::1 \
      no_proxy=localhost,127.0.0.1,::1 \
      timeout "$FLUTTER_TIMEOUT" \
      "$FLUTTER_BIN" test --no-pub --no-test-assets \
        --coverage --coverage-path "$coverage_file" \
        --reporter expanded "$test_file"
  ); then
    echo "$coverage_file"
    return 0
  else
    coverage_status=$?
    if [[ "$coverage_status" == '124' || "$coverage_status" == '137' ]]; then
      echo "Flutter coverage timed out for $prefix/$test_file; run this gate on Windows or CI with a working Flutter VM Service." >&2
    fi
    echo "Client Network V2 test failed: $prefix/$test_file" >&2
    return 1
  fi
}

echo "Client Network V2 coverage threshold: ${MINIMUM}%"
echo 'Client coverage scope: packages/infrastructure/network_native_service/lib/ and apps/ssh_mobile_full/lib/services/network/'
echo "Coverage artifacts: $RUN_DIR"
echo "Flutter runner: $FLUTTER_BIN"

service_tests=(
  test/network_protocol_v2_codec_test.dart
  test/network_protocol_v2_codec_commands_test.dart
  test/network_protocol_v2_codec_events_test.dart
  test/network_protocol_v2_codec_stream_events_test.dart
  test/network_protocol_v2_codec_transfer_progress_test.dart
  test/transfer_transport_test.dart
  test/transfer_transport_gateway_test.dart
  test/keyed_network_identity_service_test.dart
)

app_tests=(
  test/services/network/network_identity_service_test.dart
  test/app/realtime_feature_adapters_test.dart
  test/app/app_runtime_test.dart
)

service_args=()
for test_file in "${service_tests[@]}"; do
  coverage_file="$(run_coverage_test "$SERVICE_DIR" "$test_file" "network_native_service")" || exit 1
  service_args+=("--file=$coverage_file")
done

app_args=()
for test_file in "${app_tests[@]}"; do
  coverage_file="$(run_coverage_test "$APP_DIR" "$test_file" "ssh_mobile_full")" || exit 1
  app_args+=("--file=$coverage_file")
done

coverage_base_ref="${CLIENT_COVERAGE_BASE_REF:-${CI_BASE_SHA:-${GITHUB_BASE_SHA:-${GITHUB_EVENT_BEFORE:-}}}}"
service_source_args=(--source-root=lib/)
app_source_args=(--source-root=lib/services/network/)
if [[ -n "$coverage_base_ref" ]]; then
  service_source_args+=("--base-ref=$coverage_base_ref")
  app_source_args+=("--base-ref=$coverage_base_ref")
fi

(cd "$SERVICE_DIR" && dart run "$APP_DIR/tool/check_coverage.dart" \
  --minimum="$MINIMUM" \
  --details \
  "${service_args[@]}" \
  "${service_source_args[@]}" \
  --include=lib/) || exit 1

(cd "$APP_DIR" && dart run tool/check_coverage.dart \
  --minimum="$MINIMUM" \
  --details \
  "${app_args[@]}" \
  "${app_source_args[@]}" \
  --include=lib/services/network/) || exit 1
