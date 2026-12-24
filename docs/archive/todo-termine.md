# Décisions tirées de `TODO.md`

Points faits, retirés de `TODO.md` le 24 décembre 2026. Seules les décisions et
leurs raisons sont gardées ici. Le détail est dans git.

## Architecture (revue d'octobre 2026) : écarté après examen

- Fusionner `launcher_linux_ffi` dans `launcher_input_linux` : le FFI sert aussi
  le cycle de vie et l'audio.
- Supprimer les `*_container.dart` : ils portent les `select` fins et laissent
  les écrans purs testables.
- Remplacer le routage des touches par le focus Flutter : la manette passe par
  evdev, et le Guide vit dans une seconde `FlutterView`.

## Comportements voulus

- Un second **A** pendant un démarrage est ignoré (journal seulement).
- Les sons sont absents sous Windows, par choix. Un backend serait un
  `windows_sound_output.dart` plus une branche dans `platformSoundOutput()`.
- Steam n'est fermé après une partie (5 s après) que si le launcher a démarré
  le client.
- Sous InputPlumber, `SetInterceptActivation` remplace l'activation précédente.
  Le launcher ne pose que le Guide.

## Essais déjà écartés

- Veille sous KDE : `SimulateUserActivity` est ignoré par KDE Wayland, d'où
  l'inhibition `org.freedesktop.ScreenSaver` (`ScreenIdlePort`).

## Mesures de référence

- Réveils au repos (Sway sans écran, build release, evdev, 20 s) : 39,8 par
  seconde avant le passage aux événements du noyau, 0,1 après.
