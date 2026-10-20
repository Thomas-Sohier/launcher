#!/usr/bin/env bash
# switch_launcher — build & deploy helper.
#
# Builds the Flutter app and installs the binary + system integration files.
# Run the system steps with sudo where noted; the per-user steps as `kiosk`.
#
# This script is deliberately explicit and idempotent-ish; read before running.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-/opt/switch_launcher}"
KIOSK_USER="${KIOSK_USER:-kiosk}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }

build() {
  log "Building Flutter Linux release…"
  cd "$REPO_DIR"
  flutter config --enable-linux-desktop >/dev/null
  flutter pub get
  flutter build linux --release
  log "Build output: build/linux/*/release/bundle/"
}

install_binary() {
  log "Installing bundle to $INSTALL_DIR (needs sudo)…"
  local bundle
  # Always deploy the release bundle. A previous debug build may still exist
  # under build/linux and also contains a libexec directory, so selecting the
  # first arbitrary bundle could silently omit the production helper.
  bundle="$(find "$REPO_DIR/build/linux" -type d -path '*/release/bundle' -print -quit)"
  [ -n "$bundle" ] || { echo "No release bundle found; run build first." >&2; exit 1; }
  [ -x "$bundle/libexec/launcher-moonlight-helper" ] || {
    echo "Moonlight helper missing from release bundle: $bundle" >&2
    exit 1
  }
  sudo mkdir -p "$INSTALL_DIR"
  sudo cp -r "$bundle"/. "$INSTALL_DIR/"
  # The Flutter runner binary is named after the pubspec `name`.
  sudo ln -sf "$INSTALL_DIR/switch_launcher" "$INSTALL_DIR/switch_launcher"
  log "Installed. Launcher binary: $INSTALL_DIR/switch_launcher"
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
  log "Installing per-user files for '$KIOSK_USER'…"
  local home; home="$(getent passwd "$KIOSK_USER" | cut -d: -f6)"
  install -Dm644 "$REPO_DIR/deploy/sway/config" "$home/.config/sway/config"
  install -Dm644 "$REPO_DIR/deploy/systemd/switch-launcher.service" \
    "$home/.config/systemd/user/switch-launcher.service"
  install -Dm644 "$REPO_DIR/config/config.example.toml" \
    "$home/.config/switch-launcher/config.toml"
  log "Append deploy/getty/bash_profile.snippet to $home/.bash_profile if needed."
  log "Then (as $KIOSK_USER): systemctl --user enable switch-launcher.service"
}

case "${1:-all}" in
  build)        build ;;
  binary)       install_binary ;;
  system)       install_system ;;
  user)         install_user ;;
  all)          build; install_binary; install_system; install_user ;;
  *) echo "Usage: $0 {build|binary|system|user|all}"; exit 1 ;;
esac

log "Done."
