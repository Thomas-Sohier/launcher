# Workspace Flutter et packages d'entrée

Le dépôt utilise les [Pub workspaces](https://dart.dev/tools/pub/workspaces), disponibles depuis Dart 3.6. Une seule résolution de dépendances et un seul `pubspec.lock` à la racine couvrent l'application et les six packages Dart locaux (`launcher_moonlight_native`, en C, est hors workspace). Les versions déclarées dans les dépendances sont résolues vers les membres du workspace, sans `dependency_overrides` ni outil de bootstrap supplémentaire.

L'application reste à la racine : `flutter run`, les runners natifs, les assets et les scripts de déploiement gardent leurs chemins. Les packages extraits sont en Dart pur et ne dépendent ni de Flutter ni de Riverpod.

```text
./                              switch_launcher, application Flutter
packages/
  launcher_input/               contrats, valeurs, bindings et backend manuel
  launcher_linux_ffi/           evdev, poll, signaux POSIX, netlink et lecture ALSA
  launcher_input_linux/         découverte Linux, isolate, LinuxInputService
  launcher_input_windows/       backend XInput Windows, WindowsInputService
  launcher_moonlight/           contrats (MoonlightPort), modèles, helper et config Moonlight
  launcher_moonlight_linux/     backend Moonlight Embedded (CLI + helper natif)
  launcher_moonlight_native/    helper C GPLv3 (libgamestream), hors workspace Pub
tool/check.dart                 format, analyse et tests du workspace
```

## Responsabilités et dépendances

```mermaid
flowchart TD
  App[Application Flutter et providers Riverpod] --> Core[launcher_input]
  App --> Linux[launcher_input_linux]
  App --> Windows[launcher_input_windows]
  App --> Native[launcher_linux_ffi : posix_signals, alsa, netlink]
  Linux --> Core
  Windows --> Core
  Linux --> Native
  Native --> Core
  App --> Moonlight[launcher_moonlight]
  App --> MoonlightLinux[launcher_moonlight_linux]
  MoonlightLinux --> Moonlight
```

- **`launcher_input`** : `InputService`, `NavKey`, `NavEvent`, `InputDeviceInfo`, `InputEvent`, codes, bindings, détecteur et apprentissage. Aucune bibliothèque native, aucun accès disque et aucune dépendance au launcher. Les codes numériques conservent la convention evdev existante pour préserver les configurations TOML ; un autre backend doit traduire ses codes vers cette convention. `ManualInputService` permet d'injecter des événements, sans simuler une détection de matériel.
- **`launcher_linux_ffi`** : seuls fichiers important `dart:ffi` et `package:ffi`. `EvdevDevice` possède ses descripteurs et buffers ; `EvdevPoller` possède le buffer de poll multiplexé. L'API publique ne transmet aucun pointeur. Les événements retournés sont les valeurs Dart du package de contrats. `posix_signals.dart` fournit les signaux au service de lancement, indépendamment du backend d'entrée. `alsa.dart` (`AlsaPlayback`) ouvre un PCM libasound en lecture S16 bloquante pour les effets sonores ; l'application ne l'atteint que par `LinuxSoundOutput` (`features/audio/application/linux_sound_output.dart`), l'implémentation Linux du contrat `SoundOutputPort`, qui traduit `AlsaException` en `SoundOutputException`. `netlink.dart` ouvre les sockets `NETLINK_ROUTE` (groupes liens + routes IPv4/IPv6) et `NETLINK_KOBJECT_UEVENT` (uevents noyau, émetteur vérifié = noyau) ; `NetlinkSocket` est la primitive bloquante, `KernelEvents.networkChanges()` / `deviceChanges(subsystem)` des `Stream<void>` (« relis l'état ») lus sur un isolate qui dort dans `poll()` sans délai et qu'un `eventfd` réveille à l'annulation. Le package regroupe tout le FFI Linux, pas seulement l'entrée : evdev sert `launcher_input_linux`, les signaux le cycle de vie, ALSA l'audio, netlink la barre d'état. Le fusionner dans `launcher_input_linux` ferait dépendre le lancement de processus et l'audio du backend d'entrée. Les bibliothèques natives sont chargées lors des appels, pas à l'import. L'ABI evdev actuelle exige Linux 64 bits.
- **`launcher_input_linux`** : implémente `InputService`, découvre `/dev/input` et `/sys`, orchestre l'isolate et traduit les événements en navigation. Le protocole entre isolates et la découverte restent privés sous `lib/src`. Le polling bloquant reste sur l'isolate de travail ; sans périphérique, un délai empêche une boucle consommant un cœur CPU. À la fermeture, le service laisse le worker libérer ses ressources avant un arrêt forcé de secours.
- **`launcher_moonlight`** : contrats et valeurs Moonlight, Dart pur. `moonlight_models.dart` fixe le vocabulaire du contrat — `MoonlightApplication`, `MoonlightArtwork` (octets, pas de chemin), `MoonlightException` — pour qu'aucun détail de la couche technique ne fuite vers le catalogue ou Settings. `MoonlightPort` décrit les intentions du client (version, découverte, applications, jaquettes, appairage, argv de stream) et `MoonlightLaunch` la paire exécutable/arguments à lancer. `MoonlightClient`, `MoonlightHelperClient`, `MoonlightCommand`, `MoonlightConfig`/`MoonlightRepository` sont les briques techniques réutilisables par une implémentation ; `UnsupportedMoonlightBackend` est le repli explicite. Aucun import Flutter ni Riverpod.
- **`launcher_moonlight_linux`** : implémente `MoonlightPort` pour Linux en composant le CLI Moonlight Embedded (`~/.local/bin/moonlight` ou `PATH`) et le helper natif `libexec/launcher-moonlight-helper` (frontière JSON validée). C'est aussi le seul endroit qui traduit : fichiers temporaires du helper → `MoonlightArtwork` en octets, `MoonlightHelperException` → `MoonlightException`. Un client Qt/Windows ou un backend GameStream en process serait un paquet frère, sans changement dans l'application.
- **`launcher_moonlight_native`** : pas un package Dart, mais le helper `launcher-moonlight-helper` (C, GPLv3, isolé dans son propre processus) qui expose `libgamestream` de Moonlight Embedded v2.7.1 par un contrat JSON versionné (`include/gamestream_abi.h`). Il est compilé par `linux/CMakeLists.txt` (`add_subdirectory`) et installé dans `bundle/libexec` ; `launcher_moonlight_linux` le pilote. Construction et mise à jour : `packages/launcher_moonlight_native/README.md`.
- **`launcher_input_windows`** : implémente `InputService` avec XInput, charge la DLL Windows à la demande, sonde les quatre slots XInput et traduit boutons/stick vers les mêmes codes et flux. Le backend reste indépendant de Flutter et Riverpod.
- **Application** : décide des backends dans des providers dédiés — `inputServiceProvider`, `powerPortProvider`, `moonlightPortProvider`, `soundOutputPortProvider`, `networkPortProvider`, `controllerBatteryPortProvider` — et de leur durée de vie. Le shell ne connaît que `InputService`. Linux utilise `LinuxInputService`, Windows `WindowsInputService`, et les autres plateformes `ManualInputService` ; côté Moonlight, Linux prend `EmbeddedMoonlightBackend` et les autres plateformes `UnsupportedMoonlightBackend`. Le catalogue et les Paramètres dépendent des contrats, jamais d'un paquet de plateforme. Sway et le lancement d'applications restent spécifiques à Linux.
- **Sortie audio** : reste dans l'application (`features/audio/application/`), sur le même modèle que Power : contrat `SoundOutputPort` (flux mono S16 bloquant, ouvert sur l'isolate audio — l'implémentation doit donc être envoyable à un isolate), `linux_sound_output.dart` → ALSA, repli `UnsupportedSoundOutput` (sons muets, raison journalisée). `platformSoundOutput()` dans `audio_providers.dart` est le seul point de sélection ; `main()` l'appelle avant le `ProviderScope` pour ouvrir la sortie pendant le reste du démarrage.
- **Barre d'état (réseau, batteries des manettes)** : restent dans l'application, sur le même modèle : contrats `NetworkPort` (`features/network/application/`) et `ControllerBatteryPort` (`features/controllers/application/`), qui ne parlent que de `NetworkStatus` et `ControllerBattery` ; implémentations Linux en lecture seule de `/proc` et `/sys` (`linux_network.dart`, `linux_controller_battery.dart`, racine injectable pour les tests), replis `UnsupportedNetwork`/`UnsupportedControllerBattery` (icône absente). Les contrats exposent un flux d'états (`watch()`) : événements ou sondage est un détail de chaque implémentation. Sous Linux, `watchState` (`shared/async/state_watch.dart`) relit après chaque rafale de `KernelEvents` (netlink, `launcher_linux_ffi`), sonde toutes les 30 s seulement en Wi-Fi ou avec une batterie affichée, et retombe sur un sondage 5 s / 15 s si netlink échoue. Sélection unique dans `network_providers.dart` et `controller_battery_providers.dart`, qui suivent le flux tant que la barre est affichée. `ControllerBattery.inputNode` (le nœud `event*` du périphérique HID) permet à `controllerBatteriesByDeviceProvider` de rattacher chaque batterie à son `InputDeviceInfo` — repli sur le nom —, ce qui alimente la pastille de la page *Manettes* et celle du pied de page d'accueil.
- **Actions système (Power)** : restent dans l'application (`features/power/application/`), pas dans un package — ce sont de simples appels de processus. `power_port.dart` définit le contrat `PowerPort` (et la base `CommandPower` : argv fixe, injection du runner, refus remonté en `PowerExecutionException`), puis un fichier par plateforme (`linux_power.dart` → `systemctl`, `windows_power.dart` → `shutdown.exe`/`powrprof`, `macos_power.dart` → `pmset`/`osascript`). `powerPortProvider` est le seul point de sélection ; le repli est `UnsupportedPower`. Si le contrat grossissait ou demandait du natif, il deviendrait `packages/launcher_power` sur le modèle des packages d'entrée.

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
tests Dart de chaque package et les tests Flutter de l'application. Les
comparaisons de captures sont opt-in (`--goldens`) car elles dépendent du rendu
de la machine ; aucun golden n'est régénéré automatiquement. Les commandes
Flutter habituelles restent disponibles. `flutter test` à la racine ne remplace
pas les tests des packages, désormais rangés dans leurs propres dossiers.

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
