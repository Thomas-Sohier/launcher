#!/usr/bin/env bash
# switch_launcher: game mode session wrapper starting switch-launcherd in
# OSD-only mode (`--compositor none`) alongside the Gamescope embedder, with
# post-update `.prev` rollback, crash-loop protection, and InputPlumber
# intercept restoration.
set -euo pipefail

EMBEDDER_DIR="${SWITCH_LAUNCHER_EMBEDDER_DIR:-${HOME}/.local/lib/switch-launcher-embedder}"
EMBEDDER_BIN="${EMBEDDER_DIR}/switch_launcher_embedder"
DAEMON_BIN="${SWITCH_LAUNCHER_DAEMON_BIN:-${HOME}/.local/bin/switch-launcherd}"
STATE_DIR="${SWITCH_LAUNCHER_STATE_DIR:-${XDG_STATE_HOME:-${HOME}/.local/state}/switch-launcher}"
MIN_HEALTHY_SECONDS="${SWITCH_LAUNCHER_MIN_HEALTHY_SECONDS:-10}"

UPDATE_PENDING_FILE="${STATE_DIR}/update_pending"
BOOT_FAILURES_FILE="${STATE_DIR}/boot_failures"
BOOT_OK_FILE="${STATE_DIR}/boot_ok"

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
      echo "start-embedder: a screen could not be switched back on" >&2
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

switch_to_desktop_fallback() {
  if command -v busctl >/dev/null 2>&1; then
    timeout -s KILL 5 busctl --user call \
      com.steampowered.SteamOSManager1 \
      /com/steampowered/SteamOSManager1 \
      com.steampowered.SteamOSManager1.SessionManagement1 \
      SwitchToDesktopMode >/dev/null 2>&1 || true
  fi
}

boot_ok_fingerprint() {
  if [ -f "$BOOT_OK_FILE" ]; then
    stat -c '%i:%Y:%y' "$BOOT_OK_FILE" 2>/dev/null || true
  fi
}

read_boot_failures() {
  local raw=""
  if [ -f "$BOOT_FAILURES_FILE" ]; then
    raw="$(cat "$BOOT_FAILURES_FILE" 2>/dev/null || true)"
  fi
  if [[ "$raw" =~ ^[0-9]+$ ]]; then
    echo "$raw"
  else
    echo 0
  fi
}

write_boot_failures() {
  local count="$1"
  mkdir -p "$STATE_DIR" 2>/dev/null || return 0
  printf '%s\n' "$count" > "${BOOT_FAILURES_FILE}.tmp" 2>/dev/null &&
    mv -f "${BOOT_FAILURES_FILE}.tmp" "$BOOT_FAILURES_FILE" 2>/dev/null || true
}

reset_boot_failures() {
  rm -f "$BOOT_FAILURES_FILE" "${BOOT_FAILURES_FILE}.tmp" 2>/dev/null || true
}

rollback_bundle() {
  rm -rf "${EMBEDDER_DIR}.failed" 2>/dev/null || true
  if ! mv "$EMBEDDER_DIR" "${EMBEDDER_DIR}.failed"; then
    echo "start-embedder: rollback failed moving broken bundle aside" >&2
    return 1
  fi
  if ! mv "${EMBEDDER_DIR}.prev" "$EMBEDDER_DIR"; then
    echo "start-embedder: rollback failed activating ${EMBEDDER_DIR}.prev; restoring broken dir" >&2
    mv "${EMBEDDER_DIR}.failed" "$EMBEDDER_DIR" 2>/dev/null || true
    return 1
  fi
  rm -f "$UPDATE_PENDING_FILE" 2>/dev/null || true
  reset_boot_failures
  echo "start-embedder: rolled back broken update from ${EMBEDDER_DIR}.prev to ${EMBEDDER_DIR}" >&2
  return 0
}

cleanup() {
  # A second signal must not cut the cleanup short.
  trap '' TERM INT
  if [ -n "$embedder_pid" ]; then
    if kill -0 "$embedder_pid" 2>/dev/null; then
      kill "$embedder_pid" 2>/dev/null || true
      wait "$embedder_pid" 2>/dev/null || true
    fi
    embedder_pid=""
  fi
  if [ "$embedder_started" -eq 1 ]; then
    relight_screens
    restore_inputplumber
  fi
  stop_daemon
}

trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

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

rolled_back=0
while true; do
  boot_ok_before="$(boot_ok_fingerprint)"
  start_seconds=$SECONDS

  embedder_started=1
  "$EMBEDDER_BIN" --backend gamescope "$@" &
  embedder_pid=$!
  status=0
  wait "$embedder_pid" || status=$?
  embedder_pid=""

  elapsed=$((SECONDS - start_seconds))
  boot_ok_after="$(boot_ok_fingerprint)"
  boot_ok_updated=0
  if [ -n "$boot_ok_after" ] && [ "$boot_ok_after" != "$boot_ok_before" ]; then
    boot_ok_updated=1
  fi

  # Clean exit (normal exit, SIGINT, SIGTERM).
  if [ "$status" -eq 0 ] || [ "$status" -eq 130 ] || [ "$status" -eq 143 ]; then
    reset_boot_failures
    exit "$status"
  fi

  # Fast crash without a fresh boot_ok confirmation counts as a boot failure.
  if [ "$elapsed" -lt "$MIN_HEALTHY_SECONDS" ] && [ "$boot_ok_updated" -eq 0 ]; then
    failures="$(read_boot_failures)"
    failures=$((failures + 1))
    write_boot_failures "$failures"

    if [ "$rolled_back" -eq 0 ] &&
      [ -f "$UPDATE_PENDING_FILE" ] &&
      [ "$failures" -ge 2 ] &&
      [ -x "${EMBEDDER_DIR}.prev/switch_launcher_embedder" ]; then
      if rollback_bundle; then
        rolled_back=1
        continue
      fi
    fi

    if [ "$failures" -ge 3 ]; then
      echo "start-embedder: persistent crash loop (${failures} boot failures); falling back to desktop mode" >&2
      reset_boot_failures
      relight_screens
      restore_inputplumber
      embedder_started=0
      switch_to_desktop_fallback
      exit "$status"
    fi
  else
    reset_boot_failures
  fi

  exit "$status"
done
