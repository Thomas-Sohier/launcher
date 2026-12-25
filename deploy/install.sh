#!/usr/bin/env bash
# switch_launcher — build & deploy helper, from a clone.
#
# The layout itself is the bundle's own install.sh (deploy/bundle/install.sh);
# this script builds the bundle and runs it.
#
# This script is deliberately explicit and idempotent-ish; read before running.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KIOSK_USER="${KIOSK_USER:-kiosk}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { echo "$*" >&2; exit 1; }

# The native embedder bundle (tool/build_embedder.dart).
BUNDLE_SRC="$REPO_DIR/build/embedder/release/bundle"

require_bundle() {
  [ -f "$BUNDLE_SRC/install.sh" ] ||
    die "No embedder bundle in $BUNDLE_SRC; run build first."
}

# A name no installed version has: a running one is never written over.
dev_id() {
  local version sha
  version="$(head -n 1 "$BUNDLE_SRC/VERSION")"
  sha="$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || echo local)"
  echo "$version-$sha-$(date +%Y%m%d%H%M%S)"
}

build() {
  log "Building the native embedder (release)…"
  cd "$REPO_DIR"
  flutter config --enable-linux-desktop >/dev/null
  # `flutter assemble` does not fetch the AOT compiler by itself.
  flutter precache --linux
  flutter pub get
  dart run tool/build_embedder.dart --mode=release ||
    die "Build failed: see docs/legion_go_runbook.md §2."
  log "Build output: $BUNDLE_SRC"
}

# as_kiosk ARGS…: runs the bundle's installer as the kiosk user.
as_kiosk() {
  require_bundle
  if [ "$(id -un)" = "$KIOSK_USER" ]; then
    bash "$BUNDLE_SRC/install.sh" "$@"
    return
  fi
  # A copy the other user can read, whatever the permissions of this home.
  local copy status=0
  copy="$(mktemp -d)"
  cp -a "$BUNDLE_SRC/." "$copy/"
  chmod -R a+rX "$copy"
  sudo -u "$KIOSK_USER" -H bash "$copy/install.sh" "$@" || status=$?
  rm -rf "$copy"
  return "$status"
}

install_binary() {
  require_bundle
  log "Installing the bundle for '$KIOSK_USER'…"
  as_kiosk --session none --id "$(dev_id)"
  if [ -e /opt/switch_launcher ]; then
    log "/opt/switch_launcher (previous layout) is no longer used; delete it when you want."
  fi
}

install_system() {
  log "Installing system integration (needs sudo)…"
  sudo install -Dm644 "$REPO_DIR/deploy/getty/autologin.conf" \
    /etc/systemd/system/getty@tty1.service.d/autologin.conf
  sudo install -Dm644 "$REPO_DIR/deploy/modprobe/xpadneo.conf" \
    /etc/modprobe.d/switch-launcher-gamepad.conf
  sudo install -Dm644 "$REPO_DIR/deploy/udev/99-kiosk-gamepad.rules" \
    /etc/udev/rules.d/99-kiosk-gamepad.rules
  # Power menu (sleep/restart/power off) without a password prompt.
  sed "s/@KIOSK_USER@/$KIOSK_USER/g" \
    "$REPO_DIR/deploy/polkit/50-switch-launcher.rules" \
    | sudo tee /etc/polkit-1/rules.d/50-switch-launcher.rules >/dev/null
  sudo chmod 644 /etc/polkit-1/rules.d/50-switch-launcher.rules
  sudo systemctl daemon-reload
  sudo udevadm control --reload && sudo udevadm trigger
  log "System files installed."
}

install_user() {
  log "Installing the Sway session files of '$KIOSK_USER'…"
  as_kiosk --integration-only --session sway
  log "Append deploy/getty/bash_profile.snippet to their .bash_profile if needed."
}

# Bazzite (Legion Go): the launcher becomes the game mode session client. Run as
# the console user, no sudo.
install_bazzite() {
  require_bundle
  bash "$BUNDLE_SRC/install.sh" --session bazzite --id "$(dev_id)"
}

install_bazzite_battery() {
  require_bundle
  bash "$BUNDLE_SRC/install.sh" --integration-only --session none --battery
}

install_bazzite_wifi() {
  require_bundle
  bash "$BUNDLE_SRC/install.sh" --integration-only --session none --wifi-recovery
}

remove_bazzite() {
  local config="${XDG_CONFIG_HOME:-$HOME/.config}"
  local data="${XDG_DATA_HOME:-$HOME/.local/share}"
  local desktop
  desktop="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
  rm -f "$config/gamescope-session-plus/sessions.d/ogui-steam" \
    "$data/applications/switch-launcher.desktop" \
    "$desktop/switch-launcher.desktop"
  log "Stock game mode restored (next session)."
  log "Kept: the versions in ~/.local/lib/switch-launcher-embedder and the root helpers (battery, Wi-Fi)."
}

usage() {
  cat <<EOF
Usage: $0 [command]

PC (Debian, Sway):
  build            build the native embedder bundle
  binary           install it for $KIOSK_USER (~/.local/lib/switch-launcher-embedder)
  system           autologin, xpadneo, udev, polkit (sudo)
  user             Sway config, systemd service, config.toml (if absent) of $KIOSK_USER
  all              the four above, in order (default)

Bazzite (Legion Go), as the console user:
  bazzite          install the bundle and make it the game mode session
  bazzite-battery  install the controller battery helper (sudo)
  bazzite-wifi     install the Wi-Fi recovery service (sudo)
  bazzite-remove   restore the stock game mode
EOF
}

case "${1:-all}" in
  build)            build ;;
  binary)           install_binary ;;
  system)           install_system ;;
  user)             install_user ;;
  all)              build; install_binary; install_system; install_user ;;
  bazzite)          install_bazzite ;;
  bazzite-battery)  install_bazzite_battery ;;
  bazzite-wifi)     install_bazzite_wifi ;;
  bazzite-remove)   remove_bazzite ;;
  -h|--help)        usage; exit 0 ;;
  *)                usage >&2; exit 1 ;;
esac

log "Done."
