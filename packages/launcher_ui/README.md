# launcher_ui

Thème, rôle « motion » et widgets de présentation du launcher. Les widgets
reçoivent des textes déjà traduits, des chemins déjà résolus et des valeurs
simples : ni Riverpod, ni traductions, ni configuration.

L'application monte un `LauncherUiScope` (thème, taille d'interface) ; chaque
écran monte ensuite un `LauncherStyleScope` et les widgets lisent
`context.style`. `context.motion` donne les durées et les courbes
d'animation, nulles quand `MediaQuery.disableAnimations` est vrai.

Le clavier virtuel tient en trois pièces : `TextKeyboardModel` (état pur,
testé sans widget), `KeyboardLayout` (AZERTY, QWERTY, symboles) et
`VirtualKeyboard` (panneau, champ et curseur, rappels manette).

API : `package:launcher_ui/launcher_ui.dart`.

Tests : `flutter test` depuis ce dossier après `flutter pub get` à la racine.

Voir [l'architecture de l'interface](../../docs/ui-architecture.md) et
[celle du workspace](../../docs/monorepo.md).
