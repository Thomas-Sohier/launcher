# 🎮 switch_launcher

**English** · [Français](README.fr.md)

An application launcher for **Linux** (Sway and gamescope / Bazzite), inspired by
the Nintendo Switch home screen and driven **with a controller** (or by touch).
The **Guide** button opens a menu over the running application and pauses
compatible local applications (cgroup freeze, otherwise `SIGSTOP`).

<p align="center">
  <img src="docs/images/en/home.jpg" width="100%" alt="Home screen: a row of covers, Minecraft selected">
</p>
<table>
  <tr>
    <td width="33%"><img src="docs/images/en/guide.jpg" alt="Guide menu over a paused game"></td>
    <td width="33%"><img src="docs/images/en/quick-menu.jpg" alt="Quick settings over a game"></td>
    <td width="33%"><img src="docs/images/en/launch.jpg" alt="Launch screen of a game with its cover"></td>
  </tr>
  <tr>
    <td align="center"><b>Guide menu</b>, game paused</td>
    <td align="center"><b>Quick settings</b> in game</td>
    <td align="center"><b>Launching</b> a game</td>
  </tr>
</table>

<sub>Real interface, rendered with sample data. Game covers and pictures belong to
their respective publishers; no game is provided with this project.</sub>

## Contents

- [What you can do](#what-you-can-do)
  - [Home screen & navigation](#home-screen--navigation)
  - [Launch, pause and resume](#launch-pause-and-resume)
  - [Library & sources](#library--sources)
  - [Status bar & profile](#status-bar--profile)
- [Controls](#controls)
- [Installation](#installation)
- [Configuration (config.toml)](#configuration-configtoml)
- [Quick troubleshooting](#quick-troubleshooting)
- [Development & tests](#development--tests)
- [Documentation](#documentation)

> Main targets: a Debian 12 living-room PC (Sway, kiosk session) and the
> **Legion Go** (Bazzite / gamescope). This is neither an emulation frontend nor
> a media center: it is a simple hub to launch and resume your games and
> applications.

---

## What you can do

### Home screen & navigation
- **Readable from the couch**: dark graphite theme, bundled fonts
  (**Plus Jakarta Sans** and **JetBrains Mono**), **Lucide** icons, automatic
  scaling with the screen height and a manual setting from **75% to 150%**
  (*Settings › Appearance › Interface size*).
- **Console-like micro-animations**: the focused tile or dock button lifts, the
  confirmed item sinks for a moment, the cursor bounces against an edge, pages,
  menus and panels fade or slide in (150 to 260 ms, never delaying the
  controller). *Settings › Appearance › Interface animations* turns them all off; so does the
  system accessibility option.
- ***All* row & home filters**: by default, the home screen shows a single
  *All* row with every application (*Settings › Home › Home filters*
  is off by default). Turning *Home filters* on restores the per-source **L/R**
  cycle (*All* → *Favorites* → *Apps*, *Emulation*…), still opening on *All*.
  In folder mode, *Home* already shows everything.
- **Favorites (Y)**: pin your preferred tiles in a *Favorites* row, right after
  *All*.
- **Last launched**: by default, rows put the most recent applications first
  (can be turned off with *Tile order* → *Configuration*). The history is stored
  in `$XDG_STATE_HOME/switch-launcher/history.json`.
- **Play time**: the *Last launched* line adds the total time spent in that
  application (in minutes, then hours and minutes, whole hours from 10 h;
  nothing under a minute). Only time running on screen counts: not the startup,
  nor a pause, nor a session left at the home screen, nor sleep. Stored in
  `$XDG_STATE_HOME/switch-launcher/play_time.json`, saved at every pause and
  exit, and every 5 min in game.
- **Power draw per game**: on battery, one reading a minute with the game on
  screen, averaged per TDP (or mode) and frame limit. After 5 min, *Options ›
  Informations* shows what the whole machine draws, how long a **full** battery
  lasts at that rate, the GPU load and the average brightness ("TDP 10 W · 40
  FPS: 14 W · about 3 h 37 · GPU 99 % · screen 50 %"), for the three settings
  played the most. An average covers about 5 h of play. These readings also give
  the **estimate** under the power sliders ("≈ 14 W · 2 h 10 remaining"), in the
  quick menu and in *Settings › Power & display*; nothing shows before a first
  reading. Stored in
  `$XDG_STATE_HOME/switch-launcher/energy_log.json`.
- **Folders**: group your applications by source (*Steam*, *Emulation*,
  *PC games*, *Applications*, *My additions*) from *Settings › Home*.
  Tile shape is configured there too (*Tile shape*).
- **All software**: beyond the row limit (**12** by default, adjustable from 6
  to 100), the *All software* tile (or the *Library* button of the dock) opens
  the whole catalog, filterable with **L/R**, sortable with **+** (recent,
  A–Z, Z–A, most played) and searchable with **−** (virtual keyboard; **B** clears the
  search before leaving). The tile shows up to three covers (games missing from
  the row first) and, in its last quarter, the number of applications.
  Folders and *All software* are shown as an edge-to-edge grid of at least **5**
  columns (*Grid columns*, from 3 to 10), with whole rows only: tiles shrink a
  little when that fits one more row, and the width freed takes more columns.
  The title of
  the selected tile fits the width of the card, on 2 lines at most. Row and grid
  are aligned with the content edges of the top and bottom bars (same inset);
  the top bar does not repeat the name of the open folder, the breadcrumb in the
  footer is enough.
- **Visual & sound feedback**: full-screen launch screen — sharp cover in the
  center over its blurred copy (or the colors of the generated cover), title,
  progress bar (it stops 12 s after the application has taken the screen; clocks
  and animated pictures stop too, nothing is drawn behind the game), performance
  profile summary with estimated battery life when available, **B** / **Y** hints (touchable). **B** cancels the launch,
  even while waiting for the Steam client; clear notifications at the bottom of
  the screen (success / error, 4 s; failures are told in one translated
  sentence, the details go to the log) and synthesized sound effects including a
  gentle startup chime (can be turned off and adjusted via *Effect volume* in
  *Settings › Audio*).

### Launch, pause and resume
- **Guide menu**: pauses a `pausable` local application and opens a panel on the
  left (cover, pause and session duration): *Resume*, *Return to launcher* (game
  kept paused), *Switch game* (the last 3 launched; the current game is closed
  after confirmation, only one stays in memory), *Game profile* (also on **Y**),
  *Sleep* and *Close game* (with confirmation).
- **Kept session**: going back to the home screen leaves the application paused
  as the first tile (*Paused*). Launching another application asks for
  confirmation first (*Cancel* selected by default).
- **Process isolation & memory protection (Linux)**: local games (outside
  Steam/Flatpak) start directly inside a transient systemd user scope via
  `systemd-run --user --scope` (`Delegate=yes`, `OOMPolicy=kill`,
  `TimeoutStopSec=5s`, bound to the launcher unit), avoiding any startup race
  before cgroup adoption (falling back to `setsid` + adoption when `systemd-run`
  is unavailable). Automatic `MemoryHigh` (~85 % of total RAM on systems with
  ≥ 6 GiB RAM, paired with `OOMPolicy=kill`) contains memory/GTT leaks in a game
  instead of freezing gamescope or the launcher. Forced termination tries atomic
  kernel `cgroup.kill` first, then `StopUnit` over D-Bus for launcher-owned
  scopes, then POSIX `SIGKILL`.
- **Power menu**: *Sleep*, *Restart* and *Power off* (with confirmation for the
  last two).
- **Screen off (gamescope game session)**: at the home screen, with no
  application in the foreground, the screen dims then turns off after the delay
  set in *Settings › Power & display › Screen off* (dimmed 30 s before). The console is
  put to sleep after *Auto sleep* (*Never*, `15` min by default or `30` min, on
  battery only), also when it is unplugged once the screen is off. The Guide
  menu open over a paused game does not keep the screen on.
  The press that turns a dark screen back on does nothing
  else; while dimmed, controls act normally. A kept *Paused* session does not
  prevent it. Elsewhere (Sway, KDE, nested gamescope, Windows, macOS), the
  system manages its own screen and the setting is not shown.
- **Joystick ring LEDs (Legion Go)**: *Settings › Controllers › Joystick LEDs*
  switches the rings between *Off*, *Accent colour* (synced to `accent`) and
  *White*. Only shown when `/sys/class/leds/go:rgb:joystick_rings` is present.
- **Controller vibration (Legion Go)**: *Settings › Controllers › Vibration*
  selects *Off*, *Low*, *Medium* or *High* (`rumble_intensity`). Only shown
  when `/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity` is
  present (writable via `deploy/udev/99-switch-launcher-legion-go.rules`).
- **Audio output switching**: when PipeWire exposes at least two outputs
  (including `[Audio/Sink]` filter-chain sinks such as `Legion GO`), the quick
  menu shows an *Audio output* row to switch with **Left/Right**. Each output
  is named after what it is (*Speakers*, *Headphones*, *HDMI / DisplayPort*,
  *Bluetooth*, *USB audio*) with its icon, and the name of the screen or device
  underneath when it has one (read with `pw-dump`). The last volume chosen for
  each output is remembered and restored when switching back.
- **Screenshots**: pressing the screenshot action (`ui_screenshot`) saves a PNG
  to `~/Pictures/switch-launcher/` via `grim` and shows a confirmation toast.
- **Charge limit**: *Settings › Power & display › Charge limit* stops charging before
  100 % to spare the battery; turn it off for a full charge. The machine sets the
  level (it cannot be changed on the Legion Go) and keeps the choice itself:
  nothing goes to `config.toml`. Only shown when UPower can limit the battery.
- **Desktop button (Bazzite)**: a dock button to switch to KDE through
  `steamos-manager` (only shown when available).
- **Steam Big Picture button**: a dock button that opens Steam's full-screen
  interface, shown when `steam` is installed, an account is signed in on this
  machine and the *Steam* source is on (`source_steam`). The **Guide** button
  opens the Guide menu over it without pausing Steam; closing the application
  asks Steam to quit.
- **Quick menu (Legion Go)**: a panel on the right with three tabs (**L/R** to
  switch between *Controls*, *Graphics* and *Performance*); the game keeps
  running behind it. Brightness, volume and global CPU/performance settings
  (including CPU boost, SMT and CPU cores) are persisted in
  `~/.local/state/switch-launcher/` and restored on startup across reboots.
  - *Controls*: brightness (greyed out while an external screen is connected:
    only the built-in panel can be dimmed) and volume sliders and the audio
    output; **Wi-Fi**,
    **Bluetooth** and **Airplane** tiles (**A** toggles; enabling Airplane mode
    asks for a second **A** within 4 s to avoid cutting Bluetooth by mistake;
    airplane = all radios off) and a **WireGuard** line (← / →: *Turned off* or
    one tunnel, only one at a time); **Night light**, **Microphone**,
    **Touchpad** and **Gyroscope** tiles (the last two with InputPlumber only;
    the choice is remembered and restored after sleep or a restart); **Virtual
    keyboard** while an application is running in Gamescope (opens the
    controller keyboard in the overlay without pausing the app and types
    directly into it via X11 XTest); then the options pinned from the game
    configuration.
  - *Graphics*: an active pipeline micro-bar summarises the image chain
    (`OptiScaler → MAKO`) and each detected engine (**MAKO** and
    **OptiScaler**) opens as an exclusive accordion with its role subtitle and
    status badge (opening one collapses the other to a 1-line summary),
    exposing full settings without needing the keyboard `Insert` menu:
    upscaler, render ratio, RCAS sharpness, frame generation, output scaling,
    CAS, mipmap bias, overlay toggle and *Show FPS* (`OptiScaler.ini` changes
    apply on the next game start, with section-aware updates that preserve
    comments and unmanaged keys). Below, the Gamescope *Image* filter (FSR,
    NIS…) with its sharpness (0 to 20, 20 = sharpest; only with FSR or NIS),
    *Stats* (mangoapp) and *HDR*.
  - *Performance*: the profile being edited (default or game), live telemetry,
    then the *Mode* (Eco, Balanced, Perf, Custom), power (TDP; adjusting it
    switches to *Custom* by itself), *Frame rate* and screen refresh rate. Only
    the frame limits the screen holds exactly are offered (30, 48, 60, 72 and
    144 on the Legion Go). The refresh rate follows the limit: the lowest rate
    of the screen that is a multiple of it, otherwise the lowest one fast
    enough, the highest with no limit; on the Legion Go, 60 Hz for 30 and 60,
    144 Hz for 48, 72, 144 and *No limit*. When the limit needs a rate that
    draws more than the lowest one, it is written next to it ("48 FPS · 144
    Hz"). Setting the limit back to the
    inherited value also removes the rate it had brought. Same rule in game
    configuration and *Settings*.
  - ***Optimise this game*** (in game) looks for the lowest power that holds the
    frame limit: choose the limit, press **A**, close the menu and play a
    demanding scene for a few minutes. The launcher lowers the TDP 2 W at a time
    (about 40 s per try), keeps the lowest one holding 95% of the pace and saves
    it in the game's profile. **A** again stops and restores the former
    settings; opening a menu starts the current try again. Without a frame
    limit, the pace of the start is the reference. Needs a gamescope session
    that publishes its frame rate (`$GAMESCOPE_STATS`), otherwise the row is
    dimmed.
  - ***To last longer***: on battery and in game, two pieces of advice at most
    from the settings and the readings (no frame limit, screen at 144 Hz, GPU
    far from busy, high brightness). Nothing changes by itself.
  - Still on *Performance*, under *Advanced (CPU & GPU)*: manual GPU clock
    (automatically preserves the observed upper bound and silently raises to
    the hardware minimum when `amdgpu` rejects a lower manual clock), CPU
    boost, SMT and half-rate shading. *More settings* unfolds CPU cores, power
    preference (EPP, `amd_pstate_epp`) and gyro mode.
  - Telemetry refreshes every second only while the *Performance* tab is open:
    aggregate and per-core CPU %, CPU temp, GPU %, clock MHz, temp and VRAM
    (combining static VRAM and GTT on AMD APUs with BIOS UMA set to *Auto*),
    system RAM, APU power (W), battery power (UPower `EnergyRate`), fan RPM. In
    game, it adds what the game uses: *CPU* (share of all cores, 0% for a
    paused game) and *Memory* (reclaimable file cache not counted). A figure
    the system does not keep is left out.
  The *Complete quick menu by default* toggle in *Settings › Appearance*
  (`quick_menu_complete`) opens the menu with the expert settings already
  unfolded.
- **Game configuration (4 categories)**: a two-column view (*Performance*,
  *Display & Graphics*, *Controller & Gyro* when supported, and *Summary* in
  per-game mode) shared between global defaults and per-game overrides.
  *Summary* lists only active overrides relative to the global profile with a
  *Reset all to global* action; *Display & Graphics* flags conflicting
  upscalers/frame generators (Gamescope FSR + OptiScaler, or MAKO + OptiScaler
  frame generation). Use **L/R** to switch categories, **→/A** to enter a
  category, **←/→** to adjust, **Y** to pin (global) or reset a row
  (per-game), **+** for help, and **B** to return to the sidebar or close. **↑** from the
  first category or the first row goes to the profiles, **↓** comes back to it.
- **Hardware tuning & VRAM limits (*Game configuration › Performance*)**:
  - *Auto-TDP* (with configurable *Auto-TDP min power*, 8 W by default):
    adjusts TDP live during gameplay to hold the FPS limit (fast ramp-up on
    drops, conservative ramp-down after stable samples, pauses on overlays and
    yields immediately on manual TDP edits).
  - *3-tier AMD TDP & thermal target*: *Cap TDP boost spikes* (SPL+2 W /
    SPL+5 W), *Slow boost (sPPT)*, *Fast boost (fPPT)* and *Thermal limit*
    (*Automatic* by default, 65–95 °C starting at 85 °C when enabled) via
    `lenovo-wmi-other` `firmware-attributes` or `ryzenadj` fallback.
  - *CPU & GPU clock bounds*: *Max CPU clock* (`scaling_max_freq`) and *Min GPU
    clock* floor in manual GPU mode (`pp_od_clk_voltage`, fallback to
    `steamos-manager`).
  - *Custom VRAM limit* (*Automatic* or 2–12 GB, 6 GB default when enabled):
    injected at game launch via `DXVK_CONFIG` (`dxgi.maxDeviceMemory` /
    `dxgi.maxSharedMemory`) and `override_vram_size` (Mesa/RADV), including
    Flatpak `--env=` while preserving `customEnv` precedence.
  - Non-root sysfs access on the Legion Go is granted by
    `deploy/udev/99-switch-launcher-legion-go.rules`.
- **Per-game profile**: in game, every setting applies immediately and is saved
  in that game's profile; from the home screen, in the default profile
  (`perf_profiles.json`). The game's profile is applied at launch (the launch
  screen sums it up, **Y** opens its settings as soon as the game runs). On the
  home screen, a transient power-save caps the display to **60 Hz** and the TDP
  to **8 W** (when supported) without touching the saved default profile; any
  manual tweak in the quick menu on home is kept until the next return to home,
  and games always receive their full profile or baseline. **X** resets the
  game. A setting the machine does not offer is hidden, a blocked setting says
  why. The screen refresh rate and half-rate shading have their own rows when the
  machine offers them.
- **Time and batteries in game**: both panels show the time, the controllers'
  batteries and the machine's battery with the time left.
- **Low battery alert & automatic eco mode**: configurable warning threshold in
  *Settings › Power & display › Low battery warning* (*Off*, or **5% to 25%** in 5%
  steps, 15% by default; plus a 5% critical alert when above 5%), and a
  separate *Controller low battery warning* (*Off*, or **5% to 25%** in 5%
  steps, 25% by default, also available on desktops without a host battery)
  when a controller gets low — visible over the game
  without pausing it or taking its controls. *Settings › Power & display › Auto
  eco mode* (on by default) also caps power (TDP, 8 W by default), frame rate
  (30 FPS by default) and refresh rate (60 Hz) once the battery drops below the
  chosen threshold (30% by default) in game, turns the CPU boost off and lowers
  the brightness (50% at most by default), without touching saved game profiles;
  plugging in restores normal settings. A setting changed by hand in the quick
  menu wins, in that game only.
- **Battery life choice**: *Settings › Power & display › What matters most* sets
  the battery ceilings, eco mode, screen off, sleep and LEDs at once: *Longest
  battery* (8 W, 60 Hz, eco at 6 W), *Balanced* (the defaults) or *Performance*
  (20 W, 144 Hz). *Custom* shows as soon as one value differs. **+** explains
  every row of that page.
- **Panel saving**: *Panel backlight saving* (0 to 4) lowers the backlight of the
  built-in panel on battery while compensating the picture (amdgpu's
  `panel_power_savings`); colours lose accuracy at the higher levels. Nothing is
  written until you touch it; the row is hidden without this hardware, or
  without the udev rule that grants write access
  (`deploy/udev/99-switch-launcher-legion-go.rules`, to copy into
  `/etc/udev/rules.d/`). After a visit to the KDE desktop, the kernel may refuse
  the setting until a restart: the launcher says so.
- **Render resolution** (*Game configuration › Display & Graphics*): a Steam game
  draws at 100, 75 or 50% of the screen (2560 × 1600, 1920 × 1200 or 1280 × 800
  on the Legion Go) and gamescope enlarges the picture, preferably with the FSR
  filter. Taken into account at the next start, the screen's size being restored
  when the game ends. Other games keep the size of the screen.
- **Controllers & Bluetooth hub**: *Controllers* (from the dock or *Settings ›
  Controllers*) lists connected controllers (built-in, Bluetooth and USB, with
  battery badges) and manages **Bluetooth** pairing directly via BlueZ (turn
  Bluetooth on, scan for controllers, pair & connect, disconnect, forget — with
  a built-in `NoInputNoOutput` BlueZ pairing agent so pairing works in
  dedicated Gamescope sessions without a desktop environment). **← / →**
  go from the controllers to the Bluetooth devices shown next to them, **↑ / ↓**
  walk one column. **X** starts or stops the search, **Y** forgets a device
  (after confirmation). Under
  InputPlumber (Legion Go), external Bluetooth/USB controllers work alongside
  the built-in gamepad (hybrid input with synchronized isolation), each game's
  *Controller* tab offers a **Keyboard navigation** toggle (off by default: maps
  D-pad & left stick to arrow keys, **A** to Enter and **B** to Escape for
  keyboard-driven apps), special Legion buttons route exclusively to D-Bus
  without leaking inputs to games, and Guide button remapping is hidden when the
  backend does not support learning.

- **Connections** (*Settings › Connections*, Linux):
  - *Wi-Fi* and *Bluetooth* switches, the same as in the quick menu; **← / →**
    go from one to the other.
  - *Wi-Fi networks*: the networks in range, the one in use then the saved ones
    first. **A** connects (the password is typed on the virtual keyboard, a
    refused one is not kept), **Y** forgets. Hidden networks, WEP
    and networks with a login (enterprise, eduroam) are not supported.
  - The page of a saved network opens with **A** on the one in use, **X** on
    the others: *Disconnect* or *Connect*, *Band*, *Stay on this
    access point*, *Forget*, then signal,
    frequency and channel, link speed, security, IP address, gateway, DNS
    servers and MAC address (what is only known while connected shows then).
    *Band* keeps the network on 2.4, 5 or 6 GHz, as the adapter allows, instead
    of *Automatic*: useful if the connection drops when the console changes
    band. The network in use is joined again at once; if the band does not
    work, the previous one comes back.
    *Stay on this access point* keeps the one in use, among those sharing the
    name of the network: the console no longer looks for a better one, a search
    that can cause stutters or cut the connection while you play. **+** explains
    it. Turn it off if you move to another room or change your router.
  - *Bluetooth devices*: search, pair, connect, disconnect and forget any
    device, headsets included; the same actions as in *Controllers*.
  - *WireGuard*: *Import a configuration…* picks the `.conf` file of your VPN.
    Its name becomes the name of the tunnel (15 characters at most, no spaces).
    **A** connects or disconnects a tunnel, **Y** removes it. An imported tunnel
    connects at once, and again when the machine starts.
    *Import from a phone…* shows a QR code: scan it with a phone on the same
    network, then choose the `.conf` file or paste its content on the page that
    opens. The console shows the server and asks before adding the tunnel. The link works
    once, for 2 minutes. The configuration, private key included, crosses the
    local network unencrypted (HTTP): avoid public Wi-Fi.

  Wi-Fi networks and tunnels are kept by NetworkManager, not by the launcher;
  without it, the lists say so.

### Library & sources
- **PC games (local folders)**: add your folders in *Settings › Library › Local
  folders › Game folders* (a page with *Add a folder…* and your folders;
  removing one asks for confirmation). Executables are detected automatically
  (Linux ELF / `#!` scripts, `.AppImage`, `.exe` via `exe_runner` — when left
  empty (*Automatic*), `umu-run` is used automatically if in `PATH` with an
  isolated Wine prefix per game and FSR 4 eligibility, falling back to `wine`,
  with manual override in *Settings › Library* or `config.toml` — and `.app` on
  macOS), and so are local covers (`cover`,
  `poster`, `boxart`, `folder`, the game's name, `icon`).
- **Applications added by hand**: *Settings › Applications* lists your
  applications (thumbnail, name, command). *Add an application…* offers in
  a single list the Flatpaks, the desktop entries (`.desktop`) and the programs
  (`.exe` when `exe_runner` is set or auto-detected via `umu-run`/`wine`,
  `.AppImage`) found in `~/Games`,
  `~/Applications`, your downloads and your desktop. **A** adds one without
  leaving the list; what already has a tile is marked. For anything else, *Choose
  a file…* (**Y**, or the last row) opens the browser: an executable or
  `.desktop` file. **A** on an application opens its page:
  - *Launch*: start the application directly from its page (useful when hidden
    from the home screen), file (replacing it also changes the name, command
    and folder), command, arguments (`"two words"`, `\` to escape; no shell),
    working folder (**Y** clears it), full screen (Sway only);
  - *Game info* sub-page: **Cover** (online search, **Y** resets), **Background
    image** (widescreen hero search, **Y** removes) and **Game ID** (Steam /
    SteamGridDB ID; used automatically for cover and background searches);
  - *Identity*: name, subtitle, badge (with the virtual keyboard);
  - *Behaviour*: Guide button (*Opens the Guide menu*, *Goes to the home screen*
    or *Closes it*) and, if the menu opens, what happens to the application
    (*Pauses it*, *Keeps it on screen* for streaming, *Lets it play behind* for
    music);
  - *Remove*: after confirmation; the file is not deleted.
- **Installed applications (Linux, offline)**:
  - **Steam**: reads the local manifests and cached covers; Steam is only
    started when a game is launched. When started by the launcher, it is closed
    5 s after the game ends (`close_steam_after_game`), unless another Steam game
    is launched meanwhile; if it was already running, it stays open.
  - **Flatpak** & **`.desktop` entries**: detected automatically, without
    duplicates.
  - **Emulation (EmuDeck)**: Nintendo Switch ROMs (`~/Emulation/roms/switch/`)
    launched through Ryujinx when present (covers downloaded only once to
    `~/.local/share/switch-launcher/covers/switch/`). As long as this source
    lists games, the Flatpak and `.desktop` entries of Ryujinx (including
    EmuDeck's) are hidden from *Applications*; an entry added by hand stays.
- **Graphics** (*Settings › Performance & game profiles › Graphics*,
  Linux): the systems added to games, each with its options. **+** opens a help
  bubble on a row. Each system shows
  *Detected*, *Not installed* or *Not set up*, and the help says what to do.
  - **FSR 4**: replaces FSR 3.1 in Windows games launched with `umu-run`, with an
    on-screen indicator to check that it is active.
  - **MAKO** ([frame generation](https://github.com/eugeniosegala/MAKO), to be
    installed yourself): a **target** (60, 90, 120, 144 FPS or the screen's
    refresh rate) or a **multiplier** (×2, ×3, ×4), adjustable while playing.
  - MAKO covers the games in your folders, Windows applications added by hand
    (`.exe` / Wine / Proton, regardless of argument order) and
    emulators (choose Vulkan in the emulator). **Flatpak** applications too, once
    [MAKO's Flatpak extension](https://github.com/eugeniosegala/MAKO/blob/main/engine/docs/FLATPAK-GUIDE.md)
    is installed and *Flatpak applications too* is turned on; their permissions
    are not changed.
  - **Steam games**: *MAKO in Steam games* and *FSR 4 in Steam games* (off by
    default, better chosen game by game). The launcher then adds
    `steam-run <appid>` before `%command%` in the game's launch options, without
    touching yours. It writes it at launch if Steam is closed, after copying the
    file, and removes it at the next launch once the setting is off. FSR 4
    requires the game to use GE-Proton. Avoid in online games (anti-cheat).
  - `.desktop` entries are not affected.
  - In the global profile, **Y** adds an option to the **quick menu** (or
    removes it). In game, it is
    set there for that game only; from the home screen, for all of them.
- **Tile options (X)**: *Play*, *Game profile (performance & graphics)*, *Add to
  favourites*, *Technical details* (including fetched game metadata when
  available), *Remove from the list* (adds the id to `hidden_entries`) and
  *Close software* (if running). *Settings › Applications* lists **every**
  application in the launcher (manual entries as well as auto-detected Steam,
  Flatpak, emulation and local-folder games): each title can search covers
  online (*Search cover online*: Steam Store without an API key, plus
  SteamGridDB when `steamgriddb_api_key` is set in *Settings › Library*; **X**
  edits the query by title, Steam AppID `480490` / `steam:480490`, or
  `sgdb:<id>`), map directly via *Provider ID* to refresh metadata
  (`game_metadata.json`) and widescreen hero banner (`heroes/`), toggle
  favourite/hidden, or open its performance profile. On the home screen, manual
  entries omit the noisy *Local* label; when metadata is cached, the single-line
  title band shows `Genre · Year · ★ Score · Play time`, the dedicated lower
  band shows a readable two-line synopsis (zero overlap with the tiles), and a
  gently animated hero backdrop fades in when no custom wallpaper is set.

### Status bar & profile
- **Profile**: the home screen shows the avatar only. *Settings › Profile*
  holds the name (`user_name`, typed with the virtual keyboard), the avatar
  (colored initial or a picture chosen in *Settings › Profile › Choose a
  picture…*), and *Activity statistics* (total play time, played games count,
  top 5 most played and 5 most recently launched games from `play_time.json` and
  `history.json`).
- **Indicators**: bare white icons that follow the interface size: WireGuard
  tunnel, network (wired / Wi-Fi), Bluetooth, wireless controllers' batteries,
  machine battery, then the clock (24 h / 12 h / hidden) with the date under it.
  What is off or offline is not shown; only the figure of a low battery turns
  red. Touching these icons opens the quick menu. Each item is set in *Settings › Home*, under *Status bar and shortcuts*.
- **System information, updates & diagnostics**: *Settings › System › System
  information* shows, read-only, the machine, system, kernel, uptime, internal
  disk, external/removable storage volumes (microSD / USB, deduplicated on
  Bazzite/ostree, with automatic library and disk refresh when media are
  mounted or removed), resolution and IP address. *Settings › System › Software
  update* looks for a newer version on GitHub Releases, on the channel of the
  *Update channel* row (*Stable* or *Beta*), shows its notes (**↑/↓** scroll,
  **A** installs, **B** cancels), then restarts the launcher (asking
  confirmation first if a game is paused, like the *Desktop* button). A silent
  passive check, at most once every 24 h, shows a subtle accent badge on the
  dock *Settings* button and the *System* category. How it works and rolls
  back: §*Updates*. *Settings › System › Diagnostics & rescue* provides an
  in-app *Logs* viewer (`launcher.log`, filterable by level and domain),
  *System health* checks (InputPlumber, compositor, NetworkManager, UPower,
  `umu-run`, MAKO, memory cgroup, storage, plus a *Modules & capabilities*
  summary of detected features and backends; a running service shows *Active*),
  and controller-driven rescue actions (*Reset controller*, *Restart the Wi-Fi*,
  *Force stop Steam*, *Export config backup* / restore via `ConfigBackupService`).
  *Screen off*, *Auto sleep*, *Sleep timer* (countdown to sleep), *Smart dock
  mode*, *Charge limit*, *Low battery warning*, *Auto eco mode* (which also
  switches EPP to
  `power` when available) and *AC / Battery profile* live in
  *Settings › Power & display* (hidden automatically when none of those
  capabilities exist on the machine). The AC / Battery profile sets the TDP and
  refresh rate on mains power (25 W, 144 Hz); on battery they are **ceilings**
  (10 W, 60 Hz by default): a game set
  lower (or in *Eco* mode) keeps its own value. *Settings › Controllers* also lets you
  pick the *Virtual controller* target (`Xbox 360` or `DualSense` on
  InputPlumber without creating duplicate virtual devices; the choice is saved
  in `controller_profiles.json`, the only file the interface writes;
  `target_gamepad` in `config.toml` only gives the default while that file has
  none), configure *Gyro
  mode* (Native, Mouse or Right stick fallback; unsupported activation,
  invert-Y and stick-sensitivity controls are hidden automatically on
  InputPlumber 0.86.1 while keeping mouse sensitivity), keep displaying unmatched
  detachable L/R controller
  batteries, and per-game target/back-paddle overrides are stored in
  `controller_profiles.json` and applied/restored automatically per session.
  *Game configuration › Performance › Advanced* also exposes *CPU cores*
  (logical cores kept online); *CPU affinity* is automatically disabled on
  Steam games. Per-game profiles also support custom runner (`customRunner`) and
  environment variable (`customEnv`) overrides. Hardware performance
  reads/writes are serialized through a single
  re-entrant queue (`PerfProfileApplier`) so live edits, eco caps and restores
  do not race or flicker.
  Joystick ring LEDs show low-battery (red), Eco Max, and charging feedback
  when not set to *Off*, and rumble intensity also writes Linux `EV_FF` /
  `FF_GAIN` for compatible external controllers.

---

## Controls

| Input | Action |
|---|---|
| **← / →** (D-pad / stick) | Move along the row; when held, the direction repeats (400 ms then every 90 ms), in the launcher only |
| **↑ / ↓** | Go from the tiles to the dock (or change row in a folder) |
| **A** | Confirm / launch / resume the kept session |
| **B** | Back one level, to the element you came from / close a menu |
| **X** | *Options* menu of the tile (*Informations*, *Remove*, *Close*) |
| **Y** | Pin to / unpin from favorites (or show hidden folders in a file browser); in the Guide menu, the quick menu and during a startup: game profile |
| **L / R** or **+ / −** | Change section (on the home screen, **−** jumps straight into library search and cancelling an empty search returns to home; in the quick menu, **L/R** switch between *Controls* and *Performance* and **+ / −** open help; in *All software*, **L/R** filter, **+** cycles sort, **−** opens search; large step on the numeric values of *Settings*) |
| **Guide** | Open the Guide menu (can be configured and learned in *Settings › Controllers*) |
| **Legion L / Legion R** (`F1` on a keyboard) | Legion Go (InputPlumber): Guide / **Quick menu** |
| **Volume + / −** | ±5% of the system volume (`wpctl`), shown by a small indicator at the top left (same for brightness) |
| **Power button** (Legion Go game session) | Sleep, even during a game. Ignored for 5 s after a sleep, so that the press that wakes the console does not put it back to sleep. No long press: the ACPI button sends press and release together (the *Power* menu stays in the dock); held for ~4 s, the firmware cuts the power |
| **Touch / mouse** | 1st tap = select, 2nd tap = **A** on home tiles and destructive confirmations; 1 tap directly on quick menu toggle tiles, *Advanced*, and *Settings* sidebar categories; drag to scroll; the **A/B/X/Y/L/R** hints can be clicked |

A direction leads to the element drawn there, and the opposite one comes back to
it. A key without effect plays the end-of-list sound instead of staying silent.
Each category of *Settings* opens on the row you left it on, until you leave
*Settings*.

### Virtual keyboard

A panel at the bottom of the screen to type text with the controller (AZERTY when
the interface is in French, otherwise QWERTY; a symbol layer for command lines,
accented letters directly accessible). It takes every button while it is open
(except volume and the power button). It is used for the profile name, the
texts of an added application, and—from *Quick menu › Controls › Virtual
keyboard* in a Gamescope session—for typing directly into a running application
without pausing it (**+** / **OK** sends Enter and closes; **B** closes). Under
Gamescope, it also opens automatically when a text field in a GTK or Qt
application gains focus (routed through IBus via `GTK_IM_MODULE=ibus` /
`QT_IM_MODULE=ibus`, observed on `org.freedesktop.IBus.Panel`).

| Input | Action |
|---|---|
| **D-pad / stick** | Move over the keys (the row wraps around) |
| **A** | Press the key (Shift: once = the next letter, twice = locked) |
| **B** | Cancel: closes without changing anything |
| **X** | Delete before the cursor |
| **Y** | Space |
| **L / R** | Move the cursor in the text |
| **+** | Confirm (**OK**); refused if a required value is empty |
| **−** | Letters ↔ symbols |
| **Touch / mouse** | One tap presses the key |
| **Physical keyboard** | Typing goes into the text; **Backspace** / **Delete** erase, the arrows and **Home** / **End** move the cursor, **Enter** confirms, **Escape** cancels |

When held, the D-pad, **X**, **L** and **R** repeat. Opening the Guide menu or
leaving Settings closes the keyboard without confirming.

> 💡 **Tip**: if an application already uses the Guide button, configure a
> **combo** (e.g. View+Menu) or a **long press** in *Settings › Controllers*.

### Settings › Applications and game folders

| Input | Action |
|---|---|
| **A** on an application | Open its page |
| **B** on a sub-page | Go back to the list, on the same row |
| **L2 / R2** | Jump several rows, in the file browser too |
| **Y** on *Image* or *Working folder* | Remove the value |
| **A** on a game folder | Remove it (after confirmation) |
| **L / R** | Change category; no effect on a sub-page, which **B** leaves |

### Settings › Performance & game profiles › Graphics

| Input | Action |
|---|---|
| **A** | Toggle or adjust the option; on a system that is missing, open the help |
| **+** / **−** | Help bubble of the row (**B** closes it) |
| **Y** | Global profile: add the option to the quick menu, or remove it; game profile: reset the row |

### Changing a setting
- **Switch** (on/off): **A** toggles it right away.
- **Value with several choices** (profile picture, language, color, size, tile
  shape, screen off, folders, tile order and count, columns, clock, volume):
  **A** enters the row (or the block of colors, also walked with **↑ / ↓**),
  **← / →** change the value, **A** saves, **B** cancels.
  Lists stop at both ends. On numbers, **L / R** take a large step: ±10 (tiles,
  columns), ±25% (interface size, in steps of 5%), ±20% (volume, from 5 to 100%
  in steps of 5%).
- A value written by hand in `config.toml` that is not in the list is shown as
  *Custom* (or under its own name) and stays until another one is confirmed.

---

## Installation

> **Requirements**: the Flutter SDK **≥ 3.47.0** (Dart **≥ 3.9.0**) and a C++
> compiler are needed to build (see `pubspec.yaml`).

### Debian 12 + Sway (kiosk session)

1. **Install the system dependencies**:
   ```bash
   sudo apt install \
     sway swaybg swayidle xwayland dbus-user-session seatd foot git \
     clang cmake ninja-build pkg-config libwayland-dev wayland-protocols \
     libegl-dev libgles-dev libx11-dev libxrandr-dev libxi-dev libxkbcommon-dev \
     libssl-dev libcurl4-openssl-dev libexpat1-dev \
     libavahi-client-dev libavahi-common-dev \
     libavcodec59 libavutil57 libswresample4 libsdl2-2.0-0 \
     libva2 libva-drm2 libva-wayland2 libva-x11-2 vainfo \
     mesa-va-drivers intel-media-va-driver \
     libdrm2 libgbm1 libegl1 libgles2 libevdev2 libudev1 \
     libasound2 libpulse0 dkms linux-headers-$(uname -r) \
     grim wtype
   # Optional, to launch Windows games (.exe):
   sudo apt install wine
   ```
   For Intel hardware decoding:
   ```bash
   sudo usermod -aG render kiosk
   ```

2. **Build and deploy**:
   ```bash
   # All at once:
   ./deploy/install.sh all

   # Or step by step:
   ./deploy/install.sh build         # build_embedder.dart --mode=release
   ./deploy/install.sh binary        # installs for the kiosk user (sudo -u)
   sudo ./deploy/install.sh system   # autologin, xpadneo, udev, polkit
   ./deploy/install.sh user          # Sway config, systemd service, config.toml
   ```
   The build downloads the Flutter *release* engine and checks its SHA-256
   (`tool/flutter_engine_pins.json`). The launcher is installed in
   `~/.local/lib/switch-launcher-embedder` of the `kiosk` user (`KIOSK_USER`),
   so that it can update itself. `config.toml` is only written when there is
   none. The former `/opt/switch_launcher` is no longer used and can be deleted
   by hand.

   Without cloning the repository: extract a release archive and run
   `bash install.sh --session sway` as `kiosk` (the `system` step still needs
   the clone).

3. **Xbox One controller (Bluetooth)**: install `xpadneo` (`xone` for the 2.4 GHz
   dongle):
   ```bash
   git clone https://github.com/atar-axis/xpadneo && cd xpadneo && sudo ./install.sh
   ```
   Add `deploy/getty/bash_profile.snippet` to `~/.bash_profile` to start Sway
   automatically on `tty1` (if it still runs `dbus-run-session sway`, replace
   that with `sway`). The Sway config starts `switch-launcher.service`, the only
   thing that launches the launcher: do not `systemctl enable` it.

### Bazzite / Legion Go (gamescope)

Nothing is installed system-wide: everything lives in the home folder. The full
procedure (remote build, copying the bundle, restoring) is in
[`docs/legion_go_runbook.md`](docs/legion_go_runbook.md).

From a release, on the console (Desktop mode):

```bash
mkdir switch-launcher && tar -xzf switch-launcher-linux-x86_64.tar.gz -C switch-launcher
bash switch-launcher/install.sh --session bazzite   # --battery: Legion batteries (sudo)
steamosctl switch-to-game-mode                      # opens the launcher
```

**Wi-Fi that dies until a reboot** (optional, sudo):
`bash switch-launcher/install.sh --integration-only --wifi-recovery`, or
`./deploy/install.sh bazzite-wifi` from a clone. When a lost connection is not
back after 10 s, the launcher has the Wi-Fi driver reloaded, once per loss;
*Restart the Wi-Fi* (*Settings › System*) does it by hand. It installs a root
service that only reloads the driver of the PCI Wi-Fi card, and a polkit rule
that lets your user start that service alone.

**Fan RPM on Legion Go (`83E1`)** (optional, sudo): the `lenovo_wmi_other`
kernel module hides the fan by default when the `capdata_fan` WMI table is
absent. Enabling `expose_all_fans=1` exposes `fan1_input` under `hwmon`, which
the launcher picks up automatically in the *Performance* tab:

```bash
echo 'options lenovo_wmi_other expose_all_fans=1' \
  | sudo tee /etc/modprobe.d/lenovo-fan.conf
sudo modprobe -r lenovo_wmi_other
sudo modprobe lenovo_wmi_other expose_all_fans=1
```

From a clone: `./deploy/install.sh bazzite` (after `build`), and
`./deploy/install.sh bazzite-remove` restores the original game mode.

Bazzite requirements: SDDM autologin on `gamescope-session-ogui-steam.desktop`,
`game` startup mode (`steamosctl set-default-login-mode game`) and Steam signed in
once from the Desktop.

---

### Updates

```
~/.local/lib/switch-launcher-embedder/
  start-embedder.sh   supervisor, written by install.sh only
  versions/<id>/      one complete bundle per version
  current, previous   links to the active version and the one before
```

An update checks the archive's SHA-256 and the signature of the
release, installs it **beside** the running version, then switches `current`.
Only the current and previous versions are kept.

The new bundle must confirm its boot (15 s after the first frame on screen).
Otherwise the supervisor goes back to `previous`: after two failed exits, or at
once if nothing is confirmed within 60 s (black screen, hang). The rejected
version no longer lights the badge, but can still be installed by hand. Under
gamescope, three failed boots with no way back fall back to KDE Desktop.

**Installation older than this layout**: it cannot update itself (*Software
update* says so). Run a release's `install.sh` once; after an update made by
the old launcher it is already in the folder:
`~/.local/lib/switch-launcher-embedder/install.sh --session bazzite`, then
restart the session.

---

## Configuration (`config.toml`)

The file `~/.config/switch-launcher/config.toml` is created at first launch. Full
commented example: [`config/config.example.toml`](config/config.example.toml).

```toml
[settings]
accent        = "#38BDF8"
guide_binding = "GAMEPAD_BTN_MODE" # or "combo:0x13a+0x13b", "long:0x13c@600"
app_workspace = 2

[[menu]]
name = "Media"
[[menu.entry]]
id           = "retroarch"
title        = "RetroArch"
icon         = "icons/retroarch.png" # relative to the config folder
exec         = "retroarch"
profile      = "pausable"            # pausable | realtime | background
guide_action = "pause_menu"          # pause_menu | open_menu | background | disconnect | close
```

### Changing the config live

The launcher watches `config.toml`: a change made outside the launcher (editor,
`sed -i` over SSH, another tool) is reloaded 300 ms after the last write, without
a restart, and a *Configuration reloaded* toast confirms it. Reloading follows the
same path as a change made in *Settings*: the tiles, their `exec`/`args` and the
settings follow at once; the compositor and the input devices opened at startup
are not recreated. A file that can no longer be read (invalid TOML) does not
replace the current config: a *Configuration not reloaded* error toast appears and
the log gives the details. The launcher's own saves trigger nothing.

If the file is already invalid at startup, the launcher starts with the default
settings and an *Invalid configuration, defaults used* toast; your own tiles come
back as soon as the file is fixed, without a restart. If a setting is saved in the
meantime, the invalid file is first copied to `config.toml.invalid`.

```bash
# From another machine: change the accent color of the target
ssh <target> "sed -i 's/^accent *=.*/accent = \"#FF4081\"/' ~/.config/switch-launcher/config.toml"
ssh <target> "grep 'config reloaded' ~/.local/state/switch-launcher/launcher.log"
```

### Main keys (`[settings]`)

| Key | Default | Effect |
|---|---|---|
| `background` / `wallpaper_dim` / `wallpaper_blur` | — / `0.0` / `0.0` | Custom wallpaper path, scrim opacity (`0.0`–`0.8`) and Gaussian blur sigma (`0.0`–`24.0`); dim and blur are omitted when `0.0` |
| `accent` | `"#38BDF8"` | Accent / focus color (presets in *Settings › Appearance*: Cyan Bazzite, Steam Blue, Emerald, Amber, Coral, Violet) |
| `ui_scale` | `1.0` | Global scale (`0.75` to `1.5`) |
| `animations` | `true` | Interface micro-animations (*Settings › Appearance › Interface animations*); `false`: everything is instant |
| `screen_off_minutes` | `2` | Turns the screen off when idle at the home screen, in a gamescope game session: `0` (never), `2`, `5`, `10`, `15` or `30`; any other value is brought to the nearest one |
| `auto_sleep_minutes` | `15` | Suspend (`s2idle`) delay after screen-off on battery: `0` (never), `15` or `30` (*Settings › Power & display › Auto sleep*) |
| `led_mode` | `"off"` | Joystick ring LED mode on supported hardware (`"off"`, `"accent"`, `"white"`) (*Settings › Controllers › Joystick LEDs*) |
| `ac_battery_profile_enabled` | `true` | *AC / Battery profile* |
| `ac_tdp_watts` / `ac_refresh_rate` | `25` / `144` | Power and refresh rate on mains |
| `battery_tdp_watts` / `battery_refresh_rate` | `10` / `60` | Ceilings on battery |
| `battery_eco_enabled` / `battery_eco_threshold_percent` | `true` / `30` | *Auto eco mode* and its threshold |
| `battery_eco_tdp_watts` / `battery_eco_fps_limit` | `8` / `30` | Eco mode ceilings |
| `battery_eco_brightness_percent` | `50` | Highest brightness in eco mode (`20` to `100`, `100`: unchanged) |
| `panel_saving_level` | `0` | Panel backlight saving on battery (`0` to `4`); `0`: the launcher leaves the panel alone |
| `rumble_intensity` | `"high"` | Built-in controller vibration intensity on supported hardware (`"off"`, `"low"`, `"medium"`, `"high"`) (*Settings › Controllers › Vibration*) |
| `home_order` | `"recent"` | Tile order: `"recent"` or `"config"` |
| `home_row_limit` | `12` | Tiles before *All software* (`6` to `100`) |
| `grid_columns` | `5` | Least grid columns of an open folder and of *All software* (`3` to `10`, *Settings › Home › Grid columns*) |
| `folder_sources` | `[]` | Enabled folders (`steam`, `emulation`, `pcGames`, `applications`, `mine`) |
| `game_folders` | `[]` | Folders scanned for PC games |
| `exe_runner` | `""` | `.exe` runner on Linux: empty = automatic (`umu-run` if in `PATH`, else `wine`), or manual override (e.g. `"wine"`, `"umu-run"`) |
| `quick_pins` | `["mako_output"]` | Graphics options added to the quick menu, in order (`fsr4`, `fsr4_indicator`, `fsr4_steam`, `mako`, `mako_output`, `mako_quality`, `mako_overlay`, `mako_steam`, `mako_flatpak`) |
| `source_steam` / `source_flatpak` / `source_emulation` | `true` | Enables or hides each source |
| `source_desktop` | `false` | Includes the system's `.desktop` launchers |
| `close_steam_after_game` | `true` | When a Steam game ends, closes the client (`steam -shutdown`, after 5 s) if the launcher had started it (*Settings › Library › Close Steam after exiting a game*) |
| `hidden_entries` / `favorite_entries` | `[]` | Hidden tiles (**X** menu) / pinned tiles (**Y** button) |
| `user_name` / `avatar` | `"Kiosk"` / absent | Displayed name, and `"#RRGGBB"` color or picture path |
| `sound_effects` / `sound_volume` / `sound_device` | `true` / — / `"default"` | Synthesized sounds, volume (`0.0`–`1.0`), ALSA output |
| `show_clock` / `clock_format` / `show_date` | `true` / `"24h"` / `false` | Clock and date of the status bar |
| `show_network` / `show_battery` / `show_controller_battery` | `true` | Network and battery indicators |
| `update_channel` | `"stable"` | Update channel: `stable` or `beta` (prereleases included) |
| `show_desktop_button` | `true` | *Desktop* button on Bazzite |

`[settings.enhancements]` keeps the choices of the *Graphics* tab of the global profile; a missing or
unknown key takes the default:

| Key | Default | Values |
|---|---|---|
| `fsr4` / `fsr4_indicator` / `fsr4_steam` | `"off"` | `"on"`, `"off"` (the former `fsr4_upgrade = true` is carried over) |
| `mako` / `mako_overlay` / `mako_steam` / `mako_flatpak` | `"off"` | `"on"`, `"off"` |
| `mako_output` | `"x2"` | `"off"`, `"screen"`, `"60"`, `"90"`, `"120"`, `"144"`, `"x2"`, `"x3"`, `"x4"` |
| `mako_quality` | `"balanced"` | `"quality"`, `"balanced"`, `"performance"`, `"extra-performance"` |

Applications added from *Settings › Applications* are saved as `[[menu.entry]]`
without an implicit shell (separate `exec` and `args`).

---

## Quick troubleshooting

### Logs and Sway inspection (SSH)
```bash
export SWAYSOCK=$(ls /run/user/$(id -u kiosk)/sway-ipc.*.sock | head -1)
journalctl --user -u switch-launcher -f   # launcher logs
swaymsg reload                            # reloads Sway
swaymsg -t get_tree                       # checks windows and workspaces
```

### Launcher log (`launcher.log`)

Each line: `2026-12-21T10:15:03.042 INFO  [lifecycle] "steam:620" starting -> running`
(timestamp to the millisecond, level, domain, message; error and stack on the
following lines, indented). Two destinations: **stderr** (hence `journalctl`) and
**`$XDG_STATE_HOME/switch-launcher/launcher.log`**
(`~/.local/state/switch-launcher/launcher.log` by default), rotated at 1 MiB: the
old content goes to `launcher.log.1`.

```bash
tail -f ~/.local/state/switch-launcher/launcher.log
# frames over budget, per screen (how to read them: docs/legion_go_runbook.md)
grep '\[frames\]' ~/.local/state/switch-launcher/launcher.log | tail -20
grep -E "\[(lifecycle|process|gamescope)\]" ~/.local/state/switch-launcher/launcher.log | tail -50
```

Domains: `app`, `lifecycle`, `process`, `gamescope`, `sway`, `input`, `guide`,
`quickmenu`, `perf`, `catalog`, `config`, `settings`, `audio`, `power`, `network`,
`battery`.

Level set by `SWITCH_LAUNCHER_LOG` = `debug` | `info` | `warning` | `error`
(default: `info` in release). `debug` adds Sway commands, focus changes and
network/battery state changes; it never logs every frame or every poll. For a
trial on the console, add `-E SWITCH_LAUNCHER_LOG=debug` to `systemd-run` (see
[`docs/legion_go_runbook.md`](docs/legion_go_runbook.md)).

### Controller dead under gamescope after a hard stop (Legion Go)
After a `kill -9` or a gamescope stop, InputPlumber may stay in interception mode.
Give control back to Steam:
```bash
busctl --system set-property org.shadowblip.InputPlumber \
  /org/shadowblip/InputPlumber/CompositeDevice0 \
  org.shadowblip.Input.CompositeDevice InterceptMode u 1
```

### Common problems

| Symptom | What to check |
|---|---|
| Controller lost after an InputPlumber restart | The launcher picks it up again by itself within a few seconds; otherwise restart the session (`steamosctl switch-to-game-mode`) |
| "Input devices cannot be read" at startup (without InputPlumber) | Your user is not in the `input` group: `sudo usermod -aG input <user>`, then log in again. With InputPlumber, the refused nodes are the ones it hides: no message |
| Guide button not detected | Permissions on `/dev/input/event*` (`input` group or udev rule) and the binding learned in *Settings › Controllers* |
| The screen does not turn off when idle (game session) | The *Screen off* row only appears with `XDG_CURRENT_DESKTOP=gamescope` in the launcher's environment; otherwise, check `launcher.log` (`screen:`) and run `gamescopectl drm_sleep_internal_screen 1` / `0` by hand |
| The *Charge limit* row is missing or refuses to change | `upower -d` must show `charge-threshold-supported: yes`; the current state is in brackets in `/sys/class/power_supply/BAT*/charge_types` (`Long_Life` = limited). Otherwise, check `launcher.log` (`charge limit`) |
| Launcher does not start under Sway | `systemctl --user status switch-launcher.service` and `journalctl --user -u switch-launcher`; the Sway config must come from `deploy/sway/config` |
| Launcher misplaced under Sway | `swaymsg -t get_tree` must show `app_id: fl_launcher`, which `deploy/sway/config` expects: start the launcher with `--backend wayland` (under X11 the window has a class instead) |
| Blurry text | `swaymsg -t get_outputs`: keep `scale 1` in Sway and use *Interface size* |
| Launcher screen or empty window while the game is running (gamescope) | `DISPLAY=:0 xprop -root GAMESCOPE_FOCUSED_WINDOW` then `xprop -id <game window> STEAM_GAME`: the game window must carry the base layer's appid. The launcher sets it on every window opened by the application's process group (an AppImage frontend that starts the real game); see [`docs/legion_go_runbook.md`](docs/legion_go_runbook.md) §5 |
| Linux game / `.exe` that does not start | `+x` bit, partition not mounted `noexec`, dependencies (`ldd`), or `exe_runner` present in the service's `PATH`. With `umu-run`, the first start may download GE-Proton: the window is awaited for 3 minutes |
| *Graphics* says "Not installed" or "Not set up" | FSR 4: `umu-run` in the launcher's `PATH`, with `exe_runner` left empty (Automatic) or set to `"umu-run"` ("Not set up": another runner is forced). MAKO: `mako-launch` in `~/.local/bin` or the `PATH`. Flatpak: `flatpak list --runtime` must show `…VulkanLayer.makorender` |
| Greyed-out option in the quick menu | It has no effect on this game; the reason is written below it (setting off for Steam, Flatpak extension missing or of another version than the runtime…) |
| MAKO has no effect | Was *Load MAKO in games* on **before** the game started? Show *MAKO readings*, then look at `~/.local/state/switch-launcher/mako/mako.toml` and `enhancements in` in `launcher.log` |
| "Steam is open: close it, then start the game again" | Steam rewrites its options when it closes: the first write waits for it to be closed (`steam -shutdown`). After that, settings change even with Steam open |
| "Steam did not keep the launch option" | The option was replaced (Steam sync, another tool): check *Properties › Launch Options* of the game, then `launch options` in `launcher.log` |
| A Steam game no longer starts after removing the launcher | Remove `…/switch-launcher/steam-run <appid>` from its launch options. Copies of Steam's file (the last 5): `~/.local/state/switch-launcher/steam/copies/` |
| Missing game or cover | Folder in `game_folders`, depth ≤ 6, picture named `cover`/`poster`/`boxart`/`folder`/the game's name/`icon` (PNG/JPEG/WebP), then *Scan folders again* |
| *Software update* asks to run `install.sh` | Flat installation, or started outside `versions/<id>/`: see §*Updates* |
| The previous version came back after an update | Automatic rollback: `journalctl --user -b \| grep start-embedder`, rejected version in `~/.local/state/switch-launcher/update_rolled_back` |
| Power menu has no effect | Polkit rule `/etc/polkit-1/rules.d/50-switch-launcher.rules` installed by `./deploy/install.sh system` |
| Controller battery missing | A driver exposing `/sys/class/power_supply/*` with the `Device` scope (e.g. `xpadneo` over Bluetooth) |
| *Wi-Fi networks* or *WireGuard* shows "Unavailable" | NetworkManager must run and manage the adapter: `nmcli device` must not list it as `unmanaged` |
| Connecting to a network or importing a tunnel is refused | The session needs NetworkManager's rights: `nmcli general permissions` (`settings.modify`, `network-control`), and `NetworkManager` in `launcher.log` |
| The Wi-Fi drops or stutters in the middle of a game, on a network with several access points or bands | *Settings › Connections › Wi-Fi networks*, **A** on the network in use, *Band*, *5 GHz*, then *Stay on this access point*: the band alone is not enough if the network has several access points on it |
| No network answers until a reboot, or *Restart the Wi-Fi* says its service is missing | `install.sh --integration-only --wifi-recovery` (§*Bazzite / Legion Go*), then `journalctl -u switch-launcher-wifi-reset` |
| The phone does not open the import page | Phone and console on the same network (no guest Wi-Fi, no client isolation, mobile data off). With a firewall, incoming TCP on ports 32768–60999 must be allowed from the local network: `firewall-cmd --list-all` |
| Network / battery icon stuck | Falls back to polling (5 s network, 15 s controllers) when netlink events are unavailable |

---

## Development & tests

```bash
export PATH="$HOME/flutter/bin:$PATH"

dart run tool/check.dart                        # format + analyze + package, app and C++ tests (cached + bundled)
dart run tool/check.dart --changed              # incremental: only packages, native & tests affected since origin/main
flutter test --update-goldens test/screenshot_test.dart  # UI previews in test/goldens/
dart run tool/rebuild_bench/run.dart            # widgets rebuilt per action (headless Sway)
dart run tool/play_sounds.dart                  # listen to the synthesized sounds (--wav <folder>)
dart run tool/release.dart --dry-run            # rehearse a release (nothing is published)
```

### Publishing a release

```bash
dart run tool/release.dart                 # auto: feat → minor; fix, perf, refactor → patch
dart run tool/release.dart patch           # or minor, or beta (prerelease)
dart run tool/release.dart major --confirm-major=1.0.0
dart run tool/release.dart --resume v1.2.3 # finish an interrupted release
```

Everything runs on this machine, on a clean `main`, with `gh` signed in: the
version is deduced from the conventional commits, `pubspec.yaml`, `kAppVersion`
and `CHANGELOG.md` are written, then `tool/check.dart`, the release build, the
archive and a trial installation of it. Only then come the `chore(release)`
commit, the tag, the atomic push and the GitHub release. A failure before the
commit restores the files. `--dry-run` stops before the commit. Version rules:
[`AGENTS.md`](AGENTS.md) § *Versions et releases*.

**Signature**: every release is signed, and a launcher refuses an update that is
not. Give the tool the private key:

```bash
export SWITCH_LAUNCHER_SIGNING_KEY=~/.ssh/switch_launcher_release  # or --signing-key
```

The private key never leaves this machine: keep a backup. Its public half is
`kReleaseSigningPublicKey`
(`lib/src/features/update/models/release_signing.dart`). If the key is lost,
create another one (`ssh-keygen -t ed25519 -f <file> -C release@switch-launcher`),
replace the constant, then reinstall each machine once with `install.sh`: the
launchers in place refuse the new key.

The C++ tests of `native/daemon` and `native/embedder` (without the Flutter
engine) are built into `build/check/`. They are skipped, and the summary says so,
on Windows or without cmake, ninja or a C++ compiler. A missing development
library fails the step, and CMake names it.

A pre-push hook can run `tool/check.dart --changed` before each push and refuse
the push when it fails. It is opt-in, per clone:

```bash
git config core.hooksPath tool/hooks            # git push --no-verify skips it once
```

> ⚠️ **Windows**: never enable real `AF_UNIX` sockets in the tests (`afunix.sys`
> kernel bug on Windows 11 24H2). The safeguards in
> `test/support/no_unix_sockets.dart` and `tool/check.dart` check this.

---

## Documentation

These documents are in French.

| Document | Content |
|---|---|
| [`AGENTS.md`](AGENTS.md) | Commands, portability conventions (`*Port`), goldens workflow |
| [`docs/guide-developpeur.md`](docs/guide-developpeur.md) | **Entry point for developers**: architecture, state, rebuild rules, recipes, pitfalls, tests |
| [`docs/regles-de-gestion.md`](docs/regles-de-gestion.md) | Numbered functional rules (`RG-…`), with the related code and tests |
| [`docs/ui-architecture.md`](docs/ui-architecture.md) | Screen organization, theme system (`context.style`) and logging (`shared/logging/`) |
| [`docs/monorepo.md`](docs/monorepo.md) | Split of the `packages/launcher_*` packages (input, system, `launcher_ui`) |
| [`docs/guide-window.md`](docs/guide-window.md) | Native embedder, Guide window and input isolation |
| [`docs/legion_go_runbook.md`](docs/legion_go_runbook.md) | Deployment, testing and restoring on Legion Go / Bazzite |
| [`docs/legion_go_tests.md`](docs/legion_go_tests.md) | Real-device tests to run on the Legion Go (checkboxes, power and memory readings) |
| [`docs/audit-performance.md`](docs/audit-performance.md) | Performance audit notes |
| [`TODO.md`](TODO.md) · [`BUGS.md`](BUGS.md) | Product tracking (what remains to do) and known bugs |
| [`docs/archive/`](docs/archive/README.md) | Finished plans and backlogs, no longer maintained |

---

*Inspirations: Nintendo Switch (ergonomics), Pegasus (visual polish), Flex Launcher
(simple configuration). No proprietary Nintendo asset.*
