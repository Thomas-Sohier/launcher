#!/usr/bin/env bash
# switch_launcher installer, shipped at the root of every bundle: installs the
# bundle it sits in for the current user, no clone needed.
#
# Layout under ~/.local/lib/switch-launcher-embedder/:
#   start-embedder.sh        supervisor (written here only)
#   versions/<id>/           one complete bundle each
#   current, previous        relative links into versions/
set -euo pipefail

SRC="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

log() { printf '==> %s\n' "$*"; }
die() { echo "install: $*" >&2; exit 1; }

usage() {
  cat <<USAGE
Usage: install.sh [options]

  --session bazzite|sway|none  session integration (default: none)
  --battery                    install the Legion Go controller battery helper (sudo)
  --wifi-recovery              let the launcher reload a stuck Wi-Fi driver (sudo)
  --id <name>                  version folder name (default: the version)
  --integration-only           leave the installed versions alone
  -h, --help                   show this help
USAGE
}

session=none
battery=0
wifi_recovery=0
id=""
integration_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --session) shift; [ $# -gt 0 ] || die "--session needs a value"; session="$1" ;;
    --id) shift; [ $# -gt 0 ] || die "--id needs a value"; id="$1" ;;
    --battery) battery=1 ;;
    --wifi-recovery) wifi_recovery=1 ;;
    --integration-only) integration_only=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done
case "$session" in bazzite | sway | none) ;; *) die "unknown session: $session" ;; esac
[ "$(id -u)" -ne 0 ] || die "run as the console user, not as root"
[ -n "${HOME:-}" ] || die "HOME is not set"

ROOT="$HOME/.local/lib/switch-launcher-embedder"
VERSIONS="$ROOT/versions"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/switch-launcher"

# What this bundle must hold (lib/src/features/update/models/bundle_layout.dart).
required_files=(
  switch_launcher_embedder
  run-session.sh
  lib/libflutter_engine.so
  lib/libapp.so
  data/icudtl.dat
  VERSION
  install.sh
  bin/switch-launcherd
  bin/switch-launcher-legion-battery
  share/start-embedder.sh
  share/ogui-steam
  share/switch-launcher.desktop
  share/switch-launcher-legion-battery.service
  share/switch-launcher-wifi-reset
  share/switch-launcher-wifi-reset.service
  share/50-switch-launcher-wifi.rules
  share/switch-launcher.service
  share/sway/config
  share/config.example.toml
)
for file in "${required_files[@]}"; do
  [ -f "$SRC/$file" ] || die "incomplete bundle: $file is missing"
done
[ -d "$SRC/data/flutter_assets" ] || die "incomplete bundle: data/flutter_assets is missing"

# Whether $1 holds what a version needs to run (run-session.sh aside, which a
# flat installation lacks).
complete_runtime() {
  local file
  for file in switch_launcher_embedder lib/libflutter_engine.so lib/libapp.so \
    data/icudtl.dat; do
    [ -f "$1/$file" ] || return 1
  done
  [ -d "$1/data/flutter_assets" ]
}

# switch_link NAME ID: atomically points ROOT/NAME at versions/ID.
switch_link() {
  rm -f "$ROOT/.$1.tmp"
  ln -s "versions/$2" "$ROOT/.$1.tmp"
  mv -T "$ROOT/.$1.tmp" "$ROOT/$1"
}

# The id the link ROOT/$1 names, empty when there is none.
linked_id() {
  [ -L "$ROOT/$1" ] || return 0
  basename "$(readlink "$ROOT/$1")"
}

# Ids of the versions a process is running from.
running_ids() {
  local exe target versions
  versions="$(readlink -f "$VERSIONS")"
  for exe in /proc/[0-9]*/exe; do
    target="$(readlink "$exe" 2>/dev/null || true)"
    case "$target" in
      "$versions"/*/switch_launcher_embedder) basename "$(dirname "$target")" ;;
    esac
  done
}

# copy_entries FROM TO: the entries of a bundle, those that exist.
copy_entries() {
  local entry
  mkdir -p "$2"
  for entry in switch_launcher_embedder lib data bin share run-session.sh \
    install.sh VERSION; do
    if [ -e "$1/$entry" ]; then cp -a "$1/$entry" "$2/"; fi
  done
}

# Keeps a flat installation (before versions/) as a rollback target.
keep_flat() {
  local from="$1" legacy
  complete_runtime "$from" || return 1
  legacy="legacy-$(date +%Y%m%d%H%M%S)"
  copy_entries "$from" "$VERSIONS/$legacy"
  install -m755 "$SRC/run-session.sh" "$VERSIONS/$legacy/run-session.sh"
  mkdir -p "$VERSIONS/$legacy/bin"
  if [ -x "$HOME/.local/bin/switch-launcherd" ]; then
    cp -a "$HOME/.local/bin/switch-launcherd" "$VERSIONS/$legacy/bin/"
  fi
  switch_link previous "$legacy"
}

install_bundle() {
  local version flat=0 entry old running keep name
  version="$(head -n 1 "$SRC/VERSION")"
  id="${id:-$version}"
  [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || die "invalid version name: $id"

  if [ -e "$ROOT" ] && [ -n "$(ls -A "$ROOT" 2>/dev/null)" ] &&
    [ ! -L "$ROOT/current" ] && [ ! -f "$ROOT/switch_launcher_embedder" ] &&
    [ ! -d "$ROOT/versions" ]; then
    die "$ROOT is not a launcher installation; not replacing it"
  fi
  if [ ! -L "$ROOT/current" ] && [ -f "$ROOT/switch_launcher_embedder" ]; then
    flat=1
  fi

  mkdir -p "$VERSIONS"
  # Never over an existing version: it may be running.
  if [ -e "$VERSIONS/$id" ]; then id="$id-$(date +%Y%m%d%H%M%S)-$$"; fi
  rm -rf "$VERSIONS/.staging-$$"
  copy_entries "$SRC" "$VERSIONS/.staging-$$"
  chmod -R u+rwX,a+rX "$VERSIONS/.staging-$$"
  mv "$VERSIONS/.staging-$$" "$VERSIONS/$id"
  sync -f "$VERSIONS/$id"

  if [ "$flat" -eq 1 ]; then
    log "Migrating the previous flat installation"
    # Run from the flat folder itself: its files are the new version, and the
    # one kept aside by the old updater is the fallback.
    if [ "$SRC" = "$(readlink -f "$ROOT")" ]; then
      keep_flat "$ROOT.prev" || true
    else
      keep_flat "$ROOT" || log "The flat installation is incomplete: not kept"
    fi
  else
    # The version that runs is the one known to work.
    old="$(running_ids | head -n 1)"
    old="${old:-$(linked_id current)}"
    if [ -n "$old" ] && complete_runtime "$VERSIONS/$old"; then
      switch_link previous "$old"
    fi
  fi

  switch_link current "$id"
  install -m755 "$SRC/share/start-embedder.sh" "$ROOT/.start-embedder.new"
  mv -f "$ROOT/.start-embedder.new" "$ROOT/start-embedder.sh"
  rm -f "$STATE_DIR/update_pending" "$STATE_DIR/update_rolled_back" \
    "$STATE_DIR/boot_failures"
  sync -f "$ROOT"

  if [ "$flat" -eq 1 ]; then
    for entry in switch_launcher_embedder lib data bin share run-session.sh \
      install.sh VERSION; do
      rm -rf "${ROOT:?}/$entry"
    done
  fi
  # Left by the old in-place updater and deploy scripts.
  for entry in "$ROOT.new" "$ROOT.old" "$ROOT.prev" "$ROOT.failed"; do
    if [ -f "$entry/switch_launcher_embedder" ]; then rm -rf "$entry"; fi
  done

  keep=" $(linked_id current) $(linked_id previous) $(running_ids | tr '\n' ' ') "
  for entry in "$VERSIONS"/* "$VERSIONS"/.staging-*; do
    [ -d "$entry" ] || continue
    name="$(basename "$entry")"
    case "$keep" in *" $name "*) ;; *) rm -rf "$entry" ;; esac
  done

  # The daemon is part of the bundle now.
  rm -f "$HOME/.local/bin/switch-launcherd"
  log "Installed version $id in $ROOT"
}

# Unit of the removed full daemon mode, which earlier versions installed.
remove_stale_daemon_unit() {
  local unit="$CONFIG_HOME/systemd/user/switch-launcherd.service"
  [ -e "$unit" ] || return 0
  log "Removing the obsolete unit $unit"
  systemctl --user disable --now switch-launcherd.service ||
    log "Could not disable it (no user bus?); removing the file anyway"
  rm -f "$unit"
  systemctl --user daemon-reload || true
}

desktop_dir() {
  local dir
  dir="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
  echo "${dir:-$HOME/Desktop}"
}

install_session() {
  local share="$1/share" link
  case "$session" in
    bazzite)
      install -Dm644 "$share/ogui-steam" \
        "$CONFIG_HOME/gamescope-session-plus/sessions.d/ogui-steam"
      install -Dm644 "$share/switch-launcher.desktop" \
        "$DATA_HOME/applications/switch-launcher.desktop"
      # KDE only runs a desktop icon that is executable (trusted).
      install -Dm755 "$share/switch-launcher.desktop" \
        "$(desktop_dir)/switch-launcher.desktop"
      remove_stale_daemon_unit
      log "Game mode now starts the launcher (next session)."
      log "Switch now: steamosctl switch-to-game-mode"
      ;;
    sway)
      install -Dm644 "$share/sway/config" "$CONFIG_HOME/sway/config"
      install -Dm644 "$share/switch-launcher.service" \
        "$CONFIG_HOME/systemd/user/switch-launcher.service"
      if [ ! -e "$CONFIG_HOME/switch-launcher/config.toml" ]; then
        install -Dm644 "$share/config.example.toml" \
          "$CONFIG_HOME/switch-launcher/config.toml"
      fi
      # Earlier versions had the service enabled: that link would still start
      # it, outside the Sway config.
      link="$CONFIG_HOME/systemd/user/graphical-session.target.wants/switch-launcher.service"
      if [ -L "$link" ]; then rm "$link"; fi
      log "The Sway config starts the service: nothing to enable. Restart the machine to apply."
      ;;
    none) ;;
  esac
}

install_battery() {
  local bundle="$1"
  log "Installing the Legion Go controller battery helper (needs sudo)"
  sudo install -Dm755 "$bundle/bin/switch-launcher-legion-battery" \
    /usr/local/libexec/switch-launcher-legion-battery
  sudo install -Dm644 "$bundle/share/switch-launcher-legion-battery.service" \
    /etc/systemd/system/switch-launcher-legion-battery.service
  sudo systemctl daemon-reload
  sudo systemctl enable switch-launcher-legion-battery.service
  sudo systemctl restart switch-launcher-legion-battery.service
}

install_wifi_recovery() {
  local share="$1/share"
  log "Installing the Wi-Fi recovery service (needs sudo)"
  sudo install -Dm755 "$share/switch-launcher-wifi-reset" \
    /usr/local/libexec/switch-launcher-wifi-reset
  sudo install -Dm644 "$share/switch-launcher-wifi-reset.service" \
    /etc/systemd/system/switch-launcher-wifi-reset.service
  sed "s/@CONSOLE_USER@/$(id -un)/" "$share/50-switch-launcher-wifi.rules" \
    | sudo tee /etc/polkit-1/rules.d/50-switch-launcher-wifi.rules >/dev/null
  sudo chmod 644 /etc/polkit-1/rules.d/50-switch-launcher-wifi.rules
  sudo systemctl daemon-reload
}

bundle="$SRC"
if [ "$integration_only" -eq 0 ]; then
  install_bundle
  # Run from a flat installation, SRC has just been emptied.
  bundle="$VERSIONS/$id"
fi
install_session "$bundle"
if [ "$battery" -eq 1 ]; then install_battery "$bundle"; fi
if [ "$wifi_recovery" -eq 1 ]; then install_wifi_recovery "$bundle"; fi
