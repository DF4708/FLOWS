#!/bin/sh
# -----------------------------------------------------------------------------
# Copyright (c) 2026 David B. Foster. All rights reserved.
# -----------------------------------------------------------------------------
#
# The live screen sweep (docs/plans/design-screens.md section 11). It builds
# the Debug app (which has the sweep compiled in), runs it with the sweep's
# environment, waits for the app's one result line, prints it and exits
# non-zero when the sweep failed or never finished.
#
#   screen_sweep.sh [mac|ios] [state] [WxH] [seed:count]
#
#   mac|ios     the Mac build, or the iPhone simulator (default mac)
#   state       planning | routes | tripOptions | driving (default planning)
#   WxH         a virtual screen, any frozen size on any device (default: real)
#   seed:count  the random seed and how many events (default 1:60)
#
# On iOS the device is SIM_NAME (default "iPhone 17"), or any simulator name:
# "iPad Pro 11-inch (M5)", "iPad Pro 13-inch (M5)". Violations are printed as
# they happen and are also in the app's journal (flows_diag.log).
# Real finger flings and real audio stay a hand walk.
set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
PLATFORM="${1:-mac}"
STATE="${2:-planning}"
SIZE="${3:-}"
RUN="${4:-1:60}"
WAIT="${SWEEP_TIMEOUT:-240}"
OUT="${TMPDIR:-/tmp}/flows_sweep"
DD="$OUT/derived"
LOG="$OUT/sweep_${PLATFORM}_${STATE}.log"
mkdir -p "$OUT"
: > "$LOG"

case "$STATE" in
  planning | routes | tripOptions | driving) ;;
  *) echo "state must be planning, routes, tripOptions or driving" >&2; exit 2 ;;
esac

# Waits for the RESULT line in the log, up to WAIT seconds.
wait_for_result() {
  waited=0
  while [ "$waited" -lt "$WAIT" ]; do
    if grep -q '\[sweep\] RESULT' "$LOG"; then return 0; fi
    sleep 2
    waited=$((waited + 2))
  done
  return 1
}

finish() {
  grep '\[sweep\] ' "$LOG" || true
  if ! grep -q '\[sweep\] RESULT' "$LOG"; then
    echo "sweep: no result line within ${WAIT}s (see $LOG)" >&2
    exit 1
  fi
  if grep -q '\[sweep\] RESULT pass' "$LOG"; then exit 0; fi
  exit 1
}

# At most one FLOWS copy at any time: quit the running one the polite way,
# wait until no FLOWS process is left, and only then stop it by force.
quit_flows() {
  osascript -e 'tell application id "com.flows.app.mac" to quit' > /dev/null 2>&1 || true
  n=0
  while pgrep -f "FLOWS.app/Contents/MacOS/FLOWS" > /dev/null 2>&1; do
    n=$((n + 1))
    if [ "$n" -gt 15 ]; then pkill -f "FLOWS.app/Contents/MacOS/FLOWS" 2> /dev/null || true; fi
    if [ "$n" -gt 25 ]; then break; fi
    sleep 1
  done
}

cd "$REPO/apple"
case "$PLATFORM" in
  mac)
    xcodebuild -project FLOWS.xcodeproj -scheme FLOWS-macOS -configuration Debug \
      -destination 'platform=macOS' -derivedDataPath "$DD" build > "$OUT/build_mac.log" 2>&1 \
      || { tail -30 "$OUT/build_mac.log" >&2; echo "sweep: the Mac build failed" >&2; exit 1; }
    APP="$DD/Build/Products/Debug/FLOWS.app"
    # Launched through Launch Services (`open -n`), never by running the
    # binary from the shell: a shell-launched app is not "responsible" for
    # its own privacy prompts and TCC kills it (TCCServiceVoiceBanking). Its
    # stdout is not ours then, so the results are read from the app's journal
    # (the sweep writes every line there too), from where this run began.
    JOURNAL="$HOME/Library/Containers/com.flows.app.mac/Data/Library/Caches/flows_diag.log"
    START=$(wc -c < "$JOURNAL" 2> /dev/null || echo 0)
    quit_flows
    trap quit_flows EXIT
    open -n --env "FLOWS_SWEEP=$RUN" --env "FLOWS_SWEEP_STATE=$STATE" \
      --env "FLOWS_SWEEP_SIZE=$SIZE" "$APP"
    waited=0
    while [ "$waited" -lt "$WAIT" ]; do
      tail -c +"$((START + 1))" "$JOURNAL" 2> /dev/null | grep '\[sweep\] ' > "$LOG" || true
      if grep -q '\[sweep\] RESULT' "$LOG"; then break; fi
      sleep 2
      waited=$((waited + 2))
    done
    quit_flows
    finish
    ;;
  ios)
    NAME="${SIM_NAME:-iPhone 17}"
    xcodebuild -project FLOWS.xcodeproj -scheme FLOWS-iOS -configuration Debug \
      -destination "platform=iOS Simulator,name=$NAME" -derivedDataPath "$DD" build \
      > "$OUT/build_ios.log" 2>&1 \
      || { tail -30 "$OUT/build_ios.log" >&2; echo "sweep: the iOS build failed" >&2; exit 1; }
    APP="$DD/Build/Products/Debug-iphonesimulator/FLOWS.app"
    xcrun simctl boot "$NAME" 2> /dev/null || true
    xcrun simctl bootstatus "$NAME" -b > /dev/null 2>&1 || true
    xcrun simctl install "$NAME" "$APP"
    BUNDLE="com.wizeman555.flows"
    SIMCTL_CHILD_FLOWS_SWEEP="$RUN" SIMCTL_CHILD_FLOWS_SWEEP_STATE="$STATE" \
      SIMCTL_CHILD_FLOWS_SWEEP_SIZE="$SIZE" \
      xcrun simctl launch --console-pty --terminate-running-process "$NAME" "$BUNDLE" \
      > "$LOG" 2>&1 &
    PID=$!
    wait_for_result || true
    kill "$PID" 2> /dev/null || true
    xcrun simctl terminate "$NAME" "$BUNDLE" 2> /dev/null || true
    finish
    ;;
  *)
    echo "usage: $0 [mac|ios] [state] [WxH] [seed:count]" >&2
    exit 2
    ;;
esac
