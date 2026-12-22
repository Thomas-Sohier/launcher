#!/bin/bash
# Draws a menu above a window through both GTK overlay paths (or the native
# EGL/Wayland embedder with --embedder), in a private headless Sway, and prints
# the cost of a frame (docs/guide-window.md). About a minute.
#   GTK:
#     flutter build linux --release -t tool/overlay_bench/app.dart
#     tool/overlay_bench/run.sh [bundle/switch_launcher] [extra library folder]
#   Embedder:
#     dart run tool/fetch_flutter_engine.dart --mode=release
#     dart run tool/build_embedder.dart --mode=release --target=tool/overlay_bench/app.dart
#     tool/overlay_bench/run.sh --embedder [bundle/switch_launcher_embedder]
cd "$(dirname "$0")/../.." || exit 1

embedder_mode=0
if [ "${1:-}" = "--embedder" ]; then
  embedder_mode=1
  shift
fi

if [ "$embedder_mode" -eq 1 ]; then
  embedder_arg="${1:-build/embedder/release/bundle/switch_launcher_embedder}"
  if [ ! -x "$embedder_arg" ]; then
    echo "Embedder binary not found or not executable: $embedder_arg" >&2
    echo "Build it first with:" >&2
    echo "  dart run tool/fetch_flutter_engine.dart --mode=release" >&2
    echo "  dart run tool/build_embedder.dart --mode=release --target=tool/overlay_bench/app.dart" >&2
    exit 1
  fi
  app=$(realpath "$embedder_arg") || exit 1
else
  app=$(realpath "${1:-build/linux/x64/release/bundle/switch_launcher}") || exit 1
fi

run=$(mktemp -d) && mkdir "$run/home" || exit 1
trap 'kill "$sway" 2>/dev/null; wait "$sway" 2>/dev/null; rm -rf "$run"' EXIT
sed 's/1920x1080/2560x1600/' deploy/sway/headless.conf > "$run/conf"
echo "exec sh -c 'echo \$DISPLAY > $run/display'" >> "$run/conf"
clean=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 HOME="$run/home"
  XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS="unix:path=$run/none")
"${clean[@]}" WLR_BACKENDS=headless WLR_RENDERER=gles2 \
  WLR_LIBINPUT_NO_DEVICES=1 sway -c "$run/conf" > "$run/sway.log" 2>&1 &
sway=$!
for _ in $(seq 40); do [ -s "$run/display" ] && break; sleep .2; done
[ -s "$run/display" ] || { cat "$run/sway.log"; exit 1; }
socket=$(cd "$run" && ls -d wayland-? | head -1)

if [ "$embedder_mode" -eq 1 ]; then
  echo "Native EGL/Wayland embedder: $app"
  : > "$run/app.log"
  "${clean[@]}" WAYLAND_DISPLAY="$socket" \
    timeout 40 "$app" --backend wayland > "$run/app.log" 2>&1 &
  bench=$!
  peak_rss_kb=0
  last_rss_kb=0
  sample_rss() {
    local target child status kb
    child=$(ps -o pid= --ppid "$bench" 2>/dev/null | tr -d ' ' | head -1)
    target="${child:-$bench}"
    status="/proc/$target/status"
    [ -r "$status" ] || return 0
    kb=$(awk '/^VmRSS:/ {print $2}' "$status" 2>/dev/null)
    [ -n "$kb" ] && last_rss_kb=$kb
    kb=$(awk '/^VmHWM:/ {print $2}' "$status" 2>/dev/null)
    if [ -n "$kb" ] && [ "$kb" -gt "$peak_rss_kb" ]; then
      peak_rss_kb=$kb
    fi
  }
  until grep -q 'BENCH empty' "$run/app.log" || ! kill -0 "$bench" 2>/dev/null
  do sample_rss; sleep .1; done
  sleep .5
  sample_rss
  "${clean[@]}" WAYLAND_DISPLAY="$socket" grim -s 0.1 -t ppm "$run/shot.ppm"
  echo "colours left once the menu is closed (1 = nothing):" \
    "$(tail -c +16 "$run/shot.ppm" | od -An -v -tx1 -w3 | sort -u | wc -l)"
  while kill -0 "$bench" 2>/dev/null; do
    sample_rss
    sleep .2
  done
  wait "$bench" || echo "exit $?"
  awk -v peak="$peak_rss_kb" -v last="$last_rss_kb" \
    'BEGIN { printf "BENCH rss peak %.1f MiB, last %.1f MiB\n", peak / 1024, last / 1024 }'
  grep BENCH "$run/app.log" || tail -5 "$run/app.log"
  exit 0
fi

for wayland in 0 1; do
  echo "Wayland overlay: $wayland"
  : > "$run/app.log"
  "${clean[@]}" LD_LIBRARY_PATH="$2" DISPLAY="$(cat "$run/display")" \
    GAMESCOPE_WAYLAND_DISPLAY="$socket" GDK_BACKEND=x11 \
    SWITCH_LAUNCHER_WAYLAND_OVERLAY=$wayland timeout 40 "$app" \
    > "$run/app.log" 2>&1 &
  bench=$!
  until grep -q 'BENCH empty' "$run/app.log" || ! kill -0 "$bench" 2>/dev/null
  do sleep .1; done
  sleep .5
  "${clean[@]}" WAYLAND_DISPLAY="$socket" grim -s 0.1 -t ppm "$run/shot.ppm"
  echo "colours left once the menu is closed (1 = nothing):" \
    "$(tail -c +16 "$run/shot.ppm" | od -An -v -tx1 -w3 | sort -u | wc -l)"
  wait "$bench" || echo "exit $?"
  grep BENCH "$run/app.log" || tail -5 "$run/app.log"
done
