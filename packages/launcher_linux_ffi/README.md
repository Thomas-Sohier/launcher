# launcher_linux_ffi

Accès evdev, signaux POSIX et lecture audio ALSA sous Linux. Importer `evdev.dart`, `posix_signals.dart` ou `alsa.dart` selon le besoin. Les pointeurs natifs restent internes ; fermer chaque device, poller et flux audio après usage. Les appels de poll et `AlsaPlayback.write` sont bloquants et appartiennent à un isolate de travail.

`AlsaPlayback` ouvre un PCM (`default` par défaut) en S16_LE entrelacé via `libasound.so.2`, avec la latence demandée ; les underruns sont récupérés automatiquement. Un échec d'ouverture lève `AlsaException` avec le message de `snd_strerror`.

ABI evdev : Linux 64 bits. Les appels natifs sont rejetés hors Linux, mais les imports et les tests de contrat fonctionnent sous Windows.

Tests : `dart test`. Voir [l'architecture du workspace](../../docs/monorepo.md).
