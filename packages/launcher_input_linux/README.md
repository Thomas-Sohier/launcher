# launcher_input_linux

Backend Linux de `InputService`. L'API publique expose `LinuxInputService` ; la découverte et le protocole d'isolate sont des détails internes. Dépend de `launcher_input` et de `launcher_linux_ffi`, jamais de Flutter ni de Riverpod.

Créer une instance, appeler `start(bindings)` une fois, écouter les flux puis appeler `dispose()`. Le service possède son isolate ; l'isolate possède ses devices et son poller, et dort tant que rien ne se passe. `onInput` ne reçoit les événements bruts que s'il est écouté.

Tests : `dart test`. La lecture du gamepad et le hotplug doivent être validés sur la cible Linux.

Voir [l'architecture du workspace](../../docs/monorepo.md).
