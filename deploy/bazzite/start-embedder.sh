#!/usr/bin/env bash
# switch_launcher: game mode session wrapper starting switch-launcherd in
# OSD-only mode (`--compositor none`) alongside the Gamescope embedder.
set -euo pipefail

DAEMON_BIN="${HOME}/.local/bin/switch-launcherd"
EMBEDDER_BIN="${HOME}/.local/lib/switch-launcher-embedder/switch_launcher_embedder"
# One socket per run: a second launch must not take over the first one's OSD.
SOCK="${XDG_RUNTIME_DIR:-/tmp}/switch-launcher/osd-$$.sock"

daemon_pid=""
embedder_pid=""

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

cleanup() {
  if [ -n "$embedder_pid" ]; then
    if kill -0 "$embedder_pid" 2>/dev/null; then
      kill "$embedder_pid" 2>/dev/null || true
      wait "$embedder_pid" 2>/dev/null || true
    fi
    embedder_pid=""
  fi
  stop_daemon
}

on_signal() {
  cleanup
  exit 143
}

trap cleanup EXIT
trap on_signal TERM INT

# The OSD is optional: nothing about it may stop the launcher from starting.
if [ -z "${SWITCH_LAUNCHER_OSD_SOCK:-}" ] && [ -x "$DAEMON_BIN" ] &&
  mkdir -p "$(dirname "$SOCK")"; then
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
    echo "start-embedder: switch-launcherd OSD socket did not appear at $SOCK; continuing without native OSD" >&2
    stop_daemon
  fi
fi

"$EMBEDDER_BIN" --backend gamescope "$@" &
embedder_pid=$!
status=0
wait "$embedder_pid" || status=$?
embedder_pid=""
exit "$status"
