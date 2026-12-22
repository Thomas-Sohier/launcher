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

## Legion Go, InputPlumber 0.86.1

### 13 % d'un cœur en continu, manette au repos

- **Symptôme** : `inputplumber` prend 13 à 14 % d'un cœur sans aucun appui
  (mesuré le 22/12/2026). Deux threads, identifiés comme ceux de
  l'accéléromètre et du gyroscope de l'écran, font environ 55 % de son temps
  CPU depuis le démarrage.
- **Cause** (lue dans le code, cohérente avec les mesures) : InputPlumber
  demande 200 Hz à ces capteurs, le noyau n'accorde que 12,5 Hz, mais la boucle
  garde le rythme demandé et force une lecture à chaque tour : ~380 réveils par
  seconde et par thread. Ces mouvements sont en plus filtrés par défaut quand
  le module `hid_lenovo_go` est chargé, ce qui est le cas.
- **Contournement en place** (installé par Thomas le 22/12/2026) : copie de
  `/usr/share/inputplumber/devices/50-legion_go.yaml` dans
  `/etc/inputplumber/devices.d/` (même nom, prioritaire) avec
  `sample_rate: 12.5` dans les deux blocs `imu`. Mesuré après : 5,8 % d'un cœur
  au lieu de 13 à 14 %. La copie est à refaire si Bazzite met à jour le fichier
  d'origine. Le défaut est dans InputPlumber, pas encore signalé.

### Manette perdue dans le launcher quand InputPlumber redémarre

- **Symptôme** : après `systemctl restart inputplumber`, launcher ouvert, son
  réglage n'est pas remis : `InterceptMode` à 0 et manette virtuelle
  `xbox-elite` au lieu de `xb360` (relevé le 22/12/2026, trois minutes après).
- **Cause** : `InputPlumberInputService` ne pose `SetTargetDevices` et le mode
  d'interception qu'à son démarrage et ne suit pas le retour du service.
- **Contournement** : relancer la session (`steamosctl switch-to-game-mode`).

### Couper le pavé tactile par `FilteredEvents` : noms à corriger

La propriété `FilteredEvents` de `CompositeDevice0` s'écrit sans `sudo`, mais
elle remplace tout le filtre, et deux des noms annoncés par `FilterableEvents`
sont refusés tels quels : écrire `Touchpad:RightPad:Motion` au lieu de
`Touchpad:RightPad:Touch:Motion` (même règle pour `Button:Press`). Une entrée
invalide peut aussi être refusée en silence (code de retour 0, erreur seulement
dans le journal d'InputPlumber) : toujours relire la propriété après écriture.

## Legion Go, relevé des journaux du 22/12/2026

### Réveil tout seul pendant la veille, cause inconnue

- **Constat de Thomas** : le 21/12/2026, la console endormie s'est rallumée
  seule ; il l'a éteinte à la main, sans exclure un appui involontaire. D'où les
  démarrages complets de 19:28:57 et 22:26:43 après les veilles de 19:24:08 et
  20:49:33. Le journal de la seconde s'arrête sur `PM: suspend entry (s2idle)` :
  l'extinction forcée a pu perdre les lignes du réveil.
- **À faire si cela recommence** : ne pas l'éteindre, et lire tout de suite
  `/sys/power/pm_wakeup_irq`, `/sys/class/wakeup/*/` et `journalctl -k -b`.
- **À essayer** : une veille de 15 min sur batterie, console posée, puis relire
  `/sys/power/suspend_stats/{last_hw_sleep,total_hw_sleep}` (0 après une veille
  de 25 s, trop courte pour conclure).
