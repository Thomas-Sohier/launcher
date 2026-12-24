# Fenêtre Guide secondaire (prototype)

Le runner Linux contient une preuve de faisabilité pour le menu Guide : une
seconde `FlView` partage le moteur Flutter principal et est hébergée par une
fenêtre `gtk-layer-shell` sur la couche `overlay` de Sway. Elle est ancrée aux
quatre bords, ne réserve aucune zone exclusive et réutilise le même
`ProviderScope` que l'accueil.

## Dépendance native

Le build cible doit fournir le paquet de développement correspondant :

```bash
sudo apt install libgtk-layer-shell-dev
```

Le fichier pkg-config attendu est `gtk-layer-shell-0.pc`. Si la dépendance
n'est pas présente, CMake compile volontairement un fallback mono-vue : le
pont natif répond `unsupported` et le menu reste rendu dans la fenêtre
principale. Cela permet aux tests et aux builds de développement de rester
exécutables, mais ne fournit pas la superposition.

Le minimum Flutter est désormais **3.47.0**. Le runner utilise
`fl_view_new_for_engine()` et l'application utilise `runWidget`, `View` et
`ViewCollection` pour conserver un moteur, un bootstrap, un contrôleur de
cycle de vie et un lecteur input uniques. Après une régénération de `linux/`,
réappliquer `docs/linux-runner-patch.md`, conserver `guide_window.cc/.h` dans
`linux/runner/` et relancer `flutter pub get` avant le build.

## Matrice de transition et d'input

| Surface | Locale pausable | Isolation attendue |
|---|---|---|
| Menu Guide | `SIGSTOP`, « Reprendre » | grab acquitté avant navigation |
| Retour à l’accueil | reste `paused`, première tuile « En pause » | grab conservé, session visible dans l’accueil |
| Paramètres depuis Guide | session inchangée | grab conservé ; retour au menu Guide |
| Quitter | fermeture locale | libération après neutralisation |
| A sur la tuile de la session | reprend la session existante | ne lance pas de nouvelle application |
| A sur une autre tuile | *Fermer le logiciel ?* (Annuler par défaut) | fermeture complète, puis lancement de la nouvelle application |

Le fallback mono-vue conserve les transitions métier mais ne constitue pas une
preuve de composition au-dessus d’un fullscreen. Les tests Dart/widget valident
la FSM, l’ordre acquisition → interface, les libellés et la navigation ; ils ne
peuvent pas valider le forwarding réseau ni le focus d’un compositeur.

## Limites de cette tranche

- Le code n'a pas été validé sous Sway, avec un écran réel ou avec une fenêtre
  fullscreen Wayland/XWayland. La visibilité au-dessus du fullscreen reste à
  vérifier sur la machine cible.
- Le contrat d'isolation input est désormais présent dans
  `launcher_input`, et le backend Linux peut acquérir les nœuds evdev connus
  avec `EVIOCGRAB`. L'acquisition n'est acquittée qu'après retour à l'état
  neutre ; la libération attend également le relâchement et garde le grab en
  cas de timeout. Elle ne peut pas retirer rétroactivement un événement déjà
  lu par l'application avant l'acquisition. L'orchestrateur attend cette acquisition avant de publier `guideMenu` et
  expose le numéro de génération pour ignorer les réponses tardives.
- La fenêtre native reste un port de présentation : elle ne pilote ni le
  cycle de vie ni la pause métier. `AppController` orchestre l'ordre
  isolation → pause éventuelle → retour au launcher (`CompositorPort.showLauncher`,
  sauf si la fenêtre se dessine au-dessus de l'application) → affichage, puis masque la
  fenêtre avant le focus/reprise et la libération.
- La capacité est explicitement limitée aux `/dev/input/event*` découverts.
  Elle ne bloque pas SDL, hidraw ou d'autres voies non
  contrôlées. La couverture hotplug est une réacquisition périodique best
  effort et n'est donc pas annoncée comme garantie continue ; une exigence
  de couverture atomique échoue proprement.
- `gtk-layer-shell` est prévu pour Wayland. Sous X11 ou sur un compositeur qui
  ne le supporte pas, le fallback mono-vue est utilisé.

Le callback `first-frame` de la fenêtre secondaire ne l'affiche jamais de sa
propre initiative : seule la demande Dart explicite `show` peut la rendre
visible. `hide` conserve la `FlView` et son view ID afin d'éviter de recréer le
moteur à chaque ouverture.

## Variante gamescope (overlay `STEAM_OVERLAY`)

Dans une session gamescope (Bazzite, Legion Go) il n'y a ni Sway ni
`gtk-layer-shell` : GTK tourne sur XWayland. Le runner choisit son mode
nativement dans `guide_window_new` — Dart et le canal
`switch_launcher/guide_window` (`create`/`show`/`hide`) sont inchangés :

| Condition | Fenêtre Guide |
|---|---|
| `GDK_IS_X11_DISPLAY` **et** `GAMESCOPE_WAYLAND_DISPLAY` défini | fenêtre GTK X11 ordinaire, plein écran, visuel RGBA ; propriété `STEAM_OVERLAY` (CARDINAL 32) = `1` à `show`, `0` à `hide` et à la création (comme OpenGamepadUI) |
| sinon, `gtk-layer-shell` supporté | surface layer-shell `overlay` (Sway), inchangé |
| sinon | pas de seconde vue : repli mono-vue (`unsupported`) |

La propriété est écrite via `gdk_property_change` (pas de lien direct libX11
côté runner). La session doit forcer `GDK_BACKEND=x11` si `WAYLAND_DISPLAY`
est aussi exporté. Non validé sur la cible : voir `TODO.md`.

## Surimpression Wayland sous gamescope

Désactivé par défaut, activé par `SWITCH_LAUNCHER_WAYLAND_OVERLAY=1`. Essayé
sur la Legion Go le 22/12/2026 au-dessus de Nightjar à 10 W : raster p95 2,8 ms
menu ouvert, 24 à 26 ms avant.

Sous X11, Flutter relit chaque image par le processeur (`BUGS.md`). Le prototype
fait de la fenêtre Guide une surface `layer-shell` sur le socket Wayland de
gamescope (`GAMESCOPE_WAYLAND_DISPLAY`), où la texture est partagée sans copie :

- `main.cc` ouvre ce socket comme écran GDK par défaut, puis remet
  l'environnement en place : ni Dart ni les jeux ne le voient ;
- la fenêtre principale reste en X11, gamescope ne donnant le focus par appid
  qu'aux fenêtres X11 ;
- GLX et EGL cohabitent sur le fil principal, qui ne peut pas passer de l'un à
  l'autre tant qu'un contexte est actif. `screen_fit_release_gl_around_paint`
  libère avant et après chaque dessin celui de GDK et celui que Flutter active
  lui-même avec EGL en créant une vue. Sans cela, le premier dessin de l'accueil
  après la création de la fenêtre fait planter GTK (constaté sur la Legion Go le
  22/12/2026, menu rapide au-dessus de Nightjar) ;
- gamescope 3.17 ne dessine pas cette surface quand le programme qui l'a créée
  a le focus. Le menu Guide ouvert en jeu laisse donc l'application devant,
  figée par `SIGSTOP` : gamescope garde sa dernière image, et le menu se dessine
  par-dessus (`GuideWindowPort.drawsAboveApplication`). L'accueil ne revient
  devant qu'avec *Accueil*, à la fermeture, ou si la fenêtre ne s'affiche pas ;
- ouvert depuis l'accueil sur une session conservée, le menu Guide reste dessiné
  dans la fenêtre principale. `AppInstance.inFront` dit lequel des deux est
  devant.

`tool/overlay_bench/run.sh` mesure la fenêtre Guide de l'embedder natif
(ci-dessous) dans un Sway sans écran, backend `wayland` ou `x11`
(`--backend`), à la fréquence voulue (`--hz`, 60 par défaut) ; construction :
en-tête du script. Sway sans écran arrondit sa période à la milliseconde : sous
Wayland, 144 Hz donnent près de 160 images/s. Il ne mesure plus le runner
GTK.

Vaut pour les deux chemins : Flutter n'envoie aucune image d'une vue vide, et la
fenêtre garderait celle du menu, revue un instant à l'ouverture suivante.
`SurfaceTrace` y dessine toujours un pixel invisible ; le banc le vérifie.

Mesure du 22/12/2026 sur le serveur de build, 2560x1600, Sway sans écran, menu
animé, sans jeu (version GTK du banc) :

| Chemin | Images/s | Raster médian | p95 |
|---|---|---|---|
| X11 (actuel) | 22 | 27 ms | 46 ms |
| Wayland (prototype) | 55 | 0,8 ms | 1,0 ms |

Le raster ne compte plus l'attente du GPU sur le second chemin : comparer
surtout les images par seconde.

Construction : `libgtk-layer-shell-dev` ; à l'exécution, `libgtk-layer-shell.so.0`
(déjà présente sur la Legion Go sous Bazzite).

## Successeur sans GTK : embedder natif EGL (`native/embedder/`)

Le prototype `SWITCH_LAUNCHER_WAYLAND_OVERLAY=1` reste disponible sur le runner
GTK3 le temps de la transition, mais sa cohabitation GLX (accueil X11) / EGL
(overlay Wayland) impose `screen_fit_release_gl_around_paint` et laisse le
`glReadPixels` sur l'accueil. Son successeur sans GTK vit dans
`native/embedder/` (`switch_launcher_embedder`, C++20) : boucle `epoll` unique,
même canal `switch_launcher/guide_window`, zéro `glReadPixels` :

- **Sous Gamescope (`--backend gamescope`)** : `X11EglBackend` unifié
  (`EGL_KHR_platform_x11`, visuel ARGB32 `Depth: 32`, `_NET_WM_PID` pour
  `GAMESCOPECTRL_BASELAYER_APPID`, et `STEAM_OVERLAY=1/0` pour `view 1`).
  L'accueil (`view 0`) et l'overlay (`view 1`) partagent ainsi un **seul**
  `EGLDisplay` et un **seul** `EGLContext`, ce qui permet au contexte OpenGL
  unique de Flutter de bliter ses FBO `GlBackingStore` directement GPU-à-GPU
  (ne pas répartir les vues entre X11 et Wayland : avec deux `EGLDisplay`
  distincts, l'overlay reste transparent faute de partage des FBO).
- **Sous Sway / Wayland (`--backend wayland`)** : `WaylandBackend` (`xdg_toplevel`
  + `zwlr_layer_shell_v1`). Rien n'est présenté avant le `configure` / `ack_configure`
  qui suit la création ou un démontage, et rien ne l'attend : à son arrivée, les
  métriques partent et une image est demandée. Une surface fermée par le
  compositeur (`closed`) est recréée à l'ouverture suivante du menu.

Les images suivent la fréquence réelle de l'écran (mode `wl_output`, ou mode
XRandR actif ; 60 Hz si elle est inconnue). `FramePacer` répond au
`vsync_callback` du moteur : sur Wayland au retour de `wl_surface_frame`, et
par une minuterie quand aucune surface affichée ne doit rappeler (X11,
gamescope, vue cachée ou recouverte). Aucun échange n'attend l'écran
(`eglSwapInterval(0)`) et rien ne se réveille au repos.

### Arrêt

Fermer la fenêtre principale, ou perdre le compositeur (connexion Wayland ou X
coupée), termine le processus. `Termination` s'envoie `SIGTERM` pour que le
nettoyage Dart tourne (manette, écrans, temps de jeu), et force la sortie après
12 s sans réponse, avec le code 1. La raison est dans le journal d'erreurs ; le
code de sortie est celui de Dart, 0 après un nettoyage complet : relancer le
launcher sans compositeur n'aurait pas de sens (`Restart=on-failure`).

Sous X11, Xlib appelle `exit()` à la perte du serveur. Son gestionnaire de
sortie est remplacé (`XSetIOErrorExitHandler`, libX11 1.7) pour ne pas sauter
ce nettoyage.

### Entrées

**Clavier.** Chaque touche part par `FlutterEngineSendKeyEvent`, suivie du
message `flutter/keyevent` au format GTK : sans lui le framework garde la
touche en attente. La touche logique et le caractère suivent la disposition
(xkbcommon sous Wayland, Xlib sous X11). `Keyboard` tient les touches
enfoncées : à la perte du focus clavier, ou quand la surface est détruite,
elles sont relâchées (événements `synthesized`) et la répétition s'arrête.
Sous Wayland la répétition est faite par l'embedder selon `repeat_info` ; sous
X11 par le serveur (auto-répétition détectable). Une touche déjà enfoncée quand
le focus arrive est ignorée. Les événements clavier de Flutter n'ont pas de
vue : le compositeur choisit la surface, le framework le nœud qui a le focus.
Les touches mortes ne composent pas de caractère.

`flutter/lifecycle` suit ce focus : `resumed` quand une des vues l'a,
`inactive` quand aucune ne l'a (le framework suspend alors le focus clavier de
l'application). `hidden` n'est pas envoyé : un compositeur Wayland ne signale
pas qu'une fenêtre est masquée à la version de xdg-shell utilisée, et Flutter
arrêterait de dessiner.

**Pointeur et tactile.** `InputRouter` garde pour chaque geste la vue où il a
commencé ; les coordonnées Wayland sont multipliées par l'échelle de la sortie.
Une surface masquée ou détruite, ou un périphérique retiré, annule le geste. La
molette envoie un défilement de 53 px par cran, comme GTK. Sous Wayland une
flèche est posée en entrant sur la surface ; les curseurs demandés par
`flutter/mousecursor` (main sur un bouton) ne sont pas appliqués.

Validé sur Legion Go le 23/12/2026 en release (2560×1600 @ 144 Hz : accueil à
**`raster p95 1,8 ms`**, `build p95 0,5–0,8 ms`, menus Guide et rapide en
surimpression sur jeu). C'est lui que le déploiement installe :
`deploy/install.sh bazzite` sur la console, `deploy/install.sh binary` sur le PC
Sway (voir `docs/legion_go_runbook.md`). Les sections ci-dessus qui parlent du
runner GTK ne décrivent plus aucun déploiement.
