# Spec — Launcher Flutter custom (hub d'applis, réplica Switch)

> Document de spécification pour développement. Version 0.7 — vivante, à compléter au fil des décisions.
> Cible : PC x64, Debian 12 (Bookworm), sortie HDMI, usage kiosk/salon, pilotage manette + clavier.

---

## 1. Objectif

Développer un **launcher d'applications** maison en Flutter, positionné entre :

- **Nintendo Switch** comme référence visuelle principale : objectif de **réplica fidèle de l’écran d’accueil Switch** (composition, hiérarchie, focus, dock, proportions et comportement de navigation), adaptée aux contraintes d’un launcher Linux.
- **Pegasus** reste une référence secondaire pour la qualité visuelle et les assets.
- **Flex Launcher** reste une référence pour la philosophie : **simplicité de configuration**, modèle « lanceur d'applis » générique (pas de modèle « jeux/ROMs » imposé).

Fonction phare distinctive : un **overlay résident** qui, via un input dédié, **met l'appli lancée en pause** et **ramène le menu** au premier plan (modèle console / bouton « guide »), puis permet de reprendre l'appli là où elle était.

Ce n'est **pas** un frontend d'émulation ni un media center : c'est un hub d'applis génériques.

---

## 2. Matériel & OS cible

| Élément | Valeur |
|---|---|
| Architecture | x86-64 |
| OS | Debian 12 (Bookworm) |
| Sortie | HDMI (hotplug à gérer) |
| Entrées | **Manette Xbox One (Bluetooth)** en priorité + clavier |
| GPU | **Intel** (confirmé) — Sway/wlroots fluide et sans histoire ; XWayland OK |

> **Contexte d'exploitation** : la machine est un **home server allumé 24/7, administré en SSH**, qui assure d'autres rôles. Le kiosk n'est qu'une sortie parmi ces rôles : il tourne comme **session utilisateur dédiée** (user `kiosk`) sans interférer avec les services système. Aucune interaction physique prévue en régime normal — supervision et redémarrage du front se font **en SSH** (cf. Annexe A). Rien de spécifique à prévoir côté matériel d'affichage au-delà du HDMI.

---

## 3. Stack d'affichage

### Décision

- **Compositeur : Sway** (wlroots), en mode kiosk minimal.
  - Choisi pour son **IPC scriptable** (`swaymsg` / socket) indispensable au pattern pause + retour menu.
  - Gère nativement le **hotplug HDMI** et le modeset (plus besoin des règles udev + stop/start côté affichage).
  - XWayland dispo automatiquement si des applis X11 doivent être lancées.
- **Exécutable : l'embedder natif du projet** (`native/embedder`, `dart run tool/build_embedder.dart`), sur le moteur Flutter pour Linux.
  - Il remplace le runner GTK de Flutter, supprimé : fenêtres, seconde vue du Guide et entrées sont à lui (`docs/guide-window.md`).
  - Aucun plugin Flutter natif n'est chargé.

### Alternatives écartées

- **cage** : compositeur mono-appli, pas d'IPC ni de pile de fenêtres. Ne permet pas au launcher de repasser au premier plan par-dessus une appli figée → incompatible avec le pause/resume voulu (ne permet que stop/restart). Écarté.
- **DRM/KMS direct (flutter-elinux gbm, sans compositeur)** : possible mais le launcher devrait alors gérer lui-même toute la composition/stacking pour superposer le menu → complexité disproportionnée. Écarté au profit de Sway.
- **Plasma Bigscreen** : trop lourd (stack KDE complet), et on veut du custom Flutter. Écarté.

---

## 4. Architecture logicielle

Composants :

1. **Launcher Flutter** (process résident, la « shell »)
   - Affiche le menu, gère la config, lance les applis, orchestre pause/resume.
   - Vit en permanence sur un workspace dédié (ex. workspace 1).
2. **Lecteur d'input global** (evdev)
   - Écoute `/dev/input/event*` indépendamment du focus.
   - Détecte le binding « guide » configuré → déclenche la séquence pause/menu.
   - **MVP** : intégré dans le launcher via FFI Dart (isolate dédié).
   - Un daemon séparé reprenant le cycle de vie et l'input a été essayé puis abandonné (`docs/plan/handheld_lowlevel_rework.md` § 5) : seul le mini-OSD natif reste hors du launcher (`docs/daemon-ipc.md`).
3. **Gestionnaire de cycle de vie des applis lancées**
   - Suit les PID / groupes de process des applis lancées.
   - Applique SIGSTOP/SIGCONT, pilote Sway via IPC pour le switch de workspace.

### Séquence « bouton guide » (appli au premier plan → retour menu)

1. Le lecteur d'input capte le binding configuré.
2. `kill(-pgid, SIGSTOP)` sur le groupe de l'appli active → gel (CPU ≈ 0, buffers conservés).
3. `swaymsg workspace 1` (ou focus launcher) → le menu revient au premier plan.
4. L'utilisateur choisit : reprendre (`SIGCONT` + retour workspace appli) ou quitter (`SIGTERM`/`SIGKILL` propre).

---

## 5. Launcher Flutter — Design front (UI / UX)

**Direction : réplica Switch.** L’interface doit reprendre au plus près les codes visuels et la composition de l’écran d’accueil Nintendo Switch : fond sombre, rangée horizontale de grandes tuiles, sélection centrale fortement mise en avant, dock d’icônes circulaires en bas, barre de statut en haut, transitions et navigation manette-first.

Le rendu est une **inspiration fonctionnelle et visuelle de type réplica**, sans chercher à reproduire les assets propriétaires de Nintendo. Les assets du launcher restent libres/personnalisés.

**Contrainte forte : responsive — le même layout doit tenir sur toutes les tailles et ratios d’écran** (petit moniteur → TV 4K ; 16:9 / 16:10 / ultrawide) sans casse. Référence : `design-ref-switch.jpg` (fournie).

**Lisibilité / densité** : toutes les dimensions dérivent de la hauteur logique de la sortie (référence 1080p), donc d'un même angle de vue quelle que soit la densité de pixels ; Sway reste en `scale 1` (pixels natifs, pas de flou de mise à l'échelle). Un facteur utilisateur *Taille de l'interface* (`ui_scale`, 75–150 %, défaut 100 %) s'applique à tous les écrans. Polices `Plus Jakarta Sans` et `JetBrains Mono` embarquées, icônes `Lucide`.

### 5.1 Régions de l'écran

**Barre de statut (haut)**
- Gauche : avatar rond (initiale sur une couleur dérivée du nom, couleur prédéfinie ou image du joueur, `avatar`).
- Centre : noms des sections, celle affichée soulignée (plusieurs sections seulement).
- Droite : glyphes blancs sans cadre — tunnel, réseau (Ethernet, Wi-Fi en crans), Bluetooth, batterie des manettes sans fil, batterie machine (si elle existe), horloge (`HH:MM` ou 12 h) avec la date courte dessous, en option (« jeu. 22 oct. »). Ce qui est coupé ou hors ligne n'est pas affiché. Chaque item activable/masquable en config et dans *Paramètres › Accueil*.

**Rangée de vignettes (centre) — cœur de l'écran**
- Une **rangée horizontale** de tuiles à ratio configurable, coins arrondis, défilement latéral.
- **Vignette sélectionnée** : traitement visuel inspiré de la Switch — agrandissement net, focus très lisible et titre associé. La bordure d’accent reste configurable mais ne doit pas dominer le rendu.
- **Badge** en haut à droite (plateforme/catégorie, ex. « GB », « 3DS ») — pastille arrondie, optionnelle.
- Sélection maintenue à une position focale ; c'est la rangée qui défile (comportement Switch).
- **Ordre par dernier lancement** (comme la Switch) : historique des lancements,
  le plus récent d'abord, dans `$XDG_STATE_HOME/switch-launcher/history.json`
  (état machine, pas configuration) — `{id, title, at}` par entrée, 200 au
  plus, un fichier d'ids sans date restant lu. Un lancement compte au passage en
  `running`.
  Dossiers rangés selon leur enfant le plus récent, applis jamais
  lancées à la suite dans l'ordre de la config ; s'applique aussi aux favoris.
  Réglage *Ordre des tuiles* (`home_order = "config"`) pour garder l'ordre de
  la config ; l'historique reste tenu.
- **Dernier lancement** rappelé dans la bande vide sous la rangée (écrans assez
  hauts) : titre et « il y a 2 h », la date au-delà d'une semaine.
- Une rangée plus longue que la limite (**12** par défaut, de 6 à 100,
  `home_row_limit`, réglée aux flèches dans Paramètres) s'arrête à cette
  limite et finit par la tuile
  **Tous les logiciels**, qui ouvre en grille tout le catalogue
  (`catalog_order.dart`). Dans cette grille, **L/R** choisissent l'ordre :
  dernier lancement, titre ou source (`all_software_sort`). La rangée
  *Favoris* n'est pas coupée.
- Rangée **Tout** en tête (vue par défaut) : toutes les applications ; L/R
  passe ensuite aux favoris puis aux autres rangées. Absente avec une seule
  rangée ou en mode dossiers.
- Art manquant → placeholder (aplat de couleur + titre).

**Dock (bas)**
- Rangée de **boutons ronds** centrée (sections / actions rapides) : ex. Toutes les apps, Catégories, Média, Galerie, Manettes, Paramètres, Power. Composition configurable.
- Boutons de 55 px sur la maquette 1280×720, multipliés par *Taille de l'interface*, à mi-hauteur entre les vignettes et le pied de page.
- **Steam Big Picture** : affiché si Steam est installé, relié à un compte et activé comme source ; suivi comme une application, jamais mis en pause.
- État focalisé visible (halo / agrandissement).

**Paramètres** — catégories *Profil*, *Apparence*, *Accueil*, *Audio*,
*Perfs & profils jeux*, *Bibliothèque*, *Applications*, *Manettes*, *Énergie et
écran*, *Connexions* et *Système & appareil*.
- Un réglage à plusieurs valeurs s'édite partout de la même façon : **A** entre
  sur la ligne, **←/→** changent la valeur, **A** enregistre, **B** annule. Un
  oui/non bascule directement sur **A**. Les couleurs d'accentuation forment un
  bloc : le curseur s'arrête sur le bloc entier, **A** y entre, puis les quatre
  directions vont d'une couleur à l'autre.
- Des éléments affichés côte à côte se parcourent avec **←/→** : manettes et
  Bluetooth (page *Manettes*), interrupteurs de *Connexions*. Partout, revenir
  sur ses pas ramène au même élément, même à travers une ligne plus courte :
  une catégorie des Paramètres s'ouvre sur la ligne où elle a été laissée, et
  **bas** depuis les profils de la configuration des jeux revient aux catégories
  ou aux réglages d'où l'on est monté.
- **B** remonte d'un seul niveau, sur l'élément d'où l'on vient : la page
  *Manettes* ouverte depuis les Paramètres y revient, une confirmation revient
  au menu qui l'a ouverte (*Alimentation*, notes de version), la bibliothèque
  ouverte depuis le dock revient au dock. Une sous-page ne se quitte que par
  **B** : L/R n'y changent pas de catégorie.
- Oublier un appareil Bluetooth se fait partout avec **Y**, après confirmation ;
  sur la page *Manettes*, **X** lance ou arrête la recherche.
- *Applications* liste dans la page les applications ajoutées ; **A** ouvre un
  sous-écran avec toute la configuration de l'entrée, **B** revient à la liste.
  *Ajouter une application…* ouvre la liste de ce qui est installé (Flatpak,
  `.desktop`, programmes), puis le navigateur de fichiers en dernier recours.
- *Connexions* règle le Wi-Fi, le Bluetooth et les tunnels WireGuard de la
  machine : interrupteurs, puis une liste par sorte (**A** connecte ou
  déconnecte, **Y** oublie après confirmation). Un réseau Wi-Fi enregistré a sa
  page (**A** sur celui en service, **X** sur les autres) : se déconnecter,
  choisir la bande, rester sur la borne en service (expliqué par **+** ou **−**), oublier,
  et les informations de la connexion. NetworkManager et BlueZ gardent
  tout ; rien n'est écrit dans la configuration du launcher. Un tunnel
  WireGuard s'importe d'un fichier de la machine, ou d'un téléphone : QR code,
  page à usage unique pendant 2 minutes, confirmation sur la console (*Annuler*
  par défaut).
- Un champ texte ouvre le clavier virtuel (AZERTY en français, QWERTY sinon),
  utilisable aussi au toucher et au clavier physique.

*Graphismes* liste les systèmes ajoutés aux jeux (FSR 4, MAKO), tirés du
catalogue `kEnhancements`. **Y** ouvre l'aide d'une ligne, **X** ajoute l'option
au menu rapide (`quick_pins`). La première ligne d'un système affiche *Détecté*,
*Non installé* ou *Non configuré* ; absent, ses options sont masquées. Sont
concernées les applications locales, l'émulation et, sur option, Steam
(`mako_steam`, `fsr4_steam`) et Flatpak (`mako_flatpak`) ; pas les entrées
`.desktop`. En jeu, une
option sans effet reste visible, grisée, avec la raison ;
un système en échec est signalé et le jeu démarre sans lui.

*À propos* est en lecture seule : version, machine,
système, noyau, « démarré depuis », espace disque, taille de l'écran et adresse
IP, lus par `SystemInfoPort` (ce qu'un backend ne sait pas lire s'affiche
« Inconnu »).

### 5.2 Navigation (manette-first)
- Gauche/Droite : déplace la sélection dans la rangée (défilement auto).
- Bas : descend au dock ; Haut : remonte aux vignettes.
- A = lancer ; B = retour ; **Guide = overlay** (pause/menu) ; X = menu Options de
  la tuile (informations, retrait, fermeture) ; Y = épingler/détacher la tuile
  des favoris, qui forment une rangée *Favoris* en tête (`favorite_entries`),
  triée par dernier lancement.
- L/R ou +/− : changer de section, de catégorie ou d'onglet.
- Tout doit être atteignable sans souris ni clavier.

### 5.3 Responsive — règles
- **Aucune dimension structurelle ne doit dépendre d’une résolution donnée** : utiliser des dimensions relatives au viewport et des bornes min/max (`clamp()`) lorsque nécessaire pour garantir lisibilité et ergonomie 10-foot.
- Taille des tuiles ≈ fraction de la zone centrale (~55–62 % de sa hauteur) ; le ratio configuré (1,6 par défaut) → **le nombre de vignettes visibles s'adapte automatiquement** (plus sur écran large, moins sur étroit).
- Header et dock : tailles fluides bornées.
- Typos fluides avec plancher de lisibilité 10-foot.
- **Safe area / overscan TV** : marge de sécurité (~5 %) pour les TV qui rognent les bords en HDMI.
- Gaps proportionnels ; indépendance DPI/scale.
- Primaire = paysage ; dégradation propre sur ratios atypiques (ultrawide = plus de vignettes ; très étroit = fallback empilé éventuel).
- Outils Flutter : `LayoutBuilder` + `MediaQuery`, tailles fractionnaires, `clamp()`. Zéro layout en dur.

### 5.4 Identité visuelle
- Fond **noir pur** (#000, OLED-friendly, esprit Switch sombre).
- Couleur d'accent configurable (cyan par défaut) pour sélection/focus.
- Coins arrondis, ombres discrètes, espacements généreux, chrome minimal.
- Animations fluides : scale de sélection, easing du défilement, crossfade de l'art. Désactivables (*Paramètres › Apparence › Animations de l'interface*, `animations`).
- **Écran de lancement** plein écran : jaquette nette au centre sur sa copie floutée, titre, progression, profil du jeu, rappels B/Y.
- Dock en icônes ligne monochrome (remplies au focus).

### 5.5 Overlay « en jeu »
- Le menu Guide est une surface locale modale : **Reprendre** (ou **Retour au stream** pour Moonlight), **Retour à l’accueil**, **Quitter** (ou **Déconnecter** pour Moonlight) et **Paramètres**.
- Une session `pausable` est affichée « En pause » ; Moonlight reste « Stream actif » et n’est jamais suspendu.
- « Retour à l’accueil » masque le menu sans fermer la session : l’application conservée devient la première tuile de l’accueil, sous le curseur, avec une pastille « En pause » / « Stream actif ». L’accueil reste navigable : **A** sur la session la reprend, **A** sur une autre application demande « Fermer le logiciel ? » (Annuler par défaut).

### 5.6 Hooks de thème (config)
- Accent, fond (couleur/image/vidéo), rayon des coins, **ratio de vignette** (1,6 par défaut ; 16:9, 3:2, 4:3 et carré proposés), items de statut affichés, contenu du header, composition du dock.

### Décisions v1
- **Ratio de vignette par défaut : 1,6**, avec des choix 16:9, 3:2, 4:3 et carré. Le moteur UI conserve un ratio explicite par entrée.
- Résolution d’art cible : à définir lors de l’implémentation, avec `fit/scale` et placeholder si l’art est absent/non conforme.
- Formats prioritaires : **PNG/WebP**. SVG optionnel, hors chemin critique V1.
- Orientation cible : paysage. Un mode portrait n’est pas requis en V1.

---

## 6. Cycle de vie des applis lancées

Le launcher est la **source de vérité du cycle de vie**. Chaque application interactive est gérée comme une unité indépendante associée à un groupe de processus Linux et, lorsqu’elle possède une fenêtre, à une ou plusieurs fenêtres Sway.

### 6.1 Processus et groupes

- Lancement des applications locales (hors Steam/Flatpak) directement dans un
  scope utilisateur systemd transitoire via `systemd-run --user --scope`
  (`Delegate=yes`, `OOMPolicy=kill`, `TimeoutStopUSec=5s`, lié à l’unité du
  launcher), supprimant la fenêtre de course avant l’adoption cgroup ; si
  `systemd-run` est absent, repli automatique sur `setsid` + `adopt()`.
- Protection mémoire automatique `MemoryHigh` (~85 % de la RAM totale sur les
  machines ≥ 6 Gio, couplée à `OOMPolicy=kill`) appliquée aux scopes de jeu afin
  de contenir les fuites mémoire/GTT sans figer gamescope ni le launcher.
- Le leader fournit le PID initial ; le groupe fournit le **PGID de contrôle**.
- Pause, reprise et arrêt passent par ce cgroup (`cgroup.freeze`, `cgroup.kill`).
  Sans lui, tout passe par les signaux (`kill(-pgid, SIGSTOP/SIGCONT/SIGTERM/SIGKILL)`).
- En jeu, le menu rapide affiche, en lecture seule, le processeur (part de tous les cœurs) et la mémoire (`memory.current` moins `inactive_file`) lus dans ce cgroup. Sans lui, rien n’est affiché.
- Les descendants doivent rester dans ce groupe. Les applications qui daemonisent ou s’échappent volontairement du groupe ne sont pas supportées en V1.
- La disparition du processus leader ne suffit pas à conclure à la fin de l’application : tant que le groupe contient des processus actifs, l’application reste considérée comme active.

### 6.2 Machine à états

États :

`stopped → starting → running → pausing → paused → resuming → running`

et, depuis un état actif :

`running/paused → stopping → stopped`

avec `failed` comme état terminal pour un lancement ou une transition irrécupérable.

Pendant une transition (`starting`, `pausing`, `resuming`, `stopping`), les nouveaux événements Guide sont ignorés afin d’éviter les courses d’état.

**B** pendant `starting` ferme l’application et revient à l’accueil, sans erreur. Si le groupe de processus disparaît pendant `starting`, `pausing` ou `resuming`, la session est nettoyée dès que l’état est stable. Un appui Guide pendant l’ouverture du menu rapide l’emporte : le menu Guide s’ouvre et garde l’isolation.

### 6.3 Registre runtime

Le registre en mémoire contient au minimum :

`{ id, entry, pid, pgid, con_id, app_id, class, workspace, state }`

- `id` : identifiant stable de configuration.
- `pid/pgid` : vérité d’exécution.
- `con_id` : référence Sway de la fenêtre associée.
- `app_id/class` : informations de corrélation Wayland/XWayland.
- `state` : état de la FSM.

Le registre runtime est distinct de la configuration utilisateur et n’est jamais persisté dans `config.toml`.

L’interface observe `lifecycleSnapshotProvider`, un snapshot immuable et scellé (`NoSession`, `PendingLaunch` pour un lancement qui attend son processus, `FollowedSession`) ; elle ne dépend pas de l’identité mutable d’`AppController` pour afficher l’état.

### 6.4 Association processus ↔ fenêtre Sway

Le launcher orchestre lui-même l’association entre le processus lancé et sa fenêtre Sway. Les règles `for_window` statiques sont uniquement des filets de sécurité.

Après `Process.start`, l’état passe à `starting`. Le launcher observe l’arbre Sway via IPC jusqu’à identifier la fenêtre correspondante.

- Wayland natif : `app_id` peut aider à la corrélation, sans supposer qu’il est unique.
- XWayland : utiliser les informations PID/classe disponibles côté Sway/XWayland ; ne pas dépendre uniquement de `app_id`.
- Une fois la fenêtre identifiée, stocker son `con_id`, la déplacer sur le workspace dédié et appliquer le plein écran si demandé.
- `Process.start()` réussi ne signifie pas que l’application est visible ou prête.

### 6.5 Séquence de lancement

1. Créer le groupe de processus.
2. Lancer l’exécutable.
3. Enregistrer `pid`/`pgid`.
4. Passer à `starting`.
5. Observer Sway jusqu’à trouver la fenêtre correspondante.
6. Associer `con_id`, `app_id`/classe et workspace.
7. Déplacer la fenêtre sur le workspace dédié (ex. 2).
8. Activer le plein écran si `fullscreen = true`.
9. Passer à `running`.
10. Donner le focus à l’application.

### 6.6 Timeout de démarrage

Le délai d’attente pour obtenir une fenêtre est configurable.

Si le processus reste vivant mais qu’aucune fenêtre correspondante n’apparaît avant le timeout :

- état `failed` ;
- `SIGTERM` du groupe ;
- attente du timeout de fermeture ;
- `SIGKILL` si nécessaire ;
- nettoyage du registre ;
- retour workspace 1 / launcher ;
- affichage d’une erreur exploitable.

Les applications interactives sans fenêtre sont hors scope V1.

### 6.7 Fenêtres multiples

V1 vise **une application active avec une fenêtre principale**. Le registre peut mémoriser plusieurs `con_id` si nécessaire, mais le comportement des fenêtres secondaires n’est pas spécifié en V1.

### 6.8 Pause / reprise

Pour un profil `pausable` :

- `running → pausing` ;
- gel du cgroup de l’application, sinon `SIGSTOP` sur le PGID ;
- retour/focus workspace 1 ;
- `pausing → paused`.

À la reprise :

- `paused → resuming` ;
- `SIGCONT` sur le PGID et dégel du cgroup ;
- retour sur le workspace de l’application ;
- focus de la fenêtre associée ;
- `resuming → running`.

Le menu peut ensuite conserver la session sur l’accueil : une application locale
reste `paused`, tandis qu’une session Moonlight reste `running`. Dans les deux
cas, aucune nouvelle application ne peut être lancée sans fermer la session ;
la session occupe la première tuile de l’accueil, **A** sur elle la reprend et
**A** sur une autre application demande confirmation avant de la fermer. La reprise restaure le
workspace/focus et ne libère l’isolation d’entrée qu’après neutralisation des
boutons et axes.

### 6.9 Fermeture

- `SIGTERM` envoyé au PGID ;
- attente d’un délai configurable ;
- fermeture forcée si le groupe subsiste : `cgroup.kill` atomique côté noyau en
  premier, puis `StopUnit` via D-Bus pour les scopes créés par le launcher, puis
  `SIGKILL` POSIX en dernier recours ;
- vérification de disparition du groupe ;
- nettoyage du registre ;
- retour au workspace 1 et focus launcher.

La fermeture naturelle, le crash, la disparition du groupe ou la fermeture de fenêtre sont surveillés indépendamment. La disparition d’une fenêtre ne signifie pas automatiquement que le processus est terminé.

### 6.10 Une seule application active

V1 autorise **une seule application active à la fois**. Le launcher n’a pas à gérer plusieurs applications concurrentes en arrière-plan. Une architecture multi-application pourra être ajoutée ultérieurement sans changer le format général du registre.

### 6.11 Profils et action Guide

Le profil décrit les capacités/comportements généraux ; l’action décrit ce que fait le Guide.

Profils :

- **`pausable`** : application locale pour laquelle `SIGSTOP/SIGCONT` est acceptable.
- **`realtime`** : application temps réel/réseau (ex. Moonlight), pour laquelle suspendre le processus n’est pas sémantiquement correct.
- **`background`** : application qui reste active sans mécanisme de pause.

Actions Guide :

- **`pause_menu`** : pause puis overlay launcher.
- **`background`** : retour au launcher sans suspension.
- **`disconnect`** : fermeture/déconnexion propre.
- **`close`** : fermeture de l’application.

Exemple :

```toml
profile = "realtime"
guide_action = "background"
```

### 6.12 Comportement du bouton Guide

- aucune application active : aucune action ;
- application `pausable` : appliquer l’action configurée (le menu standard
  acquiert l’isolation puis suspend le groupe) ;
- application `realtime/background` : ne pas envoyer `SIGSTOP` ; le menu
  Moonlight reste actif si `open_menu` est configuré ;
- pendant une transition : ignorer l’événement Guide jusqu’à stabilisation de l’état.

### 6.12 bis — Matrice des transitions Guide et des entrées

| Surface | Session | Action utilisateur | État final | Entrées pendant la surface |
|---|---|---|---|---|
| Menu Guide | locale `pausable` | Reprendre | `running`, workspace application | isolation acquise jusqu’au relâchement, puis libérée |
| Menu Guide | Moonlight `realtime` | Retour au stream | `running`, stream conservé | même isolation ; aucune suspension du client |
| Menu Guide | locale/Moonlight | Retour à l’accueil | `paused`/`running`, session conservée | isolation maintenue ; accueil non transmis à l’hôte |
| Menu Guide | locale/Moonlight | Fermer le jeu (confirmé) | `stopped`, accueil | fermeture du groupe puis libération de l’isolation |
| Menu Guide | locale/Moonlight | Changer de jeu | session fermée après confirmation, puis lancement de l’autre | fermeture du groupe, isolation libérée, un seul jeu en mémoire |
| Menu Guide | locale/Moonlight | Profil du jeu | session inchangée, menu rapide au-dessus | isolation maintenue ; retour à la même ligne du Guide |
| Menu Guide | locale/Moonlight | Mettre en veille | session inchangée | isolation maintenue ; menu encore ouvert au réveil |
| Accueil avec session | locale/Moonlight conservée | A sur la première tuile | reprise de la même session | aucune autre tuile n’est lancée sans confirmation |
| Accueil avec session | locale/Moonlight conservée | A sur une autre tuile → « Fermer et démarrer » | fermeture, puis lancement | échec de fermeture : rien n’est lancé, toast |
| Accueil sans session | aucune | A sur une tuile | nouvelle session `starting` | navigation normale |

L’acquisition est acquittée avant l’affichage d’une surface interactive. Le
backend Linux couvre les nœuds evdev découverts et réacquiert un périphérique
branché peu après son apparition, mais ne fournit pas de couverture atomique continue : SDL, hidraw,
les chemins réseau et les premiers instants d'un périphérique branché restent hors
contrat. Les tests headless vérifient l’ordre et les états, pas le forwarding
réel vers un hôte Moonlight. « Déconnecter » termine le client local ;
`-quitappafter` peut demander la fermeture distante, sans que la disparition du
PID local confirme cette fermeture.

### 6.13 Récupération après crash du launcher

Le launcher est supervisé par un composant externe systemd/user. Si le launcher meurt alors qu’une application est pausée, le superviseur doit permettre sa récupération sans laisser l’application gelée indéfiniment : au redémarrage, l’état Sway et les groupes de processus sont inspectés et les groupes identifiés comme pausés sont repris (`SIGCONT`) avant reconstruction de l’état du launcher.

Le mécanisme exact de persistance minimale du superviseur est à implémenter, mais **une application ne doit jamais rester bloquée par un crash du launcher**.

### 6.14 Audio

Le launcher ne gère pas le mixage audio. Le routage et la sortie audio restent sous la responsabilité de la pile audio du système (PipeWire/PulseAudio/ALSA selon l’environnement). Le cycle de vie du launcher ne doit pas interrompre inutilement une session audio d’une application `realtime`.

### 6.15 Erreurs, Steam et temps de jeu
- **Erreurs** : publiées typées (sorte, titre) ; l'interface les traduit en une
  phrase courte, le détail va au journal. Un second lancement pendant un
  démarrage est ignoré sans message.
- **Steam** : à la fin d'un jeu, si `close_steam_after_game` est actif et si le
  launcher a démarré le client, `steam -shutdown` part après 5 s. Un nouveau jeu
  Steam l'annule, ou attend la fin du client (30 s au plus) si l'arrêt est déjà
  parti. Un client qui tournait déjà n'est jamais fermé.
- **Temps de jeu** : cumulé par application tant qu'elle tourne à l'écran (hors
  démarrage, pause, session laissée à l'accueil et veille), dans
  `$XDG_STATE_HOME/switch-launcher/play_time.json`, enregistré à chaque pause et
  fin et toutes les 5 min. Affiché sur la ligne « Dernier lancement ».
- **Consommation par jeu** (`features/energy/`) : un échantillon par minute
  (`EnergyRate` d'UPower, TDP ou mode, limite d'images, charge GPU, luminosité)
  tant que l'application est à l'écran et sur batterie, moyenné par TDP et limite
  d'images dans
  `$XDG_STATE_HOME/switch-launcher/energy_log.json` (écrit tous les cinq
  échantillons et à la fin). Affiché dans *Options › Informations* ; donne aussi
  l'estimation sous les curseurs de puissance et les conseils du menu rapide.
- **Optimiser ce jeu** (`app/game_tuner.dart`) : baisse le TDP de 2 W en 2 W,
  5 s de repos puis 30 s de mesure par palier (3 relevés au moins), et garde le
  plus bas qui tient 95 % de la limite d'images, à 1 W près. Les images/s
  viennent de `FrameRatePort` : sous gamescope, le tube `$GAMESCOPE_STATS` lu par
  un `cat` que l'on peut arrêter. Rien n'est enregistré avant la fin.
- **Résolution de rendu** (`features/game_resolution/`) : à chaque lancement par
  Steam, taille du Xwayland des jeux (serveur 1) par
  `GAMESCOPE_XWAYLAND_MODE_CONTROL` ; rendue à l'écran à la fin de la session.
  Le client Steam écrit la même propriété juste avant de créer le processus du
  jeu : la nôtre est réécrite une fois dès que ce processus est suivi.
  Rien n'est écrit tant que personne n'a choisi moins de 100 %.
- **Auto-TDP** (`AutoTdpController` / `AutoTdpEngine`) : ajuste le TDP en
  direct pendant la partie pour tenir la limite d'images (montée rapide +2/+3 W
  sur chute, baisse prudente −1 W après 4 relevés stables et 8 s de délai,
  plancher `autoTdpMinWatts` à 8 W par défaut ; pause dans les menus/overlays
  et cession immédiate sur réglage manuel du TDP).
- **Puissance APU 3 niveaux, horloges CPU & GPU** : contrats `ApuPowerPort`
  (`LinuxApuPower` via `lenovo-wmi-other` `firmware-attributes` ou repli
  `ryzenadj` : mode simple *Plafonner les pics de TDP* à SPL+2 W / SPL+5 W,
  sPPT, fPPT, limite thermique *Automatique* par défaut, 65–95 °C à partir de
  85 °C une fois activée), `CpuFreqPort`
  (`LinuxCpuFreq` via `cpufreq/policy*/scaling_max_freq`) et
  `GpuClockRangePort` (`LinuxGpuClockRange` via `amdgpu` `pp_od_clk_voltage`,
  repli `steamos-manager`). Accès sysfs sans root via
  `deploy/udev/99-switch-launcher-legion-go.rules`.
- **Limite VRAM personnalisée & télémétrie GTT** : `vramLimitMb` (*Automatique*
  ou 2–12 Go, 6 Go par défaut une fois activée) injecté au lancement via
  `DXVK_CONFIG` (`dxgi.maxDeviceMemory`, `dxgi.maxSharedMemory`) et
  `override_vram_size` (Mesa/RADV), avec `--env=` pour Flatpak et priorité
  conservée à `customEnv`. `LinuxSystemMonitor` lit `mem_info_gtt_used` /
  `mem_info_gtt_total` en complément de `mem_info_vram_*` pour refléter la
  mémoire GPU dynamique sur APU AMD en mode BIOS *Auto*.

## 7. Gestion des entrées (input)

### Principe clé
Lecture **evdev indépendante du focus Wayland** : le launcher capte le bouton guide même quand une appli est au premier plan. Pas besoin de « voler » le focus.

### Binding configurable depuis l'app
- Le binding « guide » (code bouton manette ou combo clavier) est stocké dans la config.
- **Mode apprentissage** dans l'UI : « appuyez sur le bouton à assigner » → capture le prochain code evdev.
- Possibilité de plusieurs bindings (ex. guide manette + combo clavier de secours).

### Matériel manette & pilotes (Xbox One)

Latence sans fil (indicatif) : **Bluetooth ~8-16 ms** (BLE, polling ~125 Hz), **adaptateur officiel Xbox Wireless 2.4 GHz ~5-7 ms** (quasi filaire, audio, jusqu'à 8 manettes).

Le pilote Linux compte autant que le lien :

- **Bluetooth → `xpadneo`** (DKMS) : ~3,3× plus rapide que le HID générique, polling ~8× supérieur, reconnexion ~7× plus rapide. BT peut alors descendre vers ~5-6 ms.
- **Adaptateur officiel → `xone`** (DKMS) + firmware : latence quasi filaire, audio casque.
- Les deux peuvent cohabiter (xpadneo pour BT, xone pour le dongle). **Blacklister `xpad`** pour éviter les conflits.
- Le bug de latence BLE ne touche que les Series X|S ; la **Xbox One est dans le cas favorable** en Bluetooth.

**Décision (v1)** : démarrer en **Bluetooth + xpadneo** (suffisant émulateurs/usage général). **Passer à l'adaptateur officiel + xone si Moonlight** ou multi-manettes → meilleur ressenti, le streaming ajoutant déjà sa latence réseau.

Tuning possible : `disable_deadzones=1`, réglage de l'intervalle de connexion BLE pour la latence (options modprobe xpadneo).

### Isolation pendant l'interface locale
- L'écoute passive suffit pour reconnaître Guide, mais ne suffit pas pour une
  interface au-dessus de Moonlight : le menu demande `EVIOCGRAB` sur les nœuds
  evdev connus avant d'accepter la navigation.
- L'acquisition attend un état neutre et la libération consomme les gestes du
  menu jusqu'au relâchement ; en cas d'échec/timeout, le menu n'est pas rendu
  interactif ou le grab reste explicitement conservé.
- Cette isolation ne couvre pas SDL, hidraw, les voies réseau ni les premiers
  instants d'un nœud branché. Un binding Guide peut aussi avoir été transféré
  avant l'acquisition ; un combo/appui long et un test Moonlight réel restent
  recommandés.

### Cas des applis qui captent la manette (ex. Moonlight)

Moonlight **transfère les entrées manette à l'hôte distant**, bouton Guide/Home inclus. Deux conséquences :

- Un binding sur le **Guide seul** risque d'être envoyé à l'hôte (ex. Steam Big Picture y réagit) au lieu d'être traité localement — même si notre écoute evdev le voit aussi.
- Ces applis ont souvent **leur propre combo de sortie** (Moonlight : type Start+Select+L1+R1, configurable).

Recommandations :
- Préférer un **combo dédié** peu forwardé/utilisé (ex. Start+Select maintenus, ou Guide en appui long) plutôt qu'un simple bouton.
- Prévoir un **fallback clavier**.
- Pour les entrées `realtime`, accepter que la sortie « propre » puisse passer par le combo natif de l'appli en cas de conflit — à tester.

---

### Redémarrage d'InputPlumber
Le launcher reprend la manette seul, sans sondage : il repose les périphériques
virtuels et le mode d'interception de l'état courant, avec des essais bornés ;
aucune touche ne reste enfoncée. En cas d'échec, un message s'affiche.

## 8. Détection HDMI / hotplug

- État connecteur lisible en continu via sysfs :
  `cat /sys/class/drm/card*-HDMI-A-*/status` → `connected` / `disconnected`.
- Événement noyau `change` sur sous-système `drm` à chaque hotplug (visible via `udevadm monitor --subsystem-match=drm`) — ne précise pas quel connecteur ni le sens, relire le `status` derrière.
- **Avec Sway** : le compositeur gère lui-même le modeset et la reprise d'affichage au rebranchement. Le besoin de règles udev custom est fortement réduit.
- Option : script/daemon de supervision (polling `status` 1–2 s) comme plan B si les événements sont capricieux selon le driver GPU.

### Décision v1
- **Débranchement HDMI : ne pas modifier le cycle de vie de l’application.** Sway gère la sortie et le modeset ; l’application continue de tourner. Au rebranchement, Sway restaure l’affichage.
- Une intervention du superviseur n’est envisagée qu’en cas de défaillance réelle de Sway/DRM, pas comme comportement normal du hotplug.

---

### Extinction de l'écran (session gamescope dédiée)
À l'accueil, sans application au premier plan ni lancement, l'écran s'atténue
30 s avant le délai puis s'éteint ; la machine s'endort ensuite, sur batterie,
après `auto_sleep_minutes` (0, 15 ou 30, défaut 15), le délai repartant du
débranchement si elle était branchée. `screen_off_minutes` :
0 (jamais), 2, 5, 10, 15 ou 30, défaut 2. Une session *En pause* ne l'empêche
pas. L'appui qui rallume ne déclenche rien. La luminosité est rendue au réveil, à
la reprise de veille et à l'arrêt. Après un plantage ou un `SIGKILL`, le script
de session rallume les écrans, et le launcher les remet dans l'état voulu à son
démarrage (sur dock, dalle interne éteinte).

### Limite de charge de la batterie
Interrupteur de *Paramètres › Énergie et écran*, masqué si la machine ne sait pas
limiter la charge. Le niveau n'est pas réglable. L'état vient de la machine, relu
à l'ouverture des Paramètres ; il n'est pas enregistré dans la configuration.
Contrat `ChargeLimitPort` : écriture par UPower (`EnableChargeThreshold`),
lecture de `charge_types` dans le noyau, car UPower peut annoncer la limite
coupée alors que le firmware l'applique.

## 9. Intégration systemd / boot

- Autologin sur tty1 (getty) → lancement de **Sway** en **session utilisateur `kiosk`** → la config Sway transmet l’environnement de la session au gestionnaire systemd utilisateur puis démarre `switch-launcher.service`, seul lanceur du launcher (cf. Annexe A).
- Gestion de siège via **logind** (fournie par la session getty) ; **seatd** en fallback.
- Le kiosk coexiste avec les services système du home server sans les toucher (session user isolée).
- **Management à distance en SSH** : `swaymsg reload` (recharge la config), `swaymsg exit` (relance la session via re-login getty) — en ciblant le `SWAYSOCK` du user kiosk (cf. Annexe A).
- Config Sway kiosk : pas de barre, pas de raccourcis parasites, focus launcher au démarrage, veille écran gérée avec inhibition pendant les applis (cf. Annexe A).

### Décisions v1
- **Superviseur systemd/user obligatoire pour le launcher** : redémarrage automatique en cas de crash. L’unité n’est pas activée (`systemctl enable`) : seule la config Sway la démarre, et elle l’arrête à la fin de Sway.
- **Un crash du launcher ferme le jeu en cours**, même en pause (décidé le 24/12/2026) : son scope est lié à l’unité du launcher (`app_cgroups.dart`), pour ne jamais laisser un jeu figé. `recoverOrphans` ne reprend que ce qui y aurait échappé.
- Un crash ou une fermeture naturelle d’une application ne redémarre pas le launcher : le cycle de vie de l’application revient au launcher.
- **greetd n’est pas retenu en V1**. L’autologin getty actuel reste le mécanisme de session ; greetd pourra être évalué ultérieurement si le besoin apparaît.

---

## 10. Format de configuration

- **Décision v1 : TOML** (typé, lisible, éditable à la main ; parsable côté Flutter via package). JSON/INI ne sont pas retenus pour V1.
- Config utilisateur en `~/.config/<app>/config.toml`, séparée des assets par défaut.
- Un fichier invalide n'empêche jamais le démarrage : valeurs par défaut, toast et journal ; il est copié dans `config.toml.invalid` avant tout enregistrement.

### Schéma indicatif
```toml
[settings]
background = "assets/bg.png"
guide_binding = "GAMEPAD_BTN_MODE"   # rempli via mode apprentissage
game_folders = ["/home/kiosk/Jeux"]  # choisis dans Paramètres › Bibliothèque
exe_runner = ""                      # Linux : "" = auto (umu-run → wine), ou choix manuel
all_software_sort = "recent"         # recent | title | source (L/R dans la grille)
home_order = "recent"                # recent | config (Paramètres › Accueil)
home_row_limit = 12                  # 6 à 100 tuiles avant « Tous les logiciels »
grid_columns = 5                     # colonnes au moins (3 à 10) dans un dossier ouvert / « Tous les logiciels »
ui_scale = 1.0                       # 0.75 à 1.5 (Paramètres › Apparence)
animations = true                    # micro-animations (Paramètres › Apparence)
quick_pins = ["mako_output"]         # options ajoutées au menu rapide (Perfs & profils jeux › Graphismes)
user_name = "Kiosk"
avatar = "#E6553F"                   # couleur ou chemin d'image (Paramètres › Profil)

[settings.enhancements]              # Paramètres › Perfs & profils jeux › Graphismes
fsr4 = "off"
mako = "off"
mako_steam = "off"                   # jeux Steam, par leurs options de lancement
mako_flatpak = "off"                 # aussi dans les applications Flatpak
mako_output = "x2"                   # off | screen | 60 | 90 | 120 | 144 | x2 | x3 | x4

[[menu]]
name = "Média"
[[menu.entry]]
id = "retroarch"
title = "RetroArch"
icon = "icons/retroarch.png"
exec = "retroarch"
args = []
cwd = ""
fullscreen = true
profile = "pausable"
guide_action = "pause_menu"          # SIGSTOP/SIGCONT — reprise exacte

[[menu.entry]]
id = "moonlight"
title = "Moonlight"
icon = "icons/moonlight.png"
exec = "moonlight"
args = []
cwd = ""
fullscreen = true
profile = "realtime"
guide_action = "background"   # background | disconnect | close
```

### Champs par entrée
`id`, `title`, `icon`, `exec`, `args`, `cwd`, `fullscreen`, `profile` (pausable/realtime/background), `guide_action` (pause_menu/open_menu/background/disconnect/close), `badge`, `subtitle`. `id` est stable et unique ; `pid`, `pgid`, `con_id` et `state` sont uniquement du runtime.

### Dossiers de jeux
`game_folders` liste des dossiers choisis à la manette (*Paramètres › Bibliothèque*) :
leurs sous-dossiers sont parcourus (6 niveaux, liens non suivis, dossiers cachés,
de runtimes et de bibliothèques ignorés) et chaque jeu — hors installeurs,
désinstalleurs, runtimes, rapporteurs de crash et anti-triche — devient une
tuile locale d'id `games:<chemin>`, nommée d'après le sous-dossier du jeu. Ce
qu'est un jeu dépend de la plateforme, derrière `GameLibraryPort` (§ Portabilité
d'`AGENTS.md`) :

| Plateforme | Jeu | Lancement |
|---|---|---|
| Linux | fichier +x à en-tête ELF ou `#!`, sans extension ou `.x86_64`/`.x86`/`.AppImage`/`.sh`/`.bin` ; `.exe` si `exe_runner` est défini ou détecté automatiquement (`umu-run` dans le `PATH`, sinon `wine`) | le fichier lui-même ; `[runner, <exe>]` (type `x11`) pour un `.exe` (préfixe Wine isolé par jeu et éligibilité FSR 4 avec `umu-run`) |
| Windows | `.exe` | l'exécutable lui-même |
| macOS | bundle `.app` (non parcouru) | `open -W -n <app>` |

Toujours depuis le dossier du jeu, profil `pausable`.

Un `.exe` ajouté à la main (*Paramètres › Applications*) démarre comme un jeu
trouvé dans un dossier : `config.toml` ne garde que la commande, et
`manualLaunchSpec` reprend du `GameLibraryPort` l'environnement (`umu-run` :
préfixe `~/Games/umu/<nom>`, GE-Proton) et le suivi de l'arbre de processus,
donc 3 minutes d'attente de la fenêtre au lieu de `launch_timeout_ms`.

Un émulateur dont la source *Émulation* liste au moins un jeu n'est pas répété
parmi les Flatpak et les `.desktop` ; un ajout à la main n'est jamais masqué.

Le même navigateur de dossiers (mêmes racines, mêmes sous-dossiers) sert à
choisir l'image de profil depuis *Paramètres › Profil* : il liste alors les
images du dossier avant ses sous-dossiers (`GameLibraryPort.images`), sans ligne
« Utiliser ce dossier ».

**Jaquette** : `GameLibraryPort.artwork` rend des octets d'image (PNG, JPEG ou
WebP, ≤ 16 Mio, reconnus à leur en-tête). Elle est cherchée dans le dossier du
jeu puis dans celui de l'exécutable, par ordre de préférence : `cover`,
`poster`, `boxart`, `folder`, une image au nom du jeu ou de l'exécutable
(`Celeste.png`), puis `icon` (`.png`/`.jpg`/`.jpeg`/`.webp`, casse ignorée).
À défaut, l'icône fournie par le jeu : `support/icon.png` (GOG) ou
`<exe>_Data/Resources/UnityPlayer.png` (Unity) sous Linux, la plus grande
couche PNG de l'`.icns` du bundle (`CFBundleIconFile` d'un `Info.plist` XML,
sinon `AppIcon.icns`, sinon le premier `.icns`) sous macOS. L'application copie
les octets dans `$XDG_CACHE_HOME/switch-launcher/games/artwork/<sha1>.img`
(nommé d'après le contenu, fichiers des jeux disparus supprimés à chaque scan)
et la tuile s'affiche sans attendre sa jaquette.

**Icône d'une entrée de la config** : un `icon` renseigné (chemin absolu ou
relatif au dossier de la config) reste prioritaire. Sinon la tuile emprunte
l'icône que l'application installe pour elle-même, derrière `DesktopIconPort`
(§ Portabilité d'`AGENTS.md`) : le `.desktop` dont le nom de fichier — ou
l'`Exec` — est la commande de l'entrée fournit son `Icon=`, résolu en chemin
absolu ou dans les thèmes d'icônes (`hicolor`, `Adwaita`, puis les autres
thèmes en dernier recours, `~/.icons`, `/usr/share/pixmaps`), à la taille la
plus proche de la tuile (256 d'abord). Le contrat rend des **octets** ;
l'application les valide (PNG, JPEG ou WebP) et les copie dans
`$XDG_CACHE_HOME/switch-launcher/icons/<sha1>.img`, fichier des applications
qui ne résolvent plus supprimé à chaque relecture. Une icône absente,
illisible ou uniquement disponible en SVG — le launcher n'embarque pas de
décodeur SVG — laisse le placeholder lettre + dégradé. Le backend n'existe que
sous Linux ; ailleurs, `UnsupportedDesktopIcons` laisse les placeholders.

---

## 11. Permissions & sécurité

- Accès `/dev/input/event*` : groupe `input` pour le développement ; **règle udev ciblée sur la manette en production** afin d’éviter un accès inutile à tous les périphériques d’entrée.
- Accès GPU : groupes `video` / `render`.
- Accès siège Wayland : seatd/logind.
- Lancement d'exécutables arbitraires depuis la config → config considérée comme de confiance (fichier local utilisateur).
- Le launcher n’exécute pas de shell implicitement : `exec` et `args` sont passés séparément à `Process.start` ; `sh -c` n’est pas utilisé par défaut.

---

## 12. Points ouverts / à décider

1. ~~**GPU**~~ → **Résolu : Intel.** Sway/wlroots fluide, XWayland OK.
2. ~~**Nature des applis**~~ → **Résolu (v1) : applis natives Linux** (Moonlight, émulateurs, divers hors scope). XWayland activé.
3. ~~**Modèle de manette**~~ → **Résolu : Xbox One Bluetooth.** `xpadneo` en V1 ; `xone` + adaptateur officiel en option si Moonlight/multi-manettes.
4. ~~**Direction visuelle**~~ → **Résolu : réplica Switch**, avec tuiles à ratio configurable, dock circulaire, barre de statut et navigation manette-first.
5. ~~**Flavor Flutter**~~ → **Résolu : embedder natif du projet** (`native/embedder`).
6. ~~**Input**~~ → **Résolu V1 : FFI Dart dans un isolate.** Daemon séparé uniquement si un besoin de robustesse/isolation apparaît.
7. ~~**HDMI débranché**~~ → **Résolu : ne rien faire à l’application.** Sway gère hotplug/modeset.
8. ~~**Format de config**~~ → **Résolu : TOML.** Chaque entrée possède un `id` stable ; état runtime séparé.
9. ~~**Multi-appli**~~ → **Résolu V1 : une seule application active.** Multi-appli = évolution.
10. **Sortie pendant Moonlight** → à **valider par test réel** entre combo/appui long local et comportement natif Moonlight ; `background` est la valeur par défaut.
11. **Association PID ↔ fenêtre Sway** → à **valider sur cible** avec RetroArch + Moonlight, notamment Wayland/XWayland et fenêtres multiples.
12. ~~**Audio**~~ → **Résolu V1 : routage audio laissé à la pile système ; pas de mixer propriétaire.**

---

## 13. Jalons de développement (roadmap indicative)

- **M0 — Socle** : Debian 12 + Sway kiosk + autologin, driver manette (`xpadneo` DKMS + blacklist `xpad`), lancement d'un Flutter « hello » plein écran sous Sway.
- **M1 — Menu statique** : UI Flutter navigable manette, lecture d'une config TOML, affichage icônes + sous-menus.
- **M2 — Lancement d'applis** : spawn + PGID, association fenêtre Sway, placement workspace, fullscreen, timeout de démarrage, sortie/crash naturel.
- **M3 — Input global** : lecture evdev (FFI/isolate), binding Guide (bouton/combo/appui long), mode apprentissage, signalement activité manette.
- **M4 — Pause/resume** : FSM + SIGSTOP/SIGCONT + switch workspace + overlay « en pause » (Reprendre/Quitter), profils et actions Guide.
- **M5 — Robustesse** : superviseur systemd/user, récupération après crash launcher, hotplug HDMI, idle/inhibition, logs et matrice de panne.
- **M6 — Finitions** : réplica Switch (animations, thème, assets), personnalisation visuelle et packaging.
- **M7 — Évolutions** : multi-appli, daemon input éventuel, flutter-elinux éventuel, fond vidéo et autres fonctions hors V1.
---

## Annexe A — Config Sway kiosk & session

> Cible : Debian 12 (Sway 1.7). Sur Sway ≥ 1.8, remplacer `output * dpms off/on` par `output * power off/on`.

### A.1 — `~/.config/sway/config` (user `kiosk`)

```
# --- Apparence / kiosk ---
default_border none
default_floating_border none
titlebar_border_thickness 0
gaps inner 0
gaps outer 0
# Aucun bloc "bar { }" => pas de barre de statut.
focus_follows_mouse no
seat * hide_cursor 3000
seat * hide_cursor when-typing enable

# --- Sortie HDMI ---
output * bg #000000 solid_color
# Sway gère seul le hotplug/modeset du HDMI (rien à faire).
# (optionnel) forcer un mode :
# output HDMI-A-1 mode 1920x1080@60Hz

# --- XWayland (émulateurs / Moonlight en X11) ---
xwayland enable

# --- Workspaces : 1 = launcher, 2 = appli lancée ---
# app_id du launcher à positionner côté Flutter (ex. "fl_launcher").
assign [app_id="fl_launcher"] workspace number 1
# Règles de secours (le pilotage fin se fait côté launcher via swaymsg) :
for_window [app_id="moonlight"] move to workspace number 2, fullscreen enable
for_window [class="RetroArch"]  move to workspace number 2, fullscreen enable

# --- Veille écran (serveur 24/7) ---
# Éteint le HDMI après 15 min d'inactivité clavier/souris, rallume au réveil.
exec swayidle -w \
    timeout 900 'swaymsg "output * dpms off"' \
    resume      'swaymsg "output * dpms on"'
# GOTCHA : une manette n'émet PAS nécessairement d'événements libinput -> swayidle ne la voit pas.
#  => le launcher signale l'activité manette et force DPMS on si nécessaire.
#     Tant qu'une appli interactive est active, l'inhibition d'idle est recommandée :
for_window [app_id="moonlight"] inhibit_idle fullscreen
for_window [class="RetroArch"]  inhibit_idle fullscreen
# Le launcher généralise cette politique à toute application interactive.
# Il peut aussi forcer `swaymsg "output * dpms on"` sur activité manette.

# --- Démarrage du launcher ---
# Seul le service systemd lance le launcher. Une seule commande : l'environnement
# de la session est transmis avant le démarrage (ni ";" ni ",", que Sway
# découperait). `swaymsg reload` ne la rejoue pas.
exec systemctl --user unset-environment DISPLAY && \
    systemctl --user import-environment \
        WAYLAND_DISPLAY SWAYSOCK I3SOCK DISPLAY XDG_CURRENT_DESKTOP \
        XDG_SESSION_ID XDG_SESSION_TYPE XDG_SESSION_CLASS XDG_SEAT XDG_VTNR \
        PATH XDG_DATA_DIRS LANG LANGUAGE XCURSOR_SIZE XCURSOR_THEME && \
    systemctl --user restart switch-launcher.service
# Arrêt avec Sway, avant que systemd ne réessaie sur un écran disparu.
exec (swaymsg -t subscribe '["shutdown"]' || true) && \
    systemctl --user stop switch-launcher.service

# --- Raccourcis maintenance (minimal — le reste en SSH) ---
set $mod Mod4
bindsym $mod+Shift+r reload
bindsym $mod+Shift+q exec swaymsg exit    # sortie de secours (dev/maintenance)
# (dev) terminal de secours si besoin :
# bindsym $mod+Return exec foot
```

### A.2 — Autologin tty1

`/etc/systemd/system/getty@tty1.service.d/autologin.conf` :

```
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin kiosk --noclear %I $TERM
```

`~/.bash_profile` du user `kiosk` (lance Sway uniquement sur tty1) :

```
if [ -z "$WAYLAND_DISPLAY" ] && [ "$XDG_VTNR" = "1" ]; then
    exec sway
fi
```

Le bus de session est celui du gestionnaire utilisateur (paquet `dbus-user-session`), que le service du launcher et ses applis utilisent. Pas de `dbus-run-session` : Sway aurait un bus privé, différent de celui du launcher.

Le launcher ne reçoit de la session que les variables importées par la config Sway (A.1). Une autre variable destinée au launcher ou aux jeux se pose dans `~/.config/environment.d/*.conf`.

### A.3 — Permissions & siège

```
# Développement : accès simple via les groupes nécessaires.
sudo usermod -aG video,input,render kiosk
# Production : remplacer l'accès global au groupe input par une règle udev
# ciblée sur la manette utilisée par le kiosk.
# Siège : logind (via la session getty) suffit en général.
# Fallback si besoin : seatd
#   sudo systemctl enable --now seatd
#   sudo usermod -aG _seatd kiosk
```

### A.4 — Management à distance (SSH)

```
# Cibler le socket IPC de la session kiosk :
export SWAYSOCK=$(ls /run/user/$(id -u kiosk)/sway-ipc.*.sock | head -1)

swaymsg reload      # recharge la config sans couper la session
swaymsg exit        # termine Sway -> getty relogue et relance le kiosk
swaymsg -t get_tree # inspecter fenêtres/workspaces (debug placement)
```

### A.5 — Notes

- L'`app_id` du launcher est `fl_launcher`, posé par l'embedder et repris dans `assign [app_id=...]` ; le vérifier sur la cible avec `swaymsg -t get_tree | grep app_id`.
- Les `for_window` par appli sont des règles de secours ; la cible est que le launcher place et gère lui-même les fenêtres via `swaymsg` (workspaces, plein écran, inhibition de veille).

---

## Annexe B — Squelette lecteur evdev (M3)

Livré à part (package Dart `evdev_input/`). Implémente le cœur input :

- Lecture manette au niveau evdev via **FFI libc** (`open`/`read`/`close`/`poll`), **indépendante du focus Wayland**.
- **Isolate dédiée** (boucle `poll`) → aucun blocage UI.
- Détection de binding : **bouton simple / combo / appui long** (combo ou appui long recommandé pour Moonlight, §7).
- **Mode apprentissage** (capture du prochain bouton/combo).
- Façade `InputService` : streams `onGuide`, `onLearned`, `onDevices`, `onKey`.

Découpage : `evdev_ffi.dart` (bindings + parse `input_event`), `gamepad.dart` (codes boutons + découverte via `/dev/input/by-id/*-event-joystick`), `binding.dart` (modèle + détecteur + apprentissage), `input_isolate.dart` (boucle + messages), `input_service.dart` (façade), `example/example_wiring.dart` (câblage guide → pause/menu, stub `AppController` M4).

Permissions : groupe `input` pour le développement ; règle udev ciblée en production. Reste à finir : fallback découverte par `ioctl`, hotplug via udev, FFI `kill(2)` pour les signaux de groupe, supervision/recovery et tests sur cible. `BTN_MODE` (0x13c) est une valeur observée sur la manette cible, **pas une constante universelle** : le binding est configurable et appris depuis evdev.
