# Fenêtre Guide et embedder natif

Le launcher a un seul exécutable : `switch_launcher_embedder`
(`native/embedder/`, C++20), avec une boucle `epoll` unique et deux backends de
surface. Il remplace le runner GTK, supprimé. Il héberge une vue principale
(`view 0`, l'accueil) et, sur demande, une seconde vue du même moteur Flutter
(`view 1`, le menu Guide, le menu rapide et les avis en jeu). Flutter 3.47 au
minimum : l'application utilise `runWidget`, `View` et `ViewCollection` pour
garder un moteur, un bootstrap, un contrôleur de cycle de vie et un lecteur
d'entrées uniques.

```bash
dart run tool/build_embedder.dart --mode=release
# bundle : build/embedder/release/bundle/switch_launcher_embedder
```

## Backends

`--backend auto|wayland|x11|gamescope` ; `auto` prend `gamescope` si
`GAMESCOPE_WAYLAND_DISPLAY` et `DISPLAY` sont définis, sinon `wayland`, sinon
`x11`.

| | Vue principale | Guide |
|---|---|---|
| `wayland` (Sway) | `xdg_toplevel` plein écran, `app_id` `fl_launcher` | surface `zwlr_layer_shell_v1` `switch-launcher-guide`, couche `overlay`, ancrée aux quatre bords, zone exclusive nulle, sur l'écran de la vue principale |
| `x11`, `gamescope` | fenêtre X11 sans bordure à la taille de l'écran primaire, classe `fl_launcher`, `_NET_WM_PID` | fenêtre X11 ARGB 32 bits de même taille ; propriété `STEAM_OVERLAY` (CARDINAL 32) = `0` à la création, `1` avant de l'afficher, `0` au masquage |

Le titre des fenêtres est « Switch Launcher ». Sway place le launcher par son
`app_id` (`assign [app_id="fl_launcher"]`, `deploy/sway/config`) ; le vérifier
sur la cible avec `swaymsg -t get_tree | grep app_id`.

Un avis (`showNotice`) ne prend pas le clavier. Sous Wayland sa région d'entrée
est vide : pointeur et tactile passent au travers. Sous X11 seul l'indice WM
`input` est retiré, la fenêtre garde sa région d'entrée.

Sans `wlr-layer-shell`, `create` répond `unsupported` et le menu reste dessiné
dans la fenêtre principale.

## Canal `switch_launcher/guide_window`

| Méthode | Effet |
|---|---|
| `create` | ajoute la seconde vue et rend son identifiant |
| `show` | affiche la fenêtre, avec le clavier |
| `showNotice` | affiche la fenêtre sans prendre les entrées (toast en jeu) |
| `hide` | la masque ; la vue et son identifiant sont gardés |

La fenêtre native reste un port de présentation : elle ne pilote ni le cycle de
vie ni la pause métier. `AppController` orchestre l'ordre isolation → pause
éventuelle → retour au launcher (`CompositorPort.showLauncher`, sauf si la
fenêtre se dessine au-dessus de l'application) → affichage, puis masque la
fenêtre avant le focus, la reprise et la libération. Si la fenêtre ne s'affiche
pas, le menu est dessiné dans la vue principale et le launcher passe devant.
Depuis l'accueil, le menu reste sur l'accueil (`AppInstance.inFront` dit lequel
est devant).

Flutter redessine toutes les vues à chaque image : `LauncherBinding` laisse de
côté la vue du Guide tant que sa fenêtre est masquée, et la vue principale
quand l'application est devant et le Guide par-dessus. Une vue vidée est
effacée en transparent par l'embedder : il ne reste rien d'un menu fermé
(`tool/overlay_bench` le vérifie dans un Sway sans écran, pas sous gamescope).

## Matrice de transition et d'input

| Surface | Locale pausable | Isolation attendue |
|---|---|---|
| Menu Guide | `SIGSTOP`, « Reprendre » | grab acquitté avant navigation |
| Retour à l’accueil | reste `paused`, première tuile « En pause » | grab conservé, session visible dans l’accueil |
| Paramètres depuis Guide | session inchangée | grab conservé ; retour au menu Guide |
| Quitter | fermeture locale | libération après neutralisation |
| A sur la tuile de la session | reprend la session existante | ne lance pas de nouvelle application |
| A sur une autre tuile | *Fermer le logiciel ?* (Annuler par défaut) | fermeture complète, puis lancement de la nouvelle application |

Le repli mono-vue conserve les transitions métier mais ne constitue pas une
preuve de composition au-dessus d’un fullscreen. Les tests Dart/widget valident
la FSM, l’ordre acquisition → interface, les libellés et la navigation ; ils ne
peuvent pas valider le forwarding réseau ni le focus d’un compositeur.

## Limites de l'isolation

- Le backend Linux acquiert les nœuds evdev connus avec `EVIOCGRAB`.
  L'acquisition n'est acquittée qu'après retour à l'état neutre ; la libération
  attend également le relâchement et garde le grab en cas de timeout. Elle ne
  peut pas retirer rétroactivement un événement déjà lu par l'application avant
  l'acquisition. L'orchestrateur attend cette acquisition avant de publier
  `guideMenu` et expose le numéro de génération pour ignorer les réponses
  tardives.
- La capacité est limitée aux `/dev/input/event*` découverts. Elle ne bloque pas
  SDL, hidraw ou d'autres voies non contrôlées. La couverture hotplug est une
  réacquisition périodique best effort : une exigence de couverture atomique
  échoue proprement.

## Gamescope

Faits constatés sur la Legion Go (Bazzite) qui expliquent le backend X11 :

- gamescope ne donne le focus par appid qu'aux fenêtres X11 ;
- il n'a pas de gestionnaire de fenêtres qui agrandirait un client : une fenêtre
  garde la taille demandée et gamescope la met à l'échelle avec des bandes
  noires (16:9 sur l'écran 16:10). L'embedder dimensionne donc ses fenêtres sur
  l'écran primaire et les réajuste sur les événements XRandR ;
- gamescope 3.17 ne dessine pas une surface layer-shell de son socket Wayland
  quand le programme qui l'a créée a le focus (essai du 22/12/2026) : le Guide
  est une fenêtre `STEAM_OVERLAY`, comme dans OpenGamepadUI ;
- l'accueil et l'overlay partagent un seul `EGLDisplay` et un seul `EGLContext`
  (`EGL_KHR_platform_x11`, visuel de profondeur 32) : avec deux `EGLDisplay`,
  le contexte unique de Flutter ne peut pas copier ses FBO et l'overlay reste
  transparent (23/12/2026) ;
- `_NET_WM_PID` est nécessaire pour que `GamescopeConnector` retrouve la fenêtre
  et pose `GAMESCOPECTRL_BASELAYER_APPID` (23/12/2026) ;
- le menu Guide ouvert en jeu laisse l'application devant, figée par `SIGSTOP` :
  gamescope garde sa dernière image et le menu se dessine par-dessus
  (`GuideWindowPort.drawsAboveApplication`).

Validé sur Legion Go le 23/12/2026 en release (2560×1600 @ 144 Hz : accueil à
**`raster p95 1,8 ms`**, `build p95 0,5–0,8 ms`, menus Guide et rapide en
surimpression sur jeu). Le déploiement : `deploy/install.sh bazzite` sur la
console, `deploy/install.sh binary` sur le PC Sway
(voir `docs/legion_go_runbook.md`). Sous Sway, la composition au-dessus d'une
application plein écran n'a été essayée que sans écran.

## Images

Rien n'est présenté sur une surface Wayland avant le `configure` /
`ack_configure` qui suit la création ou un démontage, et rien ne l'attend : à
son arrivée, les métriques partent et une image est demandée. Une surface fermée
par le compositeur (`closed`) est recréée à l'ouverture suivante du menu.

Les images suivent la fréquence réelle de l'écran (mode `wl_output`, ou mode
XRandR actif ; 60 Hz si elle est inconnue). `FramePacer` répond au
`vsync_callback` du moteur : sur Wayland au retour de `wl_surface_frame`, et
par une minuterie quand aucune surface affichée ne doit rappeler (X11,
gamescope, vue cachée ou recouverte). Sous Wayland, la fréquence et l'échelle
sont celles de l'écran de la vue principale, le dernier où elle est entrée ; le
Guide s'y ouvre et prend la même échelle. Aucun échange n'attend l'écran
(`eglSwapInterval(0)`) et rien ne se réveille au repos.

`tool/overlay_bench/run.sh` mesure la fenêtre Guide dans un Sway sans écran,
backend `wayland` ou `x11` (`--backend`), à la fréquence voulue (`--hz`, 60 par
défaut) ; construction : en-tête du script. Sway sans écran arrondit sa période
à la milliseconde : sous Wayland, 144 Hz donnent près de 160 images/s.

## Arrêt

Fermer la fenêtre principale, ou perdre le compositeur (connexion Wayland ou X
coupée), termine le processus. `Termination` s'envoie `SIGTERM` pour que le
nettoyage Dart tourne (manette, écrans, temps de jeu), et force la sortie après
12 s sans réponse, avec le code 1. La raison est dans le journal d'erreurs ; le
code de sortie est celui de Dart, 0 après un nettoyage complet : relancer le
launcher sans compositeur n'aurait pas de sens (`Restart=on-failure`).

Sous X11, Xlib appelle `exit()` à la perte du serveur. Son gestionnaire de
sortie est remplacé (`XSetIOErrorExitHandler`, libX11 1.7) pour ne pas sauter
ce nettoyage.

## Entrées

**Clavier.** Chaque touche part par `FlutterEngineSendKeyEvent`, suivie du
message `flutter/keyevent` au format GTK, attendu par le framework sous Linux :
sans lui il garde la touche en attente. La touche logique et le caractère
suivent la disposition (xkbcommon sous Wayland, Xlib sous X11). `Keyboard`
tient les touches enfoncées : à la perte du focus clavier, ou quand la surface
est détruite, elles sont relâchées (événements `synthesized`) et la répétition
s'arrête. Sous Wayland la répétition est faite par l'embedder selon
`repeat_info` ; sous X11 par le serveur (auto-répétition détectable). Une touche
déjà enfoncée quand le focus arrive est ignorée. Les événements clavier de
Flutter n'ont pas de vue : le compositeur choisit la surface, le framework le
nœud qui a le focus. Les touches mortes ne composent pas de caractère.

`flutter/lifecycle` suit ce focus : `resumed` quand une des vues l'a,
`inactive` quand aucune ne l'a (le framework suspend alors le focus clavier de
l'application). `hidden` n'est pas envoyé : un compositeur Wayland ne signale
pas qu'une fenêtre est masquée à la version de xdg-shell utilisée, et Flutter
arrêterait de dessiner.

**Pointeur et tactile.** `InputRouter` garde pour chaque geste la vue où il a
commencé ; les coordonnées Wayland sont multipliées par l'échelle de la sortie.
Une surface masquée ou détruite, ou un périphérique retiré, annule le geste. La
molette envoie un défilement de 53 px par cran. Sous Wayland une flèche est
posée en entrant sur la surface ; les curseurs demandés par
`flutter/mousecursor` (main sur un bouton) ne sont pas appliqués.

## Réglages du système

L'embedder envoie au moteur les langues de `LANGUAGE`, sinon `LC_ALL`,
`LC_MESSAGES` puis `LANG` : `Platform.localeName` en vient, et donc la langue
`auto` de l'interface. Il n'envoie ni `flutter/settings` (thème, taille du
texte, format 24 h) ni l'accessibilité, et ne répond pas à `flutter/platform`
(presse-papiers, sons système) ni à `flutter/textinput` : l'application a son
thème, sa taille d'interface et son clavier virtuel.
