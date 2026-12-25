#!/usr/bin/env bash
# switch_launcher — build & deploy helper for the Legion Go (Bazzite/gamescope).
#
# Usage:
#   ./deploy/deploy_legion.sh [options]
#
# By default, builds the native EGL embedder in release mode, installs it beside
# the running version on thomas@10.0.0.76, updates the session file,
# restarts gamescope-session-plus@ogui-steam.service, and prints startup logs.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEGION_HOST="${LEGION_HOST:-thomas@10.0.0.76}"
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
  --host USER@IP     SSH target (default: $LEGION_HOST, or \$LEGION_HOST)
  --build-only       Only compile locally, do not deploy
  --skip-build       Only deploy the existing release bundle
  --no-restart       Deploy without restarting gamescope-session-plus
  --no-session       Do not touch sessions.d/ogui-steam nor the desktop entries
  -h, --help         Show this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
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

# The bundle is streamed to a temporary folder of the console, where its own
# install.sh lays it out beside the running version.
deploy_embedder() {
  local src="$REPO_DIR/build/embedder/release/bundle"
  [ -f "$src/install.sh" ] || die "No bundle in $src (run without --skip-build)."

  local version sha id session=none
  version="$(head -n 1 "$src/VERSION")"
  sha="$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || echo local)"
  id="$version-$sha-$(date +%Y%m%d%H%M%S)"
  [[ "$id" =~ ^[A-Za-z0-9._+-]+$ ]] || die "Invalid version name: $id"
  [ "$UPDATE_SESSION" -eq 0 ] || session=bazzite

  local remote
  remote='set -e; dir=$(mktemp -d); trap '\''rm -rf "$dir"'\'' EXIT; tar -C "$dir" -xzf -; bash "$dir/install.sh"'
  log "Deploying $src -> $LEGION_HOST (version $id)…"
  tar -C "$src" -czf - . | ssh "$LEGION_HOST" "$remote --session $session --id '$id'"

  ssh "$LEGION_HOST" "[ ! -e \"\$HOME/.local/lib/switch-launcher\" ] \
    || echo '~/.local/lib/switch-launcher (old GTK runner) is no longer used; delete it when you want.'"
}

restart_and_verify() {
  log "Restarting gamescope-session-plus@ogui-steam.service on $LEGION_HOST…"
  ssh "$LEGION_HOST" "systemctl --user restart gamescope-session-plus@ogui-steam.service"

  sleep 2
  log "Status & recent launcher log:"
  ssh "$LEGION_HOST" "pgrep -af 'switch_launcher_embedde[r]' || true; echo '---'; tail -n 15 \"\$HOME/.local/state/switch-launcher/launcher.log\" 2>/dev/null || true"
}

if [ "$DO_BUILD" -eq 1 ]; then
  build_embedder
fi

if [ "$DO_DEPLOY" -eq 1 ]; then
  deploy_embedder

  if [ "$DO_RESTART" -eq 1 ]; then
    restart_and_verify
  fi
fi

log "Done."
