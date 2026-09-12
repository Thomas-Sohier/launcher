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
- **Flavor Flutter : Flutter desktop Linux standard** (`flutter build linux`) tournant sous Sway.
  - Écosystème de plugins complet, build officiel bien supporté.
  - Alternative future : `flutter-elinux` (backend Wayland) uniquement si des mesures montrent un gain utile (empreinte, démarrage ou performance). Pas retenu en V1.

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
   - **Évolution possible** : daemon séparé (C/Rust) communiquant avec le launcher via socket, si besoin de robustesse/séparation.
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

### 5.1 Régions de l'écran

**Barre de statut (haut)**
- Gauche : avatar rond + nom d'utilisateur (gras) + ligne secondaire optionnelle.
- Droite : cluster d'état — réseau (wifi/ethernet), horloge `HH:MM`. **Batterie masquée** (home server sur HDMI, pas de batterie). Chaque item activable/masquable en config.

**Rangée de vignettes (centre) — cœur de l'écran**
- Une **rangée horizontale** de tuiles carrées, coins arrondis, défilement latéral.
- **Vignette sélectionnée** : traitement visuel inspiré de la Switch — agrandissement net, focus très lisible et titre associé. La bordure d’accent reste configurable mais ne doit pas dominer le rendu.
- **Badge** en haut à droite (plateforme/catégorie, ex. « GB », « 3DS ») — pastille arrondie, optionnelle.
- Sélection maintenue à une position focale ; c'est la rangée qui défile (comportement Switch).
- Art manquant → placeholder (aplat de couleur + titre).

**Dock (bas)**
- Rangée de **boutons ronds** centrée (sections / actions rapides) : ex. Toutes les apps, Catégories, Média, Galerie, Manettes, Paramètres, Power. Composition configurable.
- État focalisé visible (halo / agrandissement).

### 5.2 Navigation (manette-first)
- Gauche/Droite : déplace la sélection dans la rangée (défilement auto).
- Bas : descend au dock ; Haut : remonte aux vignettes.
- A = lancer ; B = retour ; **Guide = overlay** (pause/menu) ; X/Y = actions contextuelles (favori, infos).
- L/R ou +/− : changer de catégorie / sous-menu.
- Tout doit être atteignable sans souris ni clavier.

### 5.3 Responsive — règles
- **Aucune dimension structurelle ne doit dépendre d’une résolution donnée** : utiliser des dimensions relatives au viewport et des bornes min/max (`clamp()`) lorsque nécessaire pour garantir lisibilité et ergonomie 10-foot.
- Taille des tuiles ≈ fraction de la zone centrale (~55–62 % de sa hauteur) ; le ratio par défaut est carré → **le nombre de vignettes visibles s'adapte automatiquement** (plus sur écran large, moins sur étroit).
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
- Animations fluides : scale de sélection, easing du défilement, crossfade de l'art.
- Dock en icônes ligne monochrome (remplies au focus).

### 5.5 Overlay « en jeu »
- Menu translucide (Reprendre / Quitter / Paramètres) affiché au Guide quand une appli est en pause (profil `pausable`), cf. §6-§7.

### 5.6 Hooks de thème (config)
- Accent, fond (couleur/image/vidéo), rayon des coins, **ratio de vignette** (carré par défaut ; autres ratios extensibles), items de statut affichés, contenu du header, composition du dock.

### Décisions v1
- **Ratio de vignette par défaut : carré**, pour rester fidèle à la référence Switch. Le moteur UI pourra accepter d’autres ratios ultérieurement.
- Résolution d’art cible : à définir lors de l’implémentation, avec `fit/scale` et placeholder si l’art est absent/non conforme.
- Formats prioritaires : **PNG/WebP**. SVG optionnel, hors chemin critique V1.
- Orientation cible : paysage. Un mode portrait n’est pas requis en V1.

---

## 6. Cycle de vie des applis lancées

Le launcher est la **source de vérité du cycle de vie**. Chaque application interactive est gérée comme une unité indépendante associée à un groupe de processus Linux et, lorsqu’elle possède une fenêtre, à une ou plusieurs fenêtres Sway.

### 6.1 Processus et groupes

- Lancement via `Process.start` (Dart), avec création d’un **nouveau groupe de processus** (`setsid` ou mécanisme équivalent).
- Le leader fournit le PID initial ; le groupe fournit le **PGID de contrôle**.
- Les signaux de cycle de vie sont envoyés au groupe : `kill(-pgid, SIGSTOP/SIGCONT/SIGTERM/SIGKILL)`.
- Les descendants doivent rester dans ce groupe. Les applications qui daemonisent ou s’échappent volontairement du groupe ne sont pas supportées en V1.
- La disparition du processus leader ne suffit pas à conclure à la fin de l’application : tant que le groupe contient des processus actifs, l’application reste considérée comme active.

### 6.2 Machine à états

États :

`stopped → starting → running → pausing → paused → resuming → running`

et, depuis un état actif :

`running/paused → stopping → stopped`

avec `failed` comme état terminal pour un lancement ou une transition irrécupérable.

Pendant une transition (`starting`, `pausing`, `resuming`, `stopping`), les nouveaux événements Guide sont ignorés afin d’éviter les courses d’état.

### 6.3 Registre runtime

Le registre en mémoire contient au minimum :

`{ id, entry, pid, pgid, con_id, app_id, class, workspace, state }`

- `id` : identifiant stable de configuration.
- `pid/pgid` : vérité d’exécution.
- `con_id` : référence Sway de la fenêtre associée.
- `app_id/class` : informations de corrélation Wayland/XWayland.
- `state` : état de la FSM.

Le registre runtime est distinct de la configuration utilisateur et n’est jamais persisté dans `config.toml`.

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
- `SIGSTOP` sur le PGID ;
- retour/focus workspace 1 ;
- `pausing → paused`.

À la reprise :

- `paused → resuming` ;
- `SIGCONT` sur le PGID ;
- retour sur le workspace de l’application ;
- focus de la fenêtre associée ;
- `resuming → running`.

### 6.9 Fermeture

- `SIGTERM` envoyé au PGID ;
- attente d’un délai configurable ;
- `SIGKILL` si le groupe subsiste ;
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
- application `pausable` : appliquer `guide_action = pause_menu` ;
- application `realtime/background` : ne pas envoyer `SIGSTOP` ; appliquer l’action configurée ;
- pendant une transition : ignorer l’événement Guide jusqu’à stabilisation de l’état.

### 6.13 Récupération après crash du launcher

Le launcher est supervisé par un composant externe systemd/user. Si le launcher meurt alors qu’une application est pausée, le superviseur doit permettre sa récupération sans laisser l’application gelée indéfiniment : au redémarrage, l’état Sway et les groupes de processus sont inspectés et les groupes identifiés comme pausés sont repris (`SIGCONT`) avant reconstruction de l’état du launcher.

Le mécanisme exact de persistance minimale du superviseur est à implémenter, mais **une application ne doit jamais rester bloquée par un crash du launcher**.

### 6.14 Audio

Le launcher ne gère pas le mixage audio. Le routage et la sortie audio restent sous la responsabilité de la pile audio du système (PipeWire/PulseAudio/ALSA selon l’environnement). Le cycle de vie du launcher ne doit pas interrompre inutilement une session audio d’une application `realtime`.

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

### Point d'attention — grab
- Écoute **passive** (pas d'`EVIOCGRAB`) : l'appli active reçoit aussi l'événement du bouton guide, mais elle est figée juste après → généralement sans conséquence.
- `EVIOCGRAB` (exclusif) déconseillé : volerait tous les inputs à l'appli active.
- Choisir un binding peu susceptible d'être utilisé par les applis (ex. bouton guide dédié).

### Cas des applis qui captent la manette (ex. Moonlight)

Moonlight **transfère les entrées manette à l'hôte distant**, bouton Guide/Home inclus. Deux conséquences :

- Un binding sur le **Guide seul** risque d'être envoyé à l'hôte (ex. Steam Big Picture y réagit) au lieu d'être traité localement — même si notre écoute evdev le voit aussi.
- Ces applis ont souvent **leur propre combo de sortie** (Moonlight : type Start+Select+L1+R1, configurable).

Recommandations :
- Préférer un **combo dédié** peu forwardé/utilisé (ex. Start+Select maintenus, ou Guide en appui long) plutôt qu'un simple bouton.
- Prévoir un **fallback clavier**.
- Pour les entrées `realtime`, accepter que la sortie « propre » puisse passer par le combo natif de l'appli en cas de conflit — à tester.

---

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

## 9. Intégration systemd / boot

- Autologin sur tty1 (getty) → lancement de **Sway** en **session utilisateur `kiosk`** → la config Sway `exec` le launcher comme client principal (cf. Annexe A).
- Gestion de siège via **logind** (fournie par la session getty) ; **seatd** en fallback.
- Le kiosk coexiste avec les services système du home server sans les toucher (session user isolée).
- **Management à distance en SSH** : `swaymsg reload` (recharge la config), `swaymsg exit` (relance la session via re-login getty) — en ciblant le `SWAYSOCK` du user kiosk (cf. Annexe A).
- Config Sway kiosk : pas de barre, pas de raccourcis parasites, focus launcher au démarrage, veille écran gérée avec inhibition pendant les applis (cf. Annexe A).

### Décisions v1
- **Superviseur systemd/user obligatoire pour le launcher** : redémarrage automatique en cas de crash et récupération d’une application éventuellement pausée.
- Un crash ou une fermeture naturelle d’une application ne redémarre pas le launcher : le cycle de vie de l’application revient au launcher.
- **greetd n’est pas retenu en V1**. L’autologin getty actuel reste le mécanisme de session ; greetd pourra être évalué ultérieurement si le besoin apparaît.

---

## 10. Format de configuration

- **Décision v1 : TOML** (typé, lisible, éditable à la main ; parsable côté Flutter via package). JSON/INI ne sont pas retenus pour V1.
- Config utilisateur en `~/.config/<app>/config.toml`, séparée des assets par défaut.

### Schéma indicatif
```toml
[settings]
icon_size = 256
columns = 5
background = "assets/bg.png"
guide_binding = "GAMEPAD_BTN_MODE"   # rempli via mode apprentissage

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
`id`, `title`, `icon`, `exec`, `args`, `cwd`, `fullscreen`, `type` (native/x11), `profile` (pausable/realtime/background), `guide_action` (pause_menu/background/disconnect/close), `selected_icon` (optionnel). `id` est stable et unique ; `pid`, `pgid`, `con_id` et `state` sont uniquement du runtime.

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
4. ~~**Direction visuelle**~~ → **Résolu : réplica Switch**, avec tuiles carrées par défaut, dock circulaire, barre de statut et navigation manette-first.
5. ~~**Flavor Flutter**~~ → **Résolu V1 : Flutter desktop Linux standard.** `flutter-elinux` reste une optimisation future éventuelle.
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
exec /opt/launcher/launcher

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
    exec dbus-run-session sway
fi
```

`dbus-run-session` fournit le bus de session nécessaire aux applis GTK/Flutter.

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

- L'`app_id` réel du launcher Flutter doit être confirmé (dépend du `application_id` GTK) puis reporté dans `assign [app_id=...]`.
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
