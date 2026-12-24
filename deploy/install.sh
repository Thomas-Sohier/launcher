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
  # Earlier versions had the service enabled: that link would still start it,
  # outside the Sway config.
  local link="$home/.config/systemd/user/graphical-session.target.wants/switch-launcher.service"
  if [ -L "$link" ]; then
    log "Removing the obsolete activation link $link"
    rm "$link"
  fi
  log "Append deploy/getty/bash_profile.snippet to $home/.bash_profile if needed."
  log "The Sway config starts the service: nothing to enable. Restart the machine to apply."
}

# Bazzite (Legion Go): the launcher becomes the game mode session client. Run as
# the console user, no sudo. The bundle comes from this clone, or has already
# been copied to BAZZITE_DIR (see docs/legion_go_runbook.md).
BAZZITE_DIR="$HOME/.local/lib/switch-launcher-embedder"
# Where the removed GTK runner was installed.
BAZZITE_GTK_DIR="$HOME/.local/lib/switch-launcher"
BAZZITE_SESSION="${XDG_CONFIG_HOME:-$HOME/.config}/gamescope-session-plus/sessions.d/ogui-steam"
# KDE entry (menu + desktop icon) that goes back to the launcher session.
BAZZITE_ENTRY="${XDG_DATA_HOME:-$HOME/.local/share}/applications/switch-launcher.desktop"
BAZZITE_ICON="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")/switch-launcher.desktop"

install_bazzite() {
  if [ -e "$BUNDLE_SRC" ]; then
    require_bundle "$BUNDLE_SRC"
    log "Installing embedder bundle to $BAZZITE_DIR…"
    replace_dir "$BUNDLE_SRC" "$BAZZITE_DIR"
  else
    # No build here: keep the bundle that was copied over.
    require_bundle "$BAZZITE_DIR"
  fi
  install -Dm755 "$REPO_DIR/deploy/bazzite/start-embedder.sh" \
    "$BAZZITE_DIR/start-embedder.sh"
  install -Dm644 "$REPO_DIR/deploy/bazzite/ogui-steam" "$BAZZITE_SESSION"
  install -Dm644 "$REPO_DIR/deploy/bazzite/switch-launcher.desktop" "$BAZZITE_ENTRY"
  # KDE only runs a desktop icon that is executable (trusted).
  install -Dm755 "$REPO_DIR/deploy/bazzite/switch-launcher.desktop" "$BAZZITE_ICON"
  if [ -e "$BAZZITE_GTK_DIR" ]; then
    log "$BAZZITE_GTK_DIR (old GTK runner) is no longer used; delete it when you want."
  fi
  log "Game mode now starts the launcher (next session)."
  log "Switch now: steamosctl switch-to-game-mode"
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
  log "The game mode session (bazzite) starts it for the native OSD."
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
  log "Kept: the bundle in $BAZZITE_DIR and the battery helper (bazzite-battery)."
}

usage() {
  cat <<EOF
Usage: $0 [command]

PC (Debian, Sway):
  build            build the native embedder bundle
  binary           install it to $INSTALL_DIR (sudo)
  system           autologin, xpadneo, udev, polkit (sudo)
  user             Sway config, systemd service, config.toml of $KIOSK_USER
  all              the four above, in order (default)

Bazzite (Legion Go), as the console user:
  bazzite          install the embedder and make it the game mode session
  bazzite-daemon   install switch-launcherd (native OSD)
  bazzite-battery  install the controller battery helper (sudo)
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
  bazzite-daemon)   install_bazzite_daemon ;;
  bazzite-battery)  install_bazzite_battery ;;
  bazzite-remove)   remove_bazzite ;;
  -h|--help)        usage; exit 0 ;;
  *)                usage >&2; exit 1 ;;
esac

log "Done."
