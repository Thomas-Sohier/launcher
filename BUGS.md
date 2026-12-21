# Bugs connus

Bugs constatés et non corrigés. Une entrée corrigée sort d'ici et passe dans
le commit qui la corrige, avec son entrée dans `TODO.md` si elle y figure.

## Legion Go, session de jeu dédiée

### Mesure de référence (21/12/2026, 10:24, accueil, aucun jeu)

Session dédiée, `free -m` et `top` :

- mémoire : 2 989 Mo utilisés sur 15 151 Mo, 12 162 Mo disponibles ;
- launcher : ~200 Mo résidents, 55–60 % d'un cœur (avant la pulsation bornée) ;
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
