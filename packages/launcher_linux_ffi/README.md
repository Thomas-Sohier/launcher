# launcher_linux_ffi

Accès evdev et signaux POSIX sous Linux. Importer `evdev.dart` ou `posix_signals.dart` selon le besoin. Les pointeurs natifs restent internes ; fermer chaque device et poller après usage. Les appels de poll sont bloquants et appartiennent à un isolate de travail.

ABI evdev : Linux 64 bits. Les appels natifs sont rejetés hors Linux, mais les imports et les tests de contrat fonctionnent sous Windows.

Tests : `dart test`. Voir [l'architecture du workspace](../../docs/monorepo.md).
