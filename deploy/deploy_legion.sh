#!/usr/bin/env bash
# switch_launcher — build & deploy helper for the Legion Go (Bazzite/gamescope).
#
# Usage:
#   ./deploy/deploy_legion.sh [options]
#
# By default, builds the native EGL embedder in release mode, deploys it
# atomically to thomas@10.0.0.76, updates the session script if needed,
# restarts gamescope-session-plus@ogui-steam.service, and prints startup logs.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEGION_HOST="${LEGION_HOST:-thomas@10.0.0.76}"
TARGET="embedder"
DO_BUILD=1
DO_DEPLOY=1
DO_RESTART=1
UPDATE_SESSION=1

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --embedder         Build/deploy the native EGL embedder (default)
  --gtk              Build/deploy the GTK runner (instead of the embedder)
  --host USER@IP     SSH target (default: $LEGION_HOST, or \$LEGION_HOST)
  --build-only       Only compile locally, do not deploy
  --skip-build       Only deploy the existing release bundle
  --no-restart       Deploy without restarting gamescope-session-plus
  --no-session       Do not overwrite sessions.d/ogui-steam on the console
  -h, --help         Show this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --embedder)   TARGET="embedder" ;;
    --gtk)        TARGET="gtk" ;;
    --host)       shift; [ $# -gt 0 ] || die "--host requires USER@IP"; LEGION_HOST="$1" ;;
    --host=*)     LEGION_HOST="${1#*=}" ;;
    --build-only) DO_DEPLOY=0 ;;
    --skip-build) DO_BUILD=0 ;;
    --no-restart) DO_RESTART=0 ;;
    --no-session) UPDATE_SESSION=0 ;;
    -h|--help)    usage; exit 0 ;;
    *)            die "Unknown option: $1 (try --help)" ;;
  esac
  shift
done

if [ -d "$HOME/flutter/bin" ] && [[ ":$PATH:" != *":$HOME/flutter/bin:"* ]]; then
  export PATH="$HOME/flutter/bin:$PATH"
fi

build_embedder() {
  command -v dart >/dev/null 2>&1 || die "dart not found in PATH (expected in ~/flutter/bin)."
  local engine_flag=(--no-download)
  if ! compgen -G "$REPO_DIR/build/flutter_engine/*/release/libflutter_engine.so" >/dev/null; then
    warn "No cached release libflutter_engine.so found; letting build_embedder.dart download or fail with instructions."
    engine_flag=()
  fi
  log "Building native embedder (release)…"
  (cd "$REPO_DIR" && dart run tool/build_embedder.dart --mode=release "${engine_flag[@]}")
}

build_gtk() {
  command -v flutter >/dev/null 2>&1 || die "flutter not found in PATH (expected in ~/flutter/bin)."
  local layer_pc="$HOME/.cache/gtk-layer-shell/root/usr/lib/x86_64-linux-gnu/pkgconfig"
  if [ -d "$layer_pc" ]; then
    export PKG_CONFIG_PATH="$layer_pc${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  else
    warn "gtk-layer-shell pkgconfig not found at $layer_pc (overlay may be disabled)."
  fi
  log "Building GTK Linux runner (release)…"
  (cd "$REPO_DIR" && flutter build linux --release)
  if command -v readelf >/dev/null 2>&1; then
    if ! readelf -d "$REPO_DIR/build/linux/x64/release/bundle/switch_launcher" | grep -q "libgtk-layer-shell.so.0"; then
      warn "libgtk-layer-shell.so.0 is NOT linked in switch_launcher."
    fi
  fi
}

deploy_bundle() {
  local src="$1"
  local rel_dest="$2"
  [ -d "$src" ] || die "Bundle directory not found: $src"

  log "Deploying $src -> $LEGION_HOST:~/$rel_dest…"
  tar -C "$src" -czf - . \
    | ssh "$LEGION_HOST" "rm -rf \"\$HOME/${rel_dest}.new\" && mkdir -p \"\$HOME/${rel_dest}.new\" \
        && tar -C \"\$HOME/${rel_dest}.new\" -xzf - \
        && rm -rf \"\$HOME/${rel_dest}\" && mv \"\$HOME/${rel_dest}.new\" \"\$HOME/${rel_dest}\""
}

deploy_embedder() {
  local src="$REPO_DIR/build/embedder/release/bundle"
  local rel_dest=".local/lib/switch-launcher-embedder"
  [ -x "$src/switch_launcher_embedder" ] || die "Missing $src/switch_launcher_embedder (run without --skip-build)."

  deploy_bundle "$src" "$rel_dest"

  log "Installing start-embedder.sh…"
  ssh "$LEGION_HOST" "install -Dm755 /dev/stdin \"\$HOME/.local/lib/switch-launcher-embedder/start-embedder.sh\"" \
    < "$REPO_DIR/deploy/bazzite/start-embedder.sh"

  if [ "$UPDATE_SESSION" -eq 1 ]; then
    log "Updating sessions.d/ogui-steam -> ogui-steam-embedder…"
    ssh "$LEGION_HOST" "install -Dm644 /dev/stdin \"\$HOME/.config/gamescope-session-plus/sessions.d/ogui-steam\"" \
      < "$REPO_DIR/deploy/bazzite/ogui-steam-embedder"
  fi
}

deploy_gtk() {
  local src="$REPO_DIR/build/linux/x64/release/bundle"
  local rel_dest=".local/lib/switch-launcher"
  [ -x "$src/switch_launcher" ] || die "Missing $src/switch_launcher (run without --skip-build)."

  deploy_bundle "$src" "$rel_dest"

  if [ "$UPDATE_SESSION" -eq 1 ]; then
    log "Updating sessions.d/ogui-steam -> ogui-steam…"
    ssh "$LEGION_HOST" "install -Dm644 /dev/stdin \"\$HOME/.config/gamescope-session-plus/sessions.d/ogui-steam\"" \
      < "$REPO_DIR/deploy/bazzite/ogui-steam"
  fi
}

restart_and_verify() {
  log "Restarting gamescope-session-plus@ogui-steam.service on $LEGION_HOST…"
  ssh "$LEGION_HOST" "systemctl --user restart gamescope-session-plus@ogui-steam.service"

  sleep 2
  log "Status & recent launcher log:"
  ssh "$LEGION_HOST" "pgrep -af 'switch_launcher(_embedder)?' || true; echo '---'; tail -n 15 \"\$HOME/.local/state/switch-launcher/launcher.log\" 2>/dev/null || true"
}

if [ "$DO_BUILD" -eq 1 ]; then
  if [ "$TARGET" = "embedder" ]; then
    build_embedder
  else
    build_gtk
  fi
fi

if [ "$DO_DEPLOY" -eq 1 ]; then
  if [ "$TARGET" = "embedder" ]; then
    deploy_embedder
  else
    deploy_gtk
  fi

  if [ "$DO_RESTART" -eq 1 ]; then
    restart_and_verify
  fi
fi

log "Done ($TARGET)."
