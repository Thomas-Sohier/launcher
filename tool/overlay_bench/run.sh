#!/bin/bash
# Draws a menu in the Guide window of the native embedder, above the main one,
# in a private headless Sway, and prints the cost of a frame and the memory
# used (docs/guide-window.md). About half a minute.
#   dart run tool/build_embedder.dart --mode=release --target=tool/overlay_bench/app.dart
#   tool/overlay_bench/run.sh [--backend wayland|x11] [--hz 144] [bundle/switch_launcher_embedder]
cd "$(dirname "$0")/../.." || exit 1

usage() {
  echo "Usage: tool/overlay_bench/run.sh [--backend wayland|x11] [--hz N] [bundle]" >&2
  exit 64
}
backend=wayland
hz=60
while [[ "${1:-}" == --* ]]; do
  [ $# -ge 2 ] || usage
  case "$1" in
    --backend) backend="$2" ;;
    --hz) hz="$2" ;;
    *) usage ;;
  esac
  shift 2
done
[[ "$backend" =~ ^(wayland|x11)$ && "$hz" =~ ^[1-9][0-9]*$ ]] || usage

app="${1:-build/embedder/release/bundle/switch_launcher_embedder}"
if [ ! -x "$app" ]; then
  echo "Embedder binary not found or not executable: $app" >&2
  echo "Build it first with:" >&2
  echo "  dart run tool/build_embedder.dart --mode=release --target=tool/overlay_bench/app.dart" >&2
  exit 1
fi
app=$(realpath "$app") || exit 1

run=$(mktemp -d) && mkdir "$run/home" || exit 1
trap 'kill "$sway" 2>/dev/null; wait "$sway" 2>/dev/null; rm -rf "$run"' EXIT
sed "s/1920x1080/2560x1600@${hz}Hz/" tool/headless_sway.conf > "$run/conf"
echo "exec sh -c 'echo \$DISPLAY > $run/display'" >> "$run/conf"
# The X11 windows ask for the size of the screen: floating, the Guide lies on
# the main one instead of being tiled beside it.
echo 'for_window [class="fl_launcher"] floating enable, move position 0 0' \
  >> "$run/conf"
clean=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 HOME="$run/home"
  XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS="unix:path=$run/none")
"${clean[@]}" WLR_BACKENDS=headless WLR_RENDERER=gles2 \
  WLR_LIBINPUT_NO_DEVICES=1 sway -c "$run/conf" > "$run/sway.log" 2>&1 &
sway=$!
for _ in $(seq 40); do [ -s "$run/display" ] && break; sleep .2; done
[ -s "$run/display" ] || { cat "$run/sway.log"; exit 1; }
socket=$(cd "$run" && ls -d wayland-? | head -1)
ipc=$(ls "$run"/sway-ipc.* | head -1)

if [ "$backend" = x11 ]; then
  server="DISPLAY=$(cat "$run/display")"
else
  server="WAYLAND_DISPLAY=$socket"
fi

echo "Native embedder, $backend backend, $hz Hz: $app"
: > "$run/app.log"
"${clean[@]}" "$server" timeout 40 "$app" --backend "$backend" \
  > "$run/app.log" 2>&1 &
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
# Sway does not run for_window again for an X11 window mapped anew: the Guide
# would be tiled under the main one, and the picture would not show it.
if [ "$backend" = x11 ]; then
  "${clean[@]}" SWAYSOCK="$ipc" swaymsg \
    '[class="fl_launcher" tiling] floating enable, move position 0 0' > /dev/null
fi
sleep .5
sample_rss
# At full size: scaling down would blend the edges into colours of their own.
"${clean[@]}" WAYLAND_DISPLAY="$socket" grim -t ppm "$run/shot.ppm"
echo "colours left once the menu is closed (1 = nothing):" \
  "$(tail -n +4 "$run/shot.ppm" | od -An -v -tx1 -w3 | uniq | sort -u | wc -l)"
while kill -0 "$bench" 2>/dev/null; do
  sample_rss
  sleep .2
done
wait "$bench" || echo "exit $?"
awk -v peak="$peak_rss_kb" -v last="$last_rss_kb" \
  'BEGIN { printf "BENCH rss peak %.1f MiB, last %.1f MiB\n", peak / 1024, last / 1024 }'
grep BENCH "$run/app.log" || tail -5 "$run/app.log"
