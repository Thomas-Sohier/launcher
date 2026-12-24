#!/usr/bin/env bash
# switch_launcher — build & deploy helper.
#
# Builds the native embedder bundle and installs it with the system integration
# files.
# Run the system steps with sudo where noted; the per-user steps as `kiosk`.
#
# This script is deliberately explicit and idempotent-ish; read before running.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-/opt/switch_launcher}"
KIOSK_USER="${KIOSK_USER:-kiosk}"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { echo "$*" >&2; exit 1; }

# The native embedder bundle (tool/build_embedder.dart).
BUNDLE_SRC="$REPO_DIR/build/embedder/release/bundle"

# A partial bundle must never replace a working installation.
require_bundle() {
  local file
  for file in switch_launcher_embedder lib/libflutter_engine.so lib/libapp.so \
    data/icudtl.dat data/flutter_assets; do
    [ -e "$1/$file" ] || die "No complete embedder bundle in $1 ($file is missing); run build first."
  done
}

# replace_dir SRC DEST [sudo]: swaps the whole folder, so that nothing of the
# previous installation stays behind.
replace_dir() {
  local src="$1" dest="$2"
  shift 2
  "$@" rm -rf "$dest.new" "$dest.old"
  "$@" mkdir -p "$dest.new"
  "$@" cp -r "$src"/. "$dest.new/"
  # Readable by another user whatever the builder's umask.
  "$@" chmod -R a+rX "$dest.new"
  if [ -e "$dest" ]; then "$@" mv "$dest" "$dest.old"; fi
  "$@" mv "$dest.new" "$dest"
  "$@" rm -rf "$dest.old"
}

build() {
  log "Building the native embedder (release)…"
  cd "$REPO_DIR"
  flutter config --enable-linux-desktop >/dev/null
  # `flutter assemble` does not fetch the AOT compiler by itself.
  flutter precache --linux
  flutter pub get
  dart run tool/build_embedder.dart --mode=release ||
    die "Build failed. Google publishes no release engine: see docs/legion_go_runbook.md §2."
  log "Build output: $BUNDLE_SRC"
}

install_binary() {
  local dest="${INSTALL_DIR%/}"
  require_bundle "$BUNDLE_SRC"
  [[ "$dest" == /* ]] || die "INSTALL_DIR must be an absolute folder, not '$INSTALL_DIR'."
  # The folder is replaced: refuse one that holds something else.
  if [ -n "$(ls -A "$dest" 2>/dev/null)" ] &&
    [ ! -e "$dest/switch_launcher_embedder" ] && [ ! -e "$dest/switch_launcher" ]; then
    die "$dest is not a launcher installation; not replacing it."
  fi
  log "Installing bundle to $dest (needs sudo)…"
  replace_dir "$BUNDLE_SRC" "$dest" sudo
  log "Installed. Launcher binary: $dest/switch_launcher_embedder"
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

# Bazzite (Legion Go): the launcher becomes the game mode session client. The
# bundle is expected in ~/.local/lib/switch-launcher (see
# docs/legion_go_runbook.md); run as the console user, no sudo.
BAZZITE_SESSION="${XDG_CONFIG_HOME:-$HOME/.config}/gamescope-session-plus/sessions.d/ogui-steam"
# KDE entry (menu + desktop icon) that goes back to the launcher session.
BAZZITE_ENTRY="${XDG_DATA_HOME:-$HOME/.local/share}/applications/switch-launcher.desktop"
BAZZITE_ICON="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")/switch-launcher.desktop"

install_bazzite() {
  [ -x "$HOME/.local/lib/switch-launcher/switch_launcher" ] || {
    echo "No bundle in ~/.local/lib/switch-launcher; deploy it first." >&2
    exit 1
  }
  install -Dm644 "$REPO_DIR/deploy/bazzite/ogui-steam" "$BAZZITE_SESSION"
  install -Dm644 "$REPO_DIR/deploy/bazzite/switch-launcher.desktop" "$BAZZITE_ENTRY"
  # KDE only runs a desktop icon that is executable (trusted).
  install -Dm755 "$REPO_DIR/deploy/bazzite/switch-launcher.desktop" "$BAZZITE_ICON"
  log "Game mode now starts the launcher (next session)."
  log "Switch now: steamosctl switch-to-game-mode"
}

BAZZITE_EMBEDDER_DIR="$HOME/.local/lib/switch-launcher-embedder"

install_bazzite_embedder() {
  local src="$REPO_DIR/build/embedder/release/bundle"
  if [ -x "$src/switch_launcher_embedder" ]; then
    log "Installing embedder bundle to $BAZZITE_EMBEDDER_DIR…"
    rm -rf "${BAZZITE_EMBEDDER_DIR}.new"
    mkdir -p "${BAZZITE_EMBEDDER_DIR}.new"
    cp -a "$src"/. "${BAZZITE_EMBEDDER_DIR}.new/"
    rm -rf "$BAZZITE_EMBEDDER_DIR"
    mv "${BAZZITE_EMBEDDER_DIR}.new" "$BAZZITE_EMBEDDER_DIR"
  elif [ ! -x "$BAZZITE_EMBEDDER_DIR/switch_launcher_embedder" ]; then
    echo "No embedder bundle found at $src (nor in $BAZZITE_EMBEDDER_DIR)." >&2
    echo "Build it first: dart run tool/fetch_flutter_engine.dart --mode=release && dart run tool/build_embedder.dart --mode=release" >&2
    exit 1
  fi
  install -Dm755 "$REPO_DIR/deploy/bazzite/start-embedder.sh" \
    "$BAZZITE_EMBEDDER_DIR/start-embedder.sh"
  install -Dm644 "$REPO_DIR/deploy/bazzite/ogui-steam-embedder" "$BAZZITE_SESSION"
  install -Dm644 "$REPO_DIR/deploy/bazzite/switch-launcher.desktop" "$BAZZITE_ENTRY"
  install -Dm755 "$REPO_DIR/deploy/bazzite/switch-launcher.desktop" "$BAZZITE_ICON"
  log "Game mode now starts the native EGL/Wayland embedder (next session)."
  log "Switch now: steamosctl switch-to-game-mode"
  log "Revert to default GTK runner: $0 bazzite"
}

# Mini-OSD binary, started by start-embedder.sh.
BAZZITE_DAEMON_BIN="$HOME/.local/bin/switch-launcherd"
# Unit of the removed full daemon mode, which earlier versions installed.
BAZZITE_STALE_UNIT="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/switch-launcherd.service"

remove_stale_daemon_unit() {
  [ -e "$BAZZITE_STALE_UNIT" ] || return 0
  log "Disabling and removing the obsolete unit $BAZZITE_STALE_UNIT…"
  systemctl --user disable --now switch-launcherd.service ||
    log "Could not disable it (no user bus?); removing the file anyway."
  rm -f "$BAZZITE_STALE_UNIT"
  systemctl --user daemon-reload || true
}

install_bazzite_daemon() {
  local src="$REPO_DIR/build/daemon/release/switch-launcherd"
  if [ -x "$src" ]; then
    log "Installing switch-launcherd binary to $BAZZITE_DAEMON_BIN…"
    mkdir -p "$(dirname "$BAZZITE_DAEMON_BIN")"
    install -Dm755 "$src" "${BAZZITE_DAEMON_BIN}.new"
    mv "${BAZZITE_DAEMON_BIN}.new" "$BAZZITE_DAEMON_BIN"
  elif [ ! -x "$BAZZITE_DAEMON_BIN" ]; then
    echo "No daemon binary found at $src (nor at $BAZZITE_DAEMON_BIN)." >&2
    echo "Build it first: cmake -S native/daemon -B build/daemon/release -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build build/daemon/release" >&2
    exit 1
  fi
  remove_stale_daemon_unit
  log "The embedder session (bazzite-embedder) starts it for the native OSD."
}

install_bazzite_battery() {
  local src="$REPO_DIR/build/daemon/release/switch-launcher-legion-battery"
  if [ ! -x "$src" ]; then
    echo "No battery helper binary found at $src." >&2
    echo "Build it first: cmake -S native/daemon -B build/daemon/release -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build build/daemon/release" >&2
    exit 1
  fi
  log "Installing Legion Go controller battery helper (needs sudo)…"
  sudo install -Dm755 "$src" /usr/local/libexec/switch-launcher-legion-battery
  sudo install -Dm644 "$REPO_DIR/deploy/bazzite/switch-launcher-legion-battery.service" \
    /etc/systemd/system/switch-launcher-legion-battery.service
  sudo systemctl daemon-reload
  sudo systemctl enable --now switch-launcher-legion-battery.service
  log "Legion Go battery helper running (writes /run/switch-launcher/legion-go-battery)."
}

remove_bazzite() {
  rm -f "$BAZZITE_SESSION" "$BAZZITE_ENTRY" "$BAZZITE_ICON" "$BAZZITE_DAEMON_BIN"
  remove_stale_daemon_unit
  log "Stock game mode restored (next session)."
}

case "${1:-all}" in
  build)            build ;;
  binary)           install_binary ;;
  system)           install_system ;;
  user)             install_user ;;
  all)              build; install_binary; install_system; install_user ;;
  bazzite)          install_bazzite ;;
  bazzite-embedder) install_bazzite_embedder ;;
  bazzite-daemon)   install_bazzite_daemon ;;
  bazzite-battery)  install_bazzite_battery ;;
  bazzite-remove)   remove_bazzite ;;
  *) echo "Usage: $0 {build|binary|system|user|all|bazzite|bazzite-embedder|bazzite-daemon|bazzite-battery|bazzite-remove}"; exit 1 ;;
esac

log "Done."
