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
  l'écran.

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

### Réglages du gyroscope sans effet

- **Symptôme** : *Activation gyroscope* et *Inverser axe Y* ne changent rien, ni
  *Sensibilité gyroscope* avec le mode *Stick droit*. Le gyroscope est actif en
  permanence.
- **Cause** : le schéma `DeviceProfile` v1 d'InputPlumber 0.86.1 n'a ni
  condition d'activation, ni inversion, ni vitesse de stick, et refuse les clés
  inconnues ; `inputplumber_profile.dart` ne les écrit donc pas, alors que les
  trois réglages restent proposés.
- **À décider** : retirer ces lignes de l'interface, ou obtenir l'effet
  autrement.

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

## Legion Go, partie de Recompia du 22/12/2026 (build `15f8634`)

### Menu rapide lent par-dessus un jeu

- **Symptôme** : 15 à 30 images/s menu ouvert, à 60 Hz. Raster p95 de 37 à
  92 ms, build de 2 à 5 ms le plus souvent. Même menu depuis l'accueil :
  raster p95 9,8 ms.
  Menu Guide, jeu gelé : 19 ms.
- **Cause principale** (lue dans le moteur Flutter du serveur de build, pas
  profilée) : sous X11, donc dans gamescope, `fl_view_renderer.cc` ne partage
  pas la texture avec GTK. `fl_compositor_opengl.cc` relit chaque image par
  `glReadPixels`, puis GTK la renvoie au GPU : 16 Mo par vue en 2560×1600. La
  lecture attend que le GPU ait fini, d'où un coût qui grimpe avec le jeu.
- **Corrigé avec la surimpression Wayland** (`docs/guide-window.md`), active sur
  la Legion Go mais pas par défaut (`SWITCH_LAUNCHER_WAYLAND_OVERLAY=1`). Sur
  Nightjar à 10 W : menu rapide, raster p95 2,8 ms et 1 image sur 93 hors
  budget ; menu Guide, 1 sur 119. Pas encore mesuré sur Recompia à 15 W.
- **Reste** :
  1. sans cette option, la relecture coûte toujours 26 ms par image (37 images/s
     sur Nightjar), même avec l'accueil caché non dessiné (`CoveredMainView`) et
     le contour fixe (`FocusPulseOff`) ;
  2. la fenêtre principale reste en X11 : l'accueil, et les menus ouverts depuis
     l'accueil, passent encore par la relecture (raster p95 25 à 40 ms relevé
     le 22/12/2026).

## Pistes d'amélioration et garde-fous (retour d'expérience du 24/12/2026)

Contexte : après débranchement des manettes, plus aucun input n'arrivait dans
l'UI malgré `InterceptMode = 2` et des signaux `InputEvent` valides sur
`dbus0`. Cause racine : `ShellController.build()` faisait `ref.watch` sur des
providers d'effets de bord (`ledSyncProvider`, `rumbleSyncProvider`,
`dockSyncProvider`, `controllerProfileSyncProvider`) ; dès que l'un d'eux se
réévaluait (~150 ms après le boot), Riverpod 3 appelait `onDispose()` sur
`ShellController` et annulait les 12 abonnements d'entrées sans relancer
`build()` (`_ShellHost` ne surveillant que `shellControllerProvider.notifier`).
Corrigé par passage en `ref.listen(..., (_, __) {})` dans `shell_controller.dart`
et abonnement `DBusSignalStream` stable sur `pathNamespace` dans
`dbus_inputplumber_source.dart`.

Points traités (à déployer / valider sur la cible) :

1. **Fait — `SyncProvider` sortis de `ShellController`** : `ledSyncProvider`,
   `rumbleSyncProvider`, `dockSyncProvider` et `controllerProfileSyncProvider`
   sont désormais montés directement dans `_ShellHost` (`lib/main.dart`).
   `ShellController` ne dépend plus d'aucun effet de bord matériel.
2. **Fait — test de non-régression Riverpod** :
   `test/shell_controller_input_test.dart` vérifie que l'invalidation des
   `SyncProvider` ne détache pas les abonnements d'entrées de `ShellController`
   et qu'aucun `ref.watch(...SyncProvider)` ne réapparaît dans
   `shell_controller.dart`.
3. **Fait — `start-embedder.sh` inclus dans le bundle** :
   `tool/build_embedder.dart` copie désormais
   `deploy/bazzite/start-embedder.sh` dans le bundle généré (exécutable), pour
   qu'un `mv` du dossier `~/.local/lib/switch-launcher-embedder` ne le supprime
   plus et ne fasse pas basculer SDDM vers KDE.
4. **Fait — erreurs d'entrée typées** : `InputService.onError` porte un
   `InputError` ; l'errno est traduit une seule fois, à la couche evdev. Un
   périphérique disparu (`ENOENT`, `ENXIO`, `ENODEV`) est journalisé en `fine`.
   Un accès refusé l'est aussi quand InputPlumber est présent (il masque les
   nœuds qu'il gère) ; sinon il est en `warning`, avec un seul message par
   session qui cite le groupe `input`. Le reste est en `warning` et affiché.
   À valider sur la cible : ce message sur une session Sway hors du groupe
   `input`.

Reste à surveiller sur la cible :

5. **Changement de mode USB `61eb` ↔ `61ed` et `CompositeDevice1` (`DP-3`)** :
   le moniteur HDMI/DP expose un périphérique CEC créant `CompositeDevice1`.
   À surveiller pour confirmer que le filtre `pathNamespace` de
   `DBusInputPlumberSource` ignore toujours proprement `dbus1`.

