# Workspace Flutter et packages

Le dépôt utilise les [Pub workspaces](https://dart.dev/tools/pub/workspaces), disponibles depuis Dart 3.6. Une seule résolution de dépendances et un seul `pubspec.lock` à la racine couvrent l'application et les packages Dart locaux. Les versions déclarées dans les dépendances sont résolues vers les membres du workspace, sans `dependency_overrides` ni outil de bootstrap supplémentaire.

L'application reste à la racine : le code natif, les assets et les scripts de déploiement gardent leurs chemins. Les packages système sont en Dart pur ; `launcher_ui`, la présentation, est un package Flutter. Aucun ne dépend de Riverpod ni de l'application.

```text
./                              switch_launcher, application Flutter
native/
  embedder/                     l'exécutable du launcher : C++20, EGL, Wayland et X11 (switch_launcher_embedder)
  daemon/                       mini-OSD SHM natif (switch-launcherd) et helper batterie Legion Go, C++20
packages/
  launcher_input/               contrats, valeurs, bindings et backend manuel
  launcher_linux_ffi/           evdev, attente d'événements, signaux POSIX, netlink, petits fichiers et lecture ALSA
  launcher_input_linux/         découverte Linux, isolate, LinuxInputService, EvdevPassiveKeySource
  launcher_input_windows/       backend XInput Windows, WindowsInputService
  launcher_gamescope/              contrat X11Session et FFI libX11 (pilotage de gamescope)
  launcher_input_inputplumber/  backend InputPlumber (D-Bus), InputPlumberInputService
  launcher_daemon_client/       client IPC Dart pur du mini-OSD switch-launcherd (framing u32+JSON, transport injectable)
  launcher_system_core/         primitives système Dart pur (CommandRunner, ProgramProbe, SysfsFs, DBusHub, watchState)
  launcher_audio/               audio Dart pur (PipeWireCli, AudioRoutePort, SoundOutputPort ALSA, SoundSynth/SoundMixer)
  launcher_bluetooth/           Bluetooth Dart pur (BluetoothPort, LinuxBluetooth, BluezSource)
  launcher_network/             réseau Dart pur (NetworkPort, WifiPort, WifiRecoveryPort, WireGuardPort, ConnectivityPort, PhoneImportPort)
  launcher_hardware/            matériel Linux Dart pur (batterie, charge, ventilateur, EPP, LED, rumble, moniteur, topologie CPU, puissance APU, fréquences CPU/GPU, rétroéclairage)
  launcher_ui/                  thème, motion et widgets de présentation (Flutter)
tool/check.dart                 format, analyse et tests du workspace et de native/
```

## Responsabilités et dépendances

```mermaid
flowchart TD
  App[Application Flutter et providers Riverpod] --> Core[launcher_input]
  App --> Linux[launcher_input_linux]
  App --> Windows[launcher_input_windows]
  App --> Gamescope[launcher_gamescope]
  App --> Plumber[launcher_input_inputplumber]
  App --> DaemonClient[launcher_daemon_client]
  App --> SystemCore[launcher_system_core]
  App --> Audio[launcher_audio]
  App --> Bluetooth[launcher_bluetooth]
  App --> Network[launcher_network]
  App --> Hardware[launcher_hardware]
  App --> Ui[launcher_ui]
  Ui --> Core
  Plumber --> Core
  App --> Native[launcher_linux_ffi : posix_signals, process_exit, small_file, alsa, netlink]
  Gamescope --> Native
  Audio --> SystemCore
  Audio --> Native
  Bluetooth --> SystemCore
  Network --> SystemCore
  Network --> Native
  Hardware --> SystemCore
  Hardware --> Native
  Hardware --> Linux
  Linux --> Core
  Windows --> Core
  Linux --> Native
  Native --> Core
```

- **`launcher_input`** : `InputService`, `PassiveKeySource`, `NavKey`, `NavEvent`, `InputDeviceInfo`, `InputEvent`, codes, bindings, détecteur et apprentissage. Aucune bibliothèque native, aucun accès disque et aucune dépendance au launcher. Les codes numériques conservent la convention evdev existante pour préserver les configurations TOML ; un autre backend doit traduire ses codes vers cette convention. `ManualInputService` permet d'injecter des événements, sans simuler une détection de matériel.
- **`launcher_linux_ffi`** : seuls fichiers important `dart:ffi` et `package:ffi`. `EvdevDevice` possède ses descripteurs et buffers, et peut demander au noyau de ne livrer que certaines touches (`listenOnlyToKeys`, `EVIOCSMASK`). `fd_wait.dart` est la façon commune de dormir : `FdPoller` (`poll()` sur plusieurs descripteurs, sans délai), `WakeSignal` (`eventfd` qui réveille l'isolate pour une commande ou l'arrêt) et `DirectoryWatch` (inotify). `process_exit.dart` (`ProcessExits`) annonce la fin d'un processus par `pidfd`. L'API publique ne transmet aucun pointeur. Les événements retournés sont les valeurs Dart du package de contrats. `posix_signals.dart` fournit les signaux au service de lancement, indépendamment du backend d'entrée. `alsa.dart` (`AlsaPlayback`) ouvre un PCM libasound en lecture S16 bloquante pour les effets sonores ; l'application ne l'atteint que par `LinuxSoundOutput` (`launcher_audio`), l'implémentation Linux du contrat `SoundOutputPort`, qui traduit `AlsaException` en `SoundOutputException`. `netlink.dart` ouvre les sockets `NETLINK_ROUTE` (groupes liens + routes IPv4/IPv6) et `NETLINK_KOBJECT_UEVENT` (uevents noyau, émetteur vérifié = noyau) ; `NetlinkSocket` est la primitive bloquante, `KernelEvents.networkChanges()` / `deviceChanges(subsystem)` des `Stream<void>` (« relis l'état ») lus sur un isolate qui dort dans `poll()` sans délai et qu'un `eventfd` réveille à l'annulation. Le package regroupe tout le FFI Linux, pas seulement l'entrée : evdev sert `launcher_input_linux`, les signaux le cycle de vie, ALSA l'audio, netlink la barre d'état et le Smart dock (uevents `drm`). Le fusionner dans `launcher_input_linux` ferait dépendre le lancement de processus et l'audio du backend d'entrée. Les bibliothèques natives sont chargées lors des appels, pas à l'import. L'ABI evdev actuelle exige Linux 64 bits.
- **`launcher_input_inputplumber`** : implémente `InputService` par les signaux `org.shadowblip.Input.DBusDevice.InputEvent` d'InputPlumber (actions `ui_*` → `NavKey`, `ui_guide` → Guide, `ui_quick` → `NavKey.quickMenu`) et réalise l'isolation par `InterceptMode` (`always` quand le launcher a la main ou pendant une isolation, `pass` + `SetInterceptActivation` pendant une application), en rétablissant le mode initial à la fermeture. La frontière D-Bus est `InputPlumberSource` (injectée ; `DBusInputPlumberSource`, comme `DBusInputPlumberFilterSource`, crée un client D-Bus et n'est jamais instanciée par un test). `InputPlumberFilterSource` lit et écrit le filtre d'événements par source, pour les tuiles *Pavé tactile* et *Gyroscope*. Implémente aussi `InputForegroundAware`, que `AppController` notifie. Pose au démarrage les périphériques virtuels `xb360`, `keyboard`, `mouse` (`SetTargetDevices`) : la manette `deck-uhid` laissée par OpenGamepadUI n'est lisible par aucune appli sans le client Steam. Suit aussi `InputPlumberSource.link` (nom D-Bus, `InterfacesAdded` / `InterfacesRemoved` de la manette composite ; `SourceDevicePaths` seulement si elle était perdue) : à la coupure, les directions tenues sont relâchées ; au retour, après 1 s, il relit les chemins D-Bus, repose les cibles (seulement si elles diffèrent : `SetTargetDevices` recrée les manettes) et le mode correspondant à l'état courant, puis vérifie après 1, 2, 4 et 8 s (quatre écritures au plus, ensuite une erreur à l'écran et attente du prochain signal). Aucun sondage. Reçoit en option une `PassiveKeySource` : volume transmis toujours, `NavKey.quickMenu` (Guide de la manette virtuelle) seulement en mode `pass` hors isolation.
- **`launcher_daemon_client`** : client IPC Dart pur du mini-OSD `switch-launcherd` (`docs/daemon-ipc.md`) : commandes `hello` et `showOsd`, framing `uint32` big-endian + JSON UTF-8, multiplexage par `id`, sans reconnexion automatique. Le transport (`DaemonTransport`) est injecté : aucun vrai socket Unix n'est ouvert dans les tests (`MemoryDaemonTransport`). `UnixSocketDaemonTransport` refuse `AF_UNIX` sous Windows.
- **`launcher_system_core`** : primitives système Dart pur partagées par les packages métier : `CommandRunner`, `ProgramProbe`, `SysfsFs`, `DBusHub`, `ModuleAvailability`, `watchState`, `LatestWins`, `dbus_values`, `value_collections` et `ConnectionLink`.
- **`launcher_audio`** : backend audio Dart pur : `PipeWireCli`, `AudioRoutePort` / `LinuxAudioRoute`, `SoundOutputPort` / `LinuxSoundOutput` (sur `launcher_linux_ffi`), `SoundSynth`, `SoundMixer` et `SoundEffect`.
- **`launcher_bluetooth`** : backend Bluetooth Dart pur (BlueZ D-Bus) : `BluetoothPort` / `LinuxBluetooth`, `BluezSource`, `BluetoothDevice` et `BluetoothState`.
- **`launcher_network`** : backend réseau Dart pur (NetworkManager D-Bus, `rfkill`, netlink) : `NetworkPort` / `LinuxNetwork`, `WifiPort` / `LinuxWifi`, `WifiRecoveryPort` / `LinuxWifiRecovery`, `WireGuardPort` / `LinuxWireGuard`, `ConnectivityPort` / `LinuxConnectivity`, `PhoneImportPort` / `HttpPhoneImport` et `NetworkManagerSource`.
- **`launcher_hardware`** : backends matériels Linux Dart pur : `FanControlPort` / `LinuxFanControl`, `EppPort` / `LinuxEpp`, `LedPort` / `LinuxLed`, `RumblePort` / `LinuxRumble` / `LinuxEvdevRumble`, `BatteryPort` / `LinuxBattery`, `ChargeLimitPort` / `LinuxChargeLimit`, `PanelSavingPort` / `LinuxPanelSaving`, `ControllerBatteryPort` / `LinuxControllerBattery`, `SystemMonitorPort` / `LinuxSystemMonitor`, `CpuTopologyPort` / `LinuxCpuTopology`, `StoragePort` / `LinuxStorage`, `ApuPowerPort` / `LinuxApuPower`, `CpuFreqPort` / `LinuxCpuFreq`, `GpuClockRangePort` / `LinuxGpuClockRange` et `BacklightReader`.
- **`launcher_ui`** : thème (`LauncherTheme`, `LauncherStyle`, `LauncherMotion`), `LauncherUiScope`, tactile et widgets de présentation, clavier virtuel compris (modèle pur `TextKeyboardModel` et ses dispositions), et QR code (`QrCode`, `QrCodeView`). Dépend de Flutter, `material_ui` et `launcher_input` (`NavKey`, pour le tactile). Ni Riverpod, ni traductions, ni configuration : textes, images (`ImageProvider`) et valeurs arrivent prêts ; les polices restent déclarées par l'application (voir `docs/ui-architecture.md` § Thème).
- **Journal** : `launcher_input_linux`, `launcher_input_windows` et `launcher_input_inputplumber` journalisent via `Logger('input')` de `package:logging` (dépendance directe) ; l'application branche les destinations (`lib/src/shared/logging/`, voir `docs/ui-architecture.md`). Les packages n'importent rien de l'application.
- **`launcher_input_linux`** : implémente `InputService`, découvre `/dev/input` et `/sys`, orchestre l'isolate et traduit les événements en navigation. Le protocole entre isolates et la découverte restent privés sous `lib/src`. L'isolate dort dans `poll()` sans délai : une manette, un changement dans `/dev/input` (`InputHotplug`), une commande du service (`WakeSignal`) ou l'échéance d'un appui long le réveille. À la fermeture, le service laisse le worker libérer ses ressources avant un arrêt forcé de secours. `EvdevPassiveKeySource` lit, sur son propre isolate et sans grab, les nœuds dont le nom correspond à une `PassiveKeyRule`, filtrés par le noyau aux seules touches de la règle (les sticks d'un jeu ne le réveillent pas), et émet des `NavEvent`.
- **`launcher_input_windows`** : implémente `InputService` avec XInput, charge la DLL Windows à la demande, sonde les quatre slots XInput et traduit boutons/stick vers les mêmes codes et flux. Le backend reste indépendant de Flutter et Riverpod.
- **Application** : décide des backends dans des providers dédiés — `inputServiceProvider`, `powerPortProvider`, `soundOutputPortProvider`, `networkPortProvider`, `controllerBatteryPortProvider` — et de leur durée de vie. Le shell ne connaît que `InputService`. Linux utilise `LinuxInputService`, Windows `WindowsInputService`, et les autres plateformes `ManualInputService` . Le catalogue et les Paramètres dépendent des contrats, jamais d'un paquet de plateforme. Sway et le lancement d'applications restent spécifiques à Linux.
- **Sortie audio** : portée par `packages/launcher_audio` sur le même modèle que Power : contrat `SoundOutputPort` (flux mono S16 bloquant, ouvert sur l'isolate audio — l'implémentation doit donc être envoyable à un isolate), `LinuxSoundOutput` → ALSA, repli `UnsupportedSoundOutput` (sons muets, raison journalisée). `platformSoundOutput()` dans `audio_providers.dart` est le seul point de sélection ; `main()` l'appelle avant le `ProviderScope` pour ouvrir la sortie pendant le reste du démarrage.
- **Barre d'état (réseau, batteries des manettes)** : contrats et implémentations Linux extraits dans `packages/launcher_network` (`NetworkPort`, `LinuxNetwork`) et `packages/launcher_hardware` (`ControllerBatteryPort`, `LinuxControllerBattery`), qui ne parlent que de `NetworkStatus` et `ControllerBattery` (lecture seule de `/proc` et `/sys`, racine injectable pour les tests), replis `UnsupportedNetwork` / `UnsupportedControllerBattery` (icône absente). Les contrats exposent un flux d'états (`watch()`) : événements ou sondage est un détail de chaque implémentation. Sous Linux, `watchState` (`launcher_system_core`) relit après chaque rafale de `KernelEvents` (netlink, `launcher_linux_ffi`), sonde toutes les 30 s seulement en Wi-Fi ou avec une batterie affichée, et retombe sur un sondage 5 s / 15 s si netlink échoue. Sélection unique dans `network_providers.dart` et `controller_battery_providers.dart`, qui suivent le flux tant que la barre est affichée et qu'aucune application n'occupe l'écran. `ControllerBattery.inputNode` (le nœud `event*` du périphérique HID) permet à `controllerBatteriesByDeviceProvider` de rattacher chaque batterie à son `InputDeviceInfo` — repli sur le nom —, ce qui alimente la pastille de la page *Manettes* et celle du pied de page d'accueil.
- **Actions système (Power)** : restent dans l'application (`features/power/application/`), pas dans un package — ce sont de simples appels de processus. `power_port.dart` définit le contrat `PowerPort`, `command_power.dart` la base `CommandPower` (argv fixe, injection du runner, refus remonté en `PowerExecutionException`), puis un fichier par plateforme (`linux_power.dart` → `systemctl`, `windows_power.dart` → `shutdown.exe`/`powrprof`, `macos_power.dart` → `pmset`/`osascript`). `powerPortProvider` est le seul point de sélection ; le repli est `UnsupportedPower`. Si le contrat grossissait ou demandait du natif, il deviendrait `packages/launcher_power` sur le modèle des packages d'entrée.

Les imports externes passent par les fichiers publics des packages, jamais par `package:.../src/...`. Garder l'état UI et les providers Riverpod dans l'application ; ajouter une implémentation du contrat pour un nouveau backend plutôt que des branches de plateforme dans les widgets.

## Développement et tests

Depuis la racine, avec Flutter et Dart dans le PATH :

```sh
flutter pub get
dart pub workspace list
dart run tool/check.dart
dart run tool/check.dart --goldens
```

La commande de contrôle vérifie le formatage (`dart format --output=none
--set-exit-if-changed`, sans jamais réécrire de fichier), lance l'analyse, les
tests de chaque package (`flutter test` pour `launcher_ui`, `dart test` pour les
autres) et les tests Flutter de l'application. Elle construit aussi
`native/daemon` et `native/embedder` (Ninja, Debug, sans moteur Flutter) dans
`build/check/` et lance leurs tests ctest ; ces deux étapes sont sautées sous
Windows ou sans cmake, ninja ou compilateur C++. Les
comparaisons de captures sont opt-in (`--goldens`) car elles dépendent du rendu
de la machine ; aucun golden n'est régénéré automatiquement. Les commandes
Flutter habituelles restent disponibles. `flutter test` à la racine ne remplace
pas les tests des packages, désormais rangés dans leurs propres dossiers.

Les règles d'analyse de la racine (`analysis_options.yaml`) valent pour tous les packages. `launcher_linux_ffi`, `launcher_gamescope` et `launcher_input_windows` ont leur propre fichier, qui l'inclut et lève seulement les règles de nommage C et de signatures bas niveau.

Pour tester uniquement les bindings, depuis `packages/launcher_input` : `dart test`. Cela fonctionne sous Windows sans runner Flutter ni libc Linux. Les tests FFI vérifient le rejet des appels natifs hors Linux ; les tests marqués Linux nécessitent la cible. Le hotplug, les axes, les permissions evdev et la fermeture effective des descripteurs restent à vérifier sur Linux avec matériel.

## Injection d'un backend

```dart
final input = ManualInputService();
final container = ProviderContainer(overrides: [
  inputServiceProvider.overrideWithValue(input),
]);
await input.start([Binding.defaultGuide]);
input.sendKey(NavKey.right);
input.sendBinding(Binding.defaultGuide);
// Dans un test qui utilise overrideWithValue, le test possède le service :
container.dispose();
await input.dispose();
```

Les abonnements de périphériques reçoivent le snapshot actuel avant les changements suivants : une UI montée après le démarrage ne perd plus la liste initiale broadcast. Les snapshots exposés par les backends ne sont pas modifiables par les consommateurs. Les modèles partagés suivent la même convention : champs `final`, listes/ensembles/maps encapsulés à la construction, égalité par valeur lorsque le snapshot traverse une frontière Riverpod. Les états runtime explicitement mutables (`AppInstance`) restent l'exception documentée. Un service est à démarrage unique ; créer une nouvelle instance après sa destruction.

- **`launcher_gamescope`** : contrat Dart pur `X11Session` (propriétés CARDINAL de la racine et d'une fenêtre, liste des fenêtres avec `_NET_WM_PID`, flux `X11Event` création/destruction/propriété) et son implémentation `LinuxX11Session` en FFI `libX11.so.6` (chargée à l'ouverture, Linux seulement ; ailleurs `X11Exception`). Une seule connexion X par serveur, détenue par un worker isolate dédié (`x11_worker.dart`) qui sert à la fois les requêtes (`listWindows`, `readCardinals`, `writeCardinals`, réveillé par `WakeSignal` / `eventfd` avec timeout configurable) et la lecture des événements (`XSelectInput` SubstructureNotify|PropertyChange sur la racine, PropertyChange sur chaque fenêtre) via `poll()` sans délai sur le descripteur de connexion (`FdPoller`). Aucun appel FFI Xlib bloquant ne s'exécute sur l'isolate UI. `open(watchEvents: false)` n'écoute aucun événement (`events` reste vide : à utiliser pour `LinuxDisplayPerf`). Après `close()` ou arrêt inopiné du worker, toute opération lève `X11Exception`. Fichiers : `xlib.dart` (liaisons), `x_connection.dart` (opérations et contrat interne `X11WorkerConnection`), `x11_worker.dart` (isolate), `linux_x11_session.dart` (contrat). Seul package hors `launcher_linux_ffi` à importer `dart:ffi` ; l'application ne le touche que par `X11Session` (`GamescopeCompositor`) et le provider de sélection. Les tests passent par un faux ; seul `test/live_x11_session_test.dart` parle à un vrai serveur, et uniquement si `X11_TEST_DISPLAY` le désigne.

### Vérifier contre un vrai Sway, sans écran

`tool/headless_sway.conf`, aussi utilisé par les bancs, démarre Sway et son Xwayland sans GPU ni moniteur. Le `XDG_RUNTIME_DIR` dédié l'isole de la session en cours :

```sh
mkdir -p -m 700 /tmp/sway-test
env -u DISPLAY -u WAYLAND_DISPLAY XDG_RUNTIME_DIR=/tmp/sway-test \
  WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
  sway -c "$PWD/tool/headless_sway.conf" &
# $DISPLAY du Xwayland : swaymsg exec 'sh -c "echo $DISPLAY > /tmp/sway-test/x"'
cd packages/launcher_gamescope
X11_TEST_DISPLAY=:0 dart test test/live_x11_session_test.dart
```
