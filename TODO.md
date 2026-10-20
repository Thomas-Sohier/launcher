# TODO

Points relevés lors de la refonte visuelle et sonore (commit `8a49f19`), à
traiter plus tard. Les éléments marqués *roadmap* reprennent la section
« État & roadmap » du README sans revérification dans le code.

## Fonctionnalités manquantes

- [ ] **Pastille « Power » du dock** : affiche seulement un toast « not
  implemented in V1 » (`lib/src/providers/shell_controller.dart`, `_onDockAction`).
  À implémenter : veille / extinction / redémarrage.
- [ ] **X / Y sur l'accueil** : réservés, sans effet. Prévoir un menu
  « Options » façon Switch (infos, retirer de la liste, fermer le logiciel).
- [ ] **Fonctionnalité `mgf`** (`lib/src/features/mgf/`) : modèles seuls
  (télémétrie, tableau de bord, média, navigation), aucun provider ni écran.
- [ ] **Fond vidéo** (M7, *roadmap*).
- [ ] **Utilisateurs** : un seul profil, avatar = initiale. Ajouter une image
  d'avatar configurable, éventuellement plusieurs profils.
- [ ] **Ordre des tuiles** : ordre de la config uniquement. Envisager le tri
  par dernier lancement et une tuile « Tous les logiciels ».

## Partiellement faits / incohérences

- [ ] **Session conservée** : afficher l'appli suspendue comme première tuile
  avec un indicateur, plutôt (ou en plus) que le bandeau. La barre du bas
  affiche « Ⓐ Démarrer » alors que A reprend la session : afficher
  « Ⓐ Reprendre » dans ce cas (`_HomeFooterHost` dans `home_container.dart`).
- [ ] **Clés de config mortes** : `icon_size`, `columns`, `selected_icon` sont
  parsées (`config_model.dart`) mais jamais utilisées. Les exploiter ou les
  supprimer.
- [ ] **Version « À propos »** : `'0.1.0'` en dur dans `settings_schema.dart` ;
  la lire depuis le pubspec.
- [ ] **Toasts non traduits** : « Dock action… », « Sound effects: on »,
  « Guide button reassigned. », etc. Les passer par `AppStrings`.
- [ ] **Dossiers** : la pastille de comptage chevauche la vignette en bas à
  droite ; un dossier ouvert reste une rangée (une grille serait plus proche
  des groupes Switch).

## Sons

- [ ] **Écoute sur la cible** : sons vérifiés techniquement seulement
  (fréquences, durées), jamais écoutés. Ajuster dans
  `lib/src/audio/sound_synth.dart` ; audition via
  `dart run tool/play_sounds.dart`.
- [ ] **Volume dans les Paramètres** : seulement via `sound_volume` dans la
  config.
- [ ] **Choix de la sortie ALSA** : toujours `default`, pas de clé de config
  (le constructeur `SoundEffects(device:)` existe déjà).
- [ ] **Son de démarrage** : absent.
- [ ] **HDMI** : la coupure du premier son n'est qu'atténuée (2,5 s de
  silence entretenu après chaque son). Le premier son après un long repos peut
  être tronqué sur certaines TV ; à mesurer sur la cible.
- Windows : aucun son, choix volontaire.

## À valider sur la cible (*roadmap*)

- [ ] Corrélation PID ↔ fenêtre Sway avec RetroArch et Moonlight
  (Wayland/XWayland).
- [ ] Overlay `gtk-layer-shell` au-dessus d'un plein écran sous Sway, sans
  changement de workspace (sur le poste de dev la bibliothèque est absente :
  build en repli mono-fenêtre).
- [ ] Sortie de Moonlight par combo / appui long, et absence de transmission
  réelle des entrées à l'hôte.
- [ ] Découverte des entrées par `ioctl(EVIOCGBIT)` et hotplug udev.

## Documentation périmée

- [ ] `CLAUDE.md` indique « pas de remote », alors qu'`origin`
  (github.com:Thomas-Sohier/launcher) existe.
- [ ] `docs/monorepo.md` dit que les captures « divergent déjà des
  références » ; elles passent toutes désormais (`dart run tool/check.dart
  --goldens`).
