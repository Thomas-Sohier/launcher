# Bugs connus

Bugs constatés et non corrigés. Une entrée corrigée sort d'ici et passe dans
le commit qui la corrige, avec son entrée dans `TODO.md` si elle y figure.

## Legion Go, session de jeu dédiée

### Le launcher plante au démarrage d'un jeu Steam

- **Symptôme** (21/12/2026, 10:23:07) : en lançant un jeu Steam, le launcher
  meurt et toute la session de jeu redémarre (Steam tué avec elle). Journal :
  `runtime_entry.cc: 5315: error: Cannot invoke native callback from a
  different isolate.`
- **Cause** : `linux_x11_session.dart` installe un gestionnaire d'erreurs Xlib
  avec `Pointer.fromFunction` depuis l'isolate principal. `XSetErrorHandler`
  est global au processus : quand une requête de l'isolate d'événements X11
  provoque une erreur (fenêtre de Steam déjà détruite, `BadWindow`), Xlib
  appelle ce rappel depuis l'autre isolate et la VM Dart abandonne. Point déjà
  listé « à valider » dans `TODO.md` (gamescope, plan C1).
- **Piste** : un rappel appelable depuis n'importe quel thread
  (`NativeCallable.listener`, Xlib ignore la valeur de retour), ou une
  fonction native sans Dart comme gestionnaire.

### Le launcher consomme ~57 % d'un cœur au repos

- **Symptôme** : à l'accueil, sans rien toucher, `top` donne 55–60 % de CPU
  (d'un cœur) au launcher ; le reste du système est à 95 % au repos.
- **Cause probable** : la pulsation infinie du cadre de focus (`FocusFrame`)
  redessine l'écran à chaque image (jusqu'à 144 Hz sur la Legion Go). Coût en
  batterie.
- **Piste** : arrêter la pulsation après quelques secondes sans entrée, ou la
  ralentir à 30 images/s ; mesurer avant/après.

### Mesure de référence (21/12/2026, 10:24, accueil, aucun jeu)

Session dédiée, `free -m` et `top` :

- mémoire : 2 989 Mo utilisés sur 15 151 Mo, 12 162 Mo disponibles ;
- launcher : ~200 Mo résidents, 55–60 % d'un cœur ;
- gamescope ~65 Mo, ses deux Xwayland ~85 et ~75 Mo, mangoapp ~75 Mo ;
- KDE, OpenGamepadUI et Steam ne tournent pas ;
- système : 95 % du CPU au repos.

Le gain par rapport à la session Steam d'origine n'est pas chiffré : la
session d'origine n'a pas été mesurée avant le remplacement. Pour le chiffrer,
retirer le temps d'une mesure le fichier de session (`install.sh
bazzite-remove`, puis `steamosctl switch-to-game-mode`), mesurer de la même
façon, puis le remettre.

## Legion Go, launcher dans un gamescope imbriqué en mode Bureau (KDE)

Constatés le 21/12/2026, lancement décrit dans `docs/legion_go_runbook.md` §4.

### Un jeu Steam s'ouvre sur KDE, pas dans le launcher

- **Symptôme** : quand on lance un jeu Steam depuis le launcher, sa fenêtre
  apparaît sur le bureau KDE, derrière le launcher. Elle n'est pas en plein
  écran. Le launcher Flutter garde le focus et reste devant.
- **Cause** : en mode Bureau, Bazzite démarre Steam automatiquement sur KDE
  (`bazzite-steam -silent`). L'URL `steam://` du launcher est transmise à cette
  instance, qui ouvre le jeu sur l'affichage de KDE et non sur le Xwayland du
  gamescope imbriqué (`:2`). gamescope ne voit donc jamais la fenêtre :
  `GamescopeCompositor.findWindow` ne la trouve pas et ne peut ni lui donner
  le focus ni la mettre en avant.
- **Piste** : Steam doit tourner *dans* le gamescope du launcher. Dans la
  session dédiée (vague D du plan), aucun Steam ne tourne avant le launcher,
  qui le démarre à la demande dans son gamescope : le problème n'existe pas.
  Pour un lancement depuis le Bureau, il faudrait fermer le Steam de KDE et
  le relancer dans le gamescope imbriqué (`-gamepadui`), ou refuser de lancer
  un jeu Steam avec un message tant qu'un Steam tourne hors du gamescope.

### Avertissement « appid clash » de gamescope

- **Symptôme** : `xwm: appid clash was 4194307 now 2130706432` dans le journal
  de gamescope au démarrage du launcher.
- **Cause probable** : gamescope avait déjà attribué un appid à la fenêtre du
  launcher (son id de fenêtre, 4194307), puis `showLauncher` y écrit
  `STEAM_GAME = 0x7F000000`. Sans effet visible jusqu'ici : le launcher
  s'affiche et a le focus. À confirmer dans la session dédiée.

### L'écran éteint ne se rallume pas à la manette

- **Symptôme** : si KDE a déjà éteint l'écran, appuyer sur la manette ne le
  rallume pas. Le launcher continue de tourner, on entend ses sons.
- **Cause** : le launcher empêche bien la mise en veille (`ScreenIdlePort`),
  mais cette inhibition ne rallume pas un écran déjà éteint, et KDE ne voit
  pas la manette (InputPlumber en mode 2).
- **Contournement** : `kscreen-doctor --dpms on` (runbook §5), ou toucher
  l'écran. Voir aussi l'entrée « Veille dans la session gamescope dédiée » de
  `TODO.md`.
