# launcher_linux_ffi

Accès evdev, signaux POSIX, notifications netlink et lecture audio ALSA sous Linux. Importer `evdev.dart`, `posix_signals.dart`, `netlink.dart` ou `alsa.dart` selon le besoin. Les pointeurs natifs restent internes ; fermer chaque device, poller et flux audio après usage. Les appels de poll et `AlsaPlayback.write` sont bloquants et appartiennent à un isolate de travail.

`AlsaPlayback` ouvre un PCM (`default` par défaut) en S16_LE entrelacé via `libasound.so.2`, avec la latence demandée ; les underruns sont récupérés automatiquement. Un échec d'ouverture lève `AlsaException` avec le message de `snd_strerror`.

`NetlinkSocket` s'abonne aux liens et routes (`NetlinkChannel.route`) ou aux uevents du noyau (`NetlinkChannel.uevent`) ; seuls les messages émis par le noyau sont gardés, un débordement du tampon est signalé (`overflowed`). `KernelEvents.networkChanges()` et `KernelEvents.deviceChanges('power_supply')` en font des `Stream<void>` : un événement par rafale (ou débordement), lu sur un isolate qui dort dans `poll()` sans délai et qu'un `eventfd` réveille à l'annulation. Un socket inutilisable fait échouer le flux avec `NetlinkException` (`UnsupportedError` hors Linux). `KernelUevent.parse` lit un datagramme `ACTION@DEVPATH` + `CLÉ=VALEUR`.

ABI evdev : Linux 64 bits. Les appels natifs sont rejetés hors Linux, mais les imports et les tests de contrat fonctionnent sous Windows.

Tests : `dart test`. Voir [l'architecture du workspace](../../docs/monorepo.md).
