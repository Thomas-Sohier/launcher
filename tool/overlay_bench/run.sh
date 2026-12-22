#!/bin/bash
# Draws a menu above a window through both overlay paths, in a private headless
# Sway, and prints the cost of a frame (docs/guide-window.md). About a minute.
#   flutter build linux --release -t tool/overlay_bench/app.dart
#   tool/overlay_bench/run.sh [bundle/switch_launcher] [extra library folder]
cd "$(dirname "$0")/../.." || exit 1
app=$(realpath "${1:-build/linux/x64/release/bundle/switch_launcher}") || exit 1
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
