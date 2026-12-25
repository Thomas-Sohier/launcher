#!/usr/bin/env bash
# switch_launcher: one session of the version this script ships with. Starts
# the OSD daemon (gamescope only) and the embedder, then restores the screens
# and InputPlumber however the launcher ended. Run by start-embedder.sh.
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
EMBEDDER_BIN="${BUNDLE_DIR}/switch_launcher_embedder"
DAEMON_BIN="${SWITCH_LAUNCHER_DAEMON_BIN:-${BUNDLE_DIR}/bin/switch-launcherd}"
BACKEND="${SWITCH_LAUNCHER_BACKEND:-gamescope}"
# The launcher bounds its own orderly shutdown to about 9 s.
STOP_SECONDS="${SWITCH_LAUNCHER_STOP_SECONDS:-12}"

# One socket per run: a second launch must not take over the first one's OSD.
SOCK="${XDG_RUNTIME_DIR:-/tmp}/switch-launcher/osd-$$.sock"

daemon_pid=""
embedder_pid=""
embedder_started=0

# The daemon blocks SIGTERM until its event loop runs: one stuck before that
# would hold the launcher back for good, hence SIGKILL after 1 s.
stop_daemon() {
  [ -n "$daemon_pid" ] || return 0
  kill "$daemon_pid" 2>/dev/null || true
  for _ in $(seq 1 50); do
    kill -0 "$daemon_pid" 2>/dev/null || break
    sleep 0.02
  done
  kill -KILL "$daemon_pid" 2>/dev/null || true
  wait "$daemon_pid" 2>/dev/null || true
  daemon_pid=""
  rm -f "$SOCK"
}

stop_embedder() {
  [ -n "$embedder_pid" ] || return 0
  if kill -0 "$embedder_pid" 2>/dev/null; then
    kill "$embedder_pid" 2>/dev/null || true
    for _ in $(seq 1 $((STOP_SECONDS * 20))); do
      kill -0 "$embedder_pid" 2>/dev/null || break
      sleep 0.05
    done
    kill -KILL "$embedder_pid" 2>/dev/null || true
    wait "$embedder_pid" 2>/dev/null || true
  fi
  embedder_pid=""
}

# A launcher that crashed or was killed leaves off whatever it had switched off
# (gamescope keeps these convars until it exits). Writing 0 to a lit screen does
# nothing, so this runs however the launcher ended. In parallel and bounded: a
# stuck gamescope must not hold the end of the session.
relight_screens() {
  command -v gamescopectl >/dev/null 2>&1 || return 0
  local panel pid pids=()
  for panel in internal external; do
    timeout -s KILL 1 gamescopectl "drm_sleep_${panel}_screen" 0 >/dev/null 2>&1 &
    pids+=("$!")
  done
  for pid in "${pids[@]}"; do
    wait "$pid" ||
      echo "run-session: a screen could not be switched back on" >&2
  done
  return 0
}

# Restore InputPlumber InterceptMode to PASS (1) so a crashed launcher never
# leaves the gamepad swallowed in ALL/NONE mode.
restore_inputplumber() {
  if command -v busctl >/dev/null 2>&1; then
    timeout -s KILL 2 busctl --system set-property \
      org.shadowblip.InputPlumber \
      /org/shadowblip/InputPlumber/CompositeDevice0 \
      org.shadowblip.Input.CompositeDevice \
      InterceptMode u 1 >/dev/null 2>&1 || true
  fi
}

cleanup() {
  # A second signal must not cut the cleanup short.
  trap '' TERM INT
  stop_embedder
  if [ "$embedder_started" -eq 1 ]; then
    if [ "$BACKEND" = gamescope ]; then relight_screens; fi
    restore_inputplumber
    if [ -n "${SWITCH_LAUNCHER_CLEANUP_MARK:-}" ]; then
      : >"$SWITCH_LAUNCHER_CLEANUP_MARK" 2>/dev/null || true
    fi
  fi
  stop_daemon
}

trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

# The OSD is optional: nothing about it may stop the launcher from starting.
if [ "$BACKEND" = gamescope ] && [ -z "${SWITCH_LAUNCHER_OSD_SOCK:-}" ] &&
  [ -x "$DAEMON_BIN" ] && mkdir -p "$(dirname "$SOCK")"; then
  rm -f "$SOCK"
  "$DAEMON_BIN" --compositor none --socket "$SOCK" &
  daemon_pid=$!

  osd_ready=0
  for _ in $(seq 1 50); do
    if [ -S "$SOCK" ]; then
      export SWITCH_LAUNCHER_OSD_SOCK="$SOCK"
      osd_ready=1
      break
    fi
    kill -0 "$daemon_pid" 2>/dev/null || break
    sleep 0.02
  done

  if [ "$osd_ready" -eq 0 ]; then
    echo "run-session: switch-launcherd OSD socket did not appear at $SOCK; continuing without native OSD" >&2
    stop_daemon
  fi
fi

embedder_started=1
"$EMBEDDER_BIN" --backend "$BACKEND" "$@" &
embedder_pid=$!
status=0
wait "$embedder_pid" || status=$?
embedder_pid=""
exit "$status"
