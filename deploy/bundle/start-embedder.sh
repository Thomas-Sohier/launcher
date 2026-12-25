#!/usr/bin/env bash
# switch_launcher session supervisor: <root>/start-embedder.sh.
#
# Only deploy/bundle/install.sh writes it; in-app updates never do, so that it
# stays able to roll a bad version back. It runs <root>/current/run-session.sh,
# counts failed boots, rolls back an update that never confirms its boot, and
# under gamescope falls back to the desktop after three failures.
#
# No `set -e`: a failing step must not end the supervision.
set -uo pipefail

ROOT="${SWITCH_LAUNCHER_EMBEDDER_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
CURRENT="${ROOT}/current"
PREVIOUS="${ROOT}/previous"
BACKEND="${SWITCH_LAUNCHER_BACKEND:-gamescope}"
STATE_DIR="${SWITCH_LAUNCHER_STATE_DIR:-${XDG_STATE_HOME:-${HOME}/.local/state}/switch-launcher}"
MIN_HEALTHY_SECONDS="${SWITCH_LAUNCHER_MIN_HEALTHY_SECONDS:-10}"
# An updated version that has not confirmed its boot by then is hung.
WATCHDOG_SECONDS="${SWITCH_LAUNCHER_WATCHDOG_SECONDS:-60}"
# Longer than run-session.sh waits for the launcher.
STOP_SECONDS="${SWITCH_LAUNCHER_SUPERVISOR_STOP_SECONDS:-18}"

UPDATE_PENDING_FILE="${STATE_DIR}/update_pending"
ROLLED_BACK_FILE="${STATE_DIR}/update_rolled_back"
BOOT_FAILURES_FILE="${STATE_DIR}/boot_failures"
BOOT_OK_FILE="${STATE_DIR}/boot_ok"

# run-session.sh creates it once it has restored the hardware itself.
MARK_DIR="${XDG_RUNTIME_DIR:-/tmp}/switch-launcher"
CLEANUP_MARK="${MARK_DIR}/cleaned-$$"

child=""

log() { echo "start-embedder: $*" >&2; }

relight_screens() {
  command -v gamescopectl >/dev/null 2>&1 || return 0
  local panel pid pids=()
  for panel in internal external; do
    timeout -s KILL 1 gamescopectl "drm_sleep_${panel}_screen" 0 >/dev/null 2>&1 &
    pids+=("$!")
  done
  for pid in "${pids[@]}"; do
    wait "$pid" || log "a screen could not be switched back on"
  done
  return 0
}

restore_inputplumber() {
  command -v busctl >/dev/null 2>&1 || return 0
  timeout -s KILL 2 busctl --system set-property \
    org.shadowblip.InputPlumber \
    /org/shadowblip/InputPlumber/CompositeDevice0 \
    org.shadowblip.Input.CompositeDevice \
    InterceptMode u 1 >/dev/null 2>&1 || true
}

# For a run-session.sh that died, or never ran, without cleaning up.
restore_hardware() {
  if [ -e "$CLEANUP_MARK" ]; then
    rm -f "$CLEANUP_MARK"
    return 0
  fi
  [ "$BACKEND" = gamescope ] && relight_screens
  restore_inputplumber
}

switch_to_desktop_fallback() {
  command -v busctl >/dev/null 2>&1 || return 0
  timeout -s KILL 5 busctl --user call \
    com.steampowered.SteamOSManager1 \
    /com/steampowered/SteamOSManager1 \
    com.steampowered.SteamOSManager1.SessionManagement1 \
    SwitchToDesktopMode >/dev/null 2>&1 || true
}

boot_ok_fingerprint() {
  if [ -f "$BOOT_OK_FILE" ]; then
    stat -c '%i:%Y:%y' "$BOOT_OK_FILE" 2>/dev/null || true
  fi
}

boot_confirmed() {
  local now
  now="$(boot_ok_fingerprint)"
  [ -n "$now" ] && [ "$now" != "$1" ]
}

read_boot_failures() {
  local raw=""
  if [ -f "$BOOT_FAILURES_FILE" ]; then
    raw="$(cat "$BOOT_FAILURES_FILE" 2>/dev/null || true)"
  fi
  if [[ "$raw" =~ ^[0-9]+$ ]]; then echo "$raw"; else echo 0; fi
}

write_boot_failures() {
  mkdir -p "$STATE_DIR" 2>/dev/null || return 0
  printf '%s\n' "$1" >"${BOOT_FAILURES_FILE}.tmp" 2>/dev/null &&
    mv -f "${BOOT_FAILURES_FILE}.tmp" "$BOOT_FAILURES_FILE" 2>/dev/null || true
}

reset_boot_failures() {
  rm -f "$BOOT_FAILURES_FILE" "${BOOT_FAILURES_FILE}.tmp" 2>/dev/null || true
}

# What a version needs to run (lib/src/features/update/models/bundle_layout.dart).
complete_version() {
  local dir="$1" file
  for file in switch_launcher_embedder run-session.sh lib/libflutter_engine.so \
    lib/libapp.so data/icudtl.dat; do
    [ -f "$dir/$file" ] || return 1
  done
  [ -d "$dir/data/flutter_assets" ]
}

rollback() {
  local previous current bad=""
  previous="$(readlink -f "$PREVIOUS" 2>/dev/null || true)"
  current="$(readlink -f "$CURRENT" 2>/dev/null || true)"
  [ -n "$previous" ] && [ "$previous" != "$current" ] &&
    complete_version "$previous" || return 1
  if [ -f "$UPDATE_PENDING_FILE" ]; then
    bad="$(head -n 1 "$UPDATE_PENDING_FILE" 2>/dev/null || true)"
  fi
  if [ -z "$bad" ] && [ -f "$current/VERSION" ]; then
    bad="$(head -n 1 "$current/VERSION" 2>/dev/null || true)"
  fi
  rm -f "$ROOT/.current.tmp"
  ln -s "versions/$(basename "$previous")" "$ROOT/.current.tmp" &&
    mv -T "$ROOT/.current.tmp" "$CURRENT" || {
    log "rollback failed: could not switch $CURRENT"
    return 1
  }
  printf '%s\n' "$bad" >"$ROLLED_BACK_FILE" 2>/dev/null || true
  rm -f "$UPDATE_PENDING_FILE" "$PREVIOUS" 2>/dev/null || true
  reset_boot_failures
  log "rolled back broken update ${bad} to ${previous}"
}

# Waits for the child, then kills its whole process group.
wait_bounded() {
  local pid="$1" ticks=$(($2 * 20))
  while [ "$ticks" -gt 0 ]; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.05
    ticks=$((ticks - 1))
  done
  log "the session did not stop in time; killing it"
  kill -KILL -- "-$pid" 2>/dev/null || true
  kill -KILL "$pid" 2>/dev/null || true
}

on_signal() {
  local code="$1" status
  # A second signal must not cut the shutdown short.
  trap '' TERM INT
  if [ -n "$child" ]; then
    kill -TERM "$child" 2>/dev/null || true
    wait_bounded "$child" "$STOP_SECONDS"
    status=0
    wait "$child" 2>/dev/null || status=$?
    [ "$status" -eq 0 ] && code=0
    restore_hardware
  fi
  exit "$code"
}

trap 'on_signal 143' TERM
trap 'on_signal 130' INT

mkdir -p "$MARK_DIR" 2>/dev/null || true
export SWITCH_LAUNCHER_CLEANUP_MARK="$CLEANUP_MARK"
export SWITCH_LAUNCHER_BACKEND="$BACKEND"

rolled_back=0
while true; do
  pending=0
  [ -f "$UPDATE_PENDING_FILE" ] && pending=1
  boot_ok_before="$(boot_ok_fingerprint)"
  start_seconds=$SECONDS
  hung=0
  status=127
  rm -f "$CLEANUP_MARK"

  session="$(readlink -f "$CURRENT" 2>/dev/null || true)/run-session.sh"
  if [ -x "$session" ]; then
    # Its own process group, so that a hung session can be killed whole.
    setsid "$session" "$@" &
    child=$!
    if [ "$pending" -eq 1 ]; then
      while kill -0 "$child" 2>/dev/null; do
        boot_confirmed "$boot_ok_before" && break
        if [ $((SECONDS - start_seconds)) -ge "$WATCHDOG_SECONDS" ]; then
          log "no boot confirmation after ${WATCHDOG_SECONDS} s; stopping it"
          hung=1
          kill -TERM "$child" 2>/dev/null || true
          wait_bounded "$child" "$STOP_SECONDS"
          # Whatever the hung launcher had started goes with it.
          kill -KILL -- "-$child" 2>/dev/null || true
          break
        fi
        sleep 0.2
      done
    fi
    status=0
    wait "$child" || status=$?
    child=""
  else
    log "$session is missing or not executable"
  fi
  restore_hardware

  elapsed=$((SECONDS - start_seconds))

  # Clean exit (normal exit, SIGINT, SIGTERM).
  if [ "$hung" -eq 0 ] &&
    { [ "$status" -eq 0 ] || [ "$status" -eq 130 ] || [ "$status" -eq 143 ]; }; then
    reset_boot_failures
    exit "$status"
  fi
  [ "$hung" -eq 1 ] && status=124

  # A failed boot: under a pending update, however long it lasted.
  if ! boot_confirmed "$boot_ok_before" &&
    { [ "$pending" -eq 1 ] || [ "$elapsed" -lt "$MIN_HEALTHY_SECONDS" ]; }; then
    failures=$(($(read_boot_failures) + 1))
    write_boot_failures "$failures"

    # A hang does not deserve a second try.
    if [ "$rolled_back" -eq 0 ] && [ -f "$UPDATE_PENDING_FILE" ] &&
      { [ "$hung" -eq 1 ] || [ "$failures" -ge 2 ]; } && rollback; then
      rolled_back=1
      continue
    fi

    if [ "$failures" -ge 3 ] && [ "$BACKEND" = gamescope ]; then
      log "persistent crash loop (${failures} boot failures); falling back to desktop mode"
      reset_boot_failures
      switch_to_desktop_fallback
      exit "$status"
    fi
  else
    reset_boot_failures
  fi

  exit "$status"
done
