#!/usr/bin/env bash
# FieldLog — build, test and run on the iOS Simulator with one command.
#
#   ./run.sh               Build and launch the app (starts the local sync stub too)
#   ./run.sh test          Run unit + UI tests (starts the stub first)
#   ./run.sh test unit     Run only the unit tests
#   ./run.sh test ui       Run only the UI test
#   ./run.sh stop          Stop the stub server started by this script
#
# Environment overrides:
#   FIELDLOG_STUB_PORT   port for the stub (default 8080)
#   FIELDLOG_FAIL_FIRST  how many upload attempts per visit the stub rejects (default 1)
set -euo pipefail
cd "$(dirname "$0")"

PORT="${FIELDLOG_STUB_PORT:-8080}"
FAIL_FIRST="${FIELDLOG_FAIL_FIRST:-1}"
SYNC_URL="http://127.0.0.1:${PORT}"
DATA_DIR=".stub-data"
STUB_LOG="${DATA_DIR}/stub.log"
STUB_PID_FILE="${DATA_DIR}/stub.pid"
DERIVED="${DATA_DIR}/derived"
BUNDLE_ID="dev.fieldlog.app"
APP_PATH="${DERIVED}/Build/Products/Debug-iphonesimulator/FieldLog.app"

info() { printf '  %s\n' "$*"; }
step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
fail() { printf '\n\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

stub_healthy() {
  curl -fsS --max-time 1 "${SYNC_URL}/health" >/dev/null 2>&1
}

ensure_project() {
  if [ ! -d FieldLog.xcodeproj ]; then
    command -v xcodegen >/dev/null 2>&1 || fail "FieldLog.xcodeproj is missing and xcodegen is not installed (brew install xcodegen)"
    info "Generating FieldLog.xcodeproj with XcodeGen"
    xcodegen generate --quiet
  fi
}

ensure_stub() {
  mkdir -p "$DATA_DIR"
  if stub_healthy; then
    info "Sync stub already running at ${SYNC_URL}"
    return
  fi

  nohup python3 Stub/stub_server.py \
    --port "$PORT" \
    --fail-first "$FAIL_FIRST" \
    --out-dir "${DATA_DIR}/received" \
    >"$STUB_LOG" 2>&1 &
  echo $! >"$STUB_PID_FILE"

  for _ in $(seq 1 50); do
    if stub_healthy; then
      info "Sync stub listening at ${SYNC_URL} (log: ${STUB_LOG})"
      return
    fi
    sleep 0.1
  done

  cat "$STUB_LOG" >&2 || true
  fail "The sync stub did not start on port ${PORT}. Try: FIELDLOG_STUB_PORT=9090 ./run.sh"
}

stop_stub() {
  if [ -f "$STUB_PID_FILE" ]; then
    local pid
    pid="$(cat "$STUB_PID_FILE")"
    if kill "$pid" 2>/dev/null; then
      info "Stopped sync stub (pid ${pid})"
    else
      info "Sync stub was not running"
    fi
    rm -f "$STUB_PID_FILE"
  else
    info "No sync stub started by this script is running."
  fi
}

pick_simulator() {
  xcrun simctl list devices available --json | python3 -c '
import json, re, sys

devices = json.load(sys.stdin)["devices"]
candidates = []
for runtime, entries in devices.items():
    match = re.search(r"iOS-(\d+)(?:-(\d+))?(?:-(\d+))?", runtime)
    if not match:
        continue
    version = tuple(int(part) for part in match.groups() if part is not None)
    for index, device in enumerate(entries):
        if not device.get("isAvailable", True):
            continue
        if not device["name"].startswith("iPhone"):
            continue
        booted = 1 if device.get("state") == "Booted" else 0
        candidates.append((booted, version, -index, device["name"], device["udid"]))

if not candidates:
    sys.exit(1)

candidates.sort(reverse=True)
print(candidates[0][4])
'
}

build_app() {
  local udid="$1"
  step "Building FieldLog for the simulator"
  mkdir -p "$DATA_DIR"
  if ! xcodebuild \
    -project FieldLog.xcodeproj \
    -scheme FieldLog \
    -configuration Debug \
    -destination "platform=iOS Simulator,id=${udid}" \
    -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO \
    build >"${DATA_DIR}/build.log" 2>&1; then
    grep -E "error:|BUILD FAILED" "${DATA_DIR}/build.log" | head -n 20 >&2 || true
    printf 'Last lines of the build log:\n' >&2
    tail -n 25 "${DATA_DIR}/build.log" >&2
    fail "Build failed (full log: ${DATA_DIR}/build.log)"
  fi
  [ -d "$APP_PATH" ] || fail "Build finished but ${APP_PATH} is missing"
  info "Build succeeded"
}

cmd_run() {
  ensure_project
  ensure_stub

  SIM_UDID="$(pick_simulator)" || fail "No available iPhone simulator found. Install an iOS runtime in Xcode."
  info "Simulator: ${SIM_UDID}"
  build_app "$SIM_UDID"

  step "Launching on the simulator"
  xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
  open -a Simulator >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null 2>&1 || true

  xcrun simctl install "$SIM_UDID" "$APP_PATH"
  SIMCTL_CHILD_FIELDLOG_SYNC_URL="$SYNC_URL" xcrun simctl launch "$SIM_UDID" "$BUNDLE_ID" >/dev/null

  printf '\n\033[1mFieldLog is running.\033[0m\n'
  info "Sync stub: ${SYNC_URL}  (log: ${STUB_LOG})"
  info "The stub rejects the first upload of every new visit on purpose (503)."
  info "The app shows it as \"Retrying\" and syncs it automatically a second later."
  info "Accepted visits are saved in ${DATA_DIR}/received/."
  info "Stop the stub with: ./run.sh stop"
}

cmd_test() {
  local scope="${1:-all}"
  ensure_project
  ensure_stub

  SIM_UDID="$(pick_simulator)" || fail "No available iPhone simulator found. Install an iOS runtime in Xcode."
  step "Running tests (${scope}) on simulator ${SIM_UDID}"

  local xcodebuild_args=(
    -project FieldLog.xcodeproj
    -scheme FieldLog
    -configuration Debug
    -destination "platform=iOS Simulator,id=${SIM_UDID}"
    -derivedDataPath "$DERIVED"
    CODE_SIGNING_ALLOWED=NO
  )
  case "$scope" in
    unit) xcodebuild_args+=(-only-testing:FieldLogTests) ;;
    ui) xcodebuild_args+=(-only-testing:FieldLogUITests) ;;
    all) ;;
    *) fail "Unknown test scope '${scope}' (use: unit, ui, or all)" ;;
  esac

  set +e
  TEST_RUNNER_FIELDLOG_SYNC_URL="$SYNC_URL" xcodebuild "${xcodebuild_args[@]}" test >"${DATA_DIR}/test.log" 2>&1
  local result=$?
  set -e

  grep -E "Test Case '-\[|Test case '.*' (passed|failed)|Executed [0-9]+ tests?|TEST (SUCCEEDED|FAILED)|error:" "${DATA_DIR}/test.log" | tail -n 60 || true

  if [ "$result" -ne 0 ]; then
    grep -E "error:|XCTAssert|failed \(|TEST FAILED" "${DATA_DIR}/test.log" | head -n 20 >&2 || true
    printf 'Last lines of the test log:\n' >&2
    tail -n 25 "${DATA_DIR}/test.log" >&2
    fail "Tests failed (full log: ${DATA_DIR}/test.log)"
  fi
  printf '\n\033[1mAll tests passed.\033[0m\n'
}

case "${1:-run}" in
  run) cmd_run ;;
  test) cmd_test "${2:-all}" ;;
  stop) stop_stub ;;
  -h|--help|help)
    awk 'NR > 1 { if ($0 ~ /^#/) { sub(/^# ?/, ""); print } else { exit } }' "$0"
    ;;
  *)
    echo "Usage: ./run.sh [run | test [unit|ui] | stop]" >&2
    exit 2
    ;;
esac
