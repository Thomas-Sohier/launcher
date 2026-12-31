# 🎮 switch_launcher

[English](README.md) · **Français**

Un launcher d'applications pour **Linux** (Sway et gamescope / Bazzite), inspiré
de l'écran d'accueil de la Nintendo Switch et piloté **à la manette** (ou au
tactile). Le bouton **Guide** ouvre un menu par-dessus l'application en cours
et met en pause (gel par cgroup, sinon `SIGSTOP`) les applications locales compatibles.

<p align="center">
  <img src="docs/images/fr/home.jpg" width="100%" alt="Écran d'accueil : une rangée de jaquettes, Minecraft sélectionné">
</p>
<table>
  <tr>
    <td width="33%"><img src="docs/images/fr/guide.jpg" alt="Menu Guide par-dessus un jeu en pause"></td>
    <td width="33%"><img src="docs/images/fr/quick-menu.jpg" alt="Réglages rapides par-dessus un jeu"></td>
    <td width="33%"><img src="docs/images/fr/launch.jpg" alt="Écran de lancement d'un jeu avec sa jaquette"></td>
  </tr>
  <tr>
    <td align="center"><b>Menu Guide</b>, jeu en pause</td>
    <td align="center"><b>Réglages rapides</b> en jeu</td>
    <td align="center"><b>Lancement</b> d'un jeu</td>
  </tr>
</table>

<sub>Interface réelle, rendue avec des données d'exemple. Les jaquettes et images de jeux
appartiennent à leurs éditeurs respectifs ; aucun jeu n'est fourni avec le projet.</sub>

## Sommaire

- [Ce que vous pouvez faire](#ce-que-vous-pouvez-faire)
  - [Écran d'accueil & navigation](#écran-daccueil--navigation)
  - [Lancer, mettre en pause et reprendre](#lancer-mettre-en-pause-et-reprendre)
  - [Bibliothèque & sources](#bibliothèque--sources)
  - [Barre d'état & profil](#barre-détat--profil)
- [Contrôles](#contrôles)
- [Installation](#installation)
- [Configuration (config.toml)](#configuration-configtoml)
- [Dépannage rapide](#dépannage-rapide)
- [Développement & tests](#développement--tests)
- [Documentation](#documentation)

> Cible principale : PC salon Debian 12 (Sway, session kiosk) et **Legion Go**
> (Bazzite / gamescope). Ce n'est ni un frontend d'émulation ni un media center :
> c'est un hub simple pour lancer et reprendre vos jeux et applications.

---

## Ce que vous pouvez faire

### Écran d'accueil & navigation
- **Interface lisible du canapé** : thème sombre graphite, polices embarquées
  (**Plus Jakarta Sans** et **JetBrains Mono**), icônes **Lucide**, échelle
  automatique selon la hauteur d'écran et réglage manuel de **75 % à 150 %**
  (*Paramètres › Apparence › Taille de l'interface*).
- **Micro-animations de console** : la tuile ou le bouton du dock visé se
  soulève, l'élément validé s'enfonce un instant, le curseur rebondit contre un
  bord, les pages, menus et panneaux entrent en fondu ou en glissant (150 à 260
  ms, sans jamais retarder la manette). *Paramètres › Apparence › Animations de
  l'interface* les coupe toutes ; l'option d'accessibilité du système les coupe
  aussi.
- **Rangée *Tout* & filtres sur l'accueil** : par défaut, l'accueil affiche une
  seule rangée *Tout* regroupant toutes les applications (*Paramètres › Accueil
  › Filtres sur l'accueil* est désactivé par défaut). L'activer
  rétablit le cycle **L/R** par source (*Tout* → *Favoris* → *Apps*,
  *Émulation*…), toujours ouvert sur *Tout*. En mode dossiers, *Accueil* montre
  déjà tout.
- **Favoris (Y)** : épinglez vos tuiles préférées dans une rangée *Favoris*,
  juste après *Tout*.
- **Dernier lancement** : les rangées placent par défaut les applications les
  plus récentes en premier (désactivable via *Ordre des tuiles* → *Configuration*).
  L'historique est stocké dans `$XDG_STATE_HOME/switch-launcher/history.json`.
- **Temps de jeu** : la ligne *Dernier lancement* ajoute le temps cumulé de
  cette application (« 25 min jouées », « 1 h 30 jouées », heures entières à
  partir de 10 h ; rien sous une minute). Seul compte le temps où elle tourne à
  l'écran : ni le démarrage, ni la pause, ni une session laissée à l'accueil,
  ni la veille. Stocké dans `$XDG_STATE_HOME/switch-launcher/play_time.json`,
  enregistré à chaque pause et fin, et toutes les 5 min en jeu.
- **Consommation par jeu** : sur batterie, un relevé par minute avec le jeu à
  l'écran, moyenné par TDP (ou mode) et limite d'images. Après 5 min, *Options ›
  Informations* affiche la consommation de toute la machine, l'autonomie d'une
  batterie **pleine** à ce rythme, la charge GPU et la luminosité moyenne
  (« TDP 10 W · 40 FPS : 14 W · environ 3 h 37 · GPU 99 % · écran 50 % »), pour
  les trois réglages les plus joués. Une moyenne porte sur 5 h de jeu environ.
  Ces mesures donnent aussi l'**estimation** affichée sous les curseurs de
  puissance (« ≈ 14 W · 2 h 10 restantes »), dans le menu rapide et dans
  *Paramètres › Énergie & écran* ; rien ne s'affiche avant une première mesure.
  Stocké dans `$XDG_STATE_HOME/switch-launcher/energy_log.json`.
- **Dossiers** : regroupez vos applications par source (*Steam*, *Émulation*,
  *Jeux PC*, *Applications*, *Mes ajouts*) depuis *Paramètres › Accueil*. La
  forme des tuiles s'y règle aussi (*Forme des tuiles*).
- **Tous les logiciels** : au-delà de la limite de rangée (**12** par défaut,
  réglable de 6 à 100), la tuile *Tous les logiciels* (ou la pastille
  *Bibliothèque* du dock) ouvre tout le catalogue filtrable avec **L/R**,
  triable avec **+** (récent, A–Z, Z–A, plus joués) et cherchable avec **−** (clavier
  virtuel ; **B** efface d'abord la recherche avant de quitter).
  La tuile montre jusqu'à trois jaquettes (d'abord des jeux absents de la
  rangée) et, dans son dernier quart, le nombre de logiciels.
  Dossiers et *Tous les logiciels* s'affichent en grille, d'un bord à l'autre,
  d'au moins **5** colonnes (*Colonnes de la grille*, de 3 à 10), par rangées
  entières : les tuiles rétrécissent un peu quand cela fait tenir une rangée de
  plus, et la largeur ainsi libérée prend des colonnes en plus. Le titre de la
  tuile sélectionnée
  tient sur la largeur de la carte, en 2 lignes au plus. Rangée et grille sont
  alignées sur les bords du contenu des barres haute et basse (même retrait) ;
  la barre haute ne répète pas le nom du dossier ouvert, le fil d'Ariane du
  pied de page suffit.
- **Retour visuel & sonore** : écran de lancement plein écran — jaquette nette
  au centre sur sa copie floutée (ou couleurs de la jaquette générée), titre,
  barre de progression (elle s'arrête 12 s après que l'application a pris
  l'écran ; horloges et images animées s'arrêtent aussi, rien n'est dessiné
  derrière le jeu), résumé du profil de
  performance avec l'autonomie estimée quand elle est disponible, rappels **B** / **Y**
  (tactiles). **B** abandonne le lancement, y compris pendant l'attente du
  client Steam ;
  notifications claires en bas d'écran (succès / erreur, 4 s ; les échecs sont
  dits en une phrase traduite, le détail va dans le journal) et effets sonores
  synthétisés dont un carillon de démarrage (désactivables et réglables via
  *Volume des effets* dans *Paramètres › Audio*).

### Lancer, mettre en pause et reprendre
- **Menu Guide** : met en pause une application locale `pausable` et ouvre un
  panneau à gauche (jaquette, durée de pause et de session) : *Reprendre*,
  *Retour au launcher* (jeu gardé en pause), *Changer de jeu* (les 3 derniers
  lancés ; le jeu en cours est fermé après confirmation, un seul reste en
  mémoire), *Profil du jeu* (aussi sur **Y**), *Mettre en veille* et *Fermer le
  jeu* (avec confirmation).
- **Session conservée** : revenir à l'accueil laisse l'application en pause en
  première tuile (*En pause*). Lancer une autre application demande d'abord
  confirmation (*Annuler* sélectionné par défaut).
- **Isolation de processus & protection mémoire (Linux)** : les jeux locaux
  (hors Steam/Flatpak) démarrent directement dans un scope utilisateur systemd
  transitoire via `systemd-run --user --scope` (`Delegate=yes`,
  `OOMPolicy=kill`, `TimeoutStopSec=5s`, lié à l'unité du launcher),
  supprimant toute fenêtre de course avant l'adoption cgroup (repli automatique
  sur `setsid` + adoption si `systemd-run` est absent). Une limite automatique
  `MemoryHigh` (~85 % de la RAM totale sur les machines ≥ 6 Gio, couplée à
  `OOMPolicy=kill`) contient les fuites mémoire/GTT d'un jeu au lieu de figer
  gamescope ou le launcher. La fermeture forcée tente d'abord `cgroup.kill`
  atomique côté noyau, puis `StopUnit` via D-Bus pour les scopes du launcher,
  puis `SIGKILL` POSIX en dernier recours.
- **Menu Alimentation** : *Veille*, *Redémarrer* et *Éteindre* (avec
  confirmation pour les deux dernières).
- **Extinction de l'écran (session de jeu gamescope)** : à l'accueil, sans
  application au premier plan, l'écran s'atténue puis s'éteint après le délai de
  *Paramètres › Énergie & écran › Extinction de l'écran* (atténuation 30 s avant). La
  console se met en veille après *Veille automatique* (*Jamais*, `15` min par
  défaut ou `30` min, sur batterie seulement), y compris si on la débranche une
  fois l'écran éteint. Le menu Guide ouvert sur un jeu en pause n'empêche pas
  l'extinction. L'appui qui rallume un écran éteint ne fait
  rien d'autre ; pendant l'atténuation, les commandes agissent normalement. Une
  session conservée *En pause* n'empêche pas l'extinction. Ailleurs (Sway, KDE,
  gamescope imbriqué, Windows, macOS), le système gère son écran et le réglage
  n'est pas affiché.
- **LEDs des joysticks (Legion Go)** : *Paramètres › Manettes › LEDs des
  joysticks* bascule entre *Désactivé*, *Couleur d'accentuation* (synchronisée
  sur `accent`) et *Blanc*. Affiché uniquement si
  `/sys/class/leds/go:rgb:joystick_rings` est présent.
- **Vibration des manettes (Legion Go)** : *Paramètres › Manettes ›
  Vibration* choisit entre *Désactivé*, *Faible*, *Moyenne* et *Élevée*
  (`rumble_intensity`). Affiché uniquement si
  `/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity` est présent
  (écriture accordée par `deploy/udev/99-switch-launcher-legion-go.rules`).
- **Sortie audio** : quand PipeWire expose au moins deux sorties (y compris les
  sinks filter-chain `[Audio/Sink]` comme `Legion GO`), le menu rapide affiche
  la ligne *Sortie audio* pour basculer avec **Gauche/Droite**. Chaque sortie
  porte le nom de ce qu'elle est (*Haut-parleurs*, *Casque*, *HDMI /
  DisplayPort*, *Bluetooth*, *Audio USB*) avec son icône, et dessous le nom de
  l'écran ou de l'appareil quand il en a un (lu avec `pw-dump`). Le dernier
  volume choisi par sortie est mémorisé et rétabli au retour sur celle-ci.
- **Capture d'écran** : le bouton capture d'écran (`ui_screenshot`) enregistre
  un PNG dans `~/Pictures/switch-launcher/` via `grim` et affiche un toast de
  confirmation.
- **Limite de charge** : *Paramètres › Énergie & écran › Limite de charge* arrête la
  charge avant 100 % pour préserver la batterie ; la couper pour une charge
  complète. La machine fixe le niveau (non réglable sur la Legion Go) et retient
  elle-même le choix : rien ne va dans `config.toml`. Affichée seulement si
  UPower peut limiter la batterie.
- **Bouton Bureau (Bazzite)** : pastille du dock pour basculer vers KDE via
  `steamos-manager` (affichée uniquement si disponible).
- **Bouton Steam Big Picture** : pastille du dock qui ouvre l'interface plein
  écran de Steam, affichée si `steam` est installé, si un compte y est connecté
  sur cette machine et si la source *Steam* est active (`source_steam`). Le
  bouton **Guide** y ouvre le menu Guide sans mettre Steam en pause ; fermer le
  logiciel demande à Steam de quitter.
- **Menu rapide (Legion Go)** : panneau à droite avec trois onglets (**L/R**
  pour basculer entre *Réglages*, *Graphismes* et *Performance*) ; le jeu
  continue derrière. La luminosité, le volume et les réglages CPU/performance
  globaux (dont boost CPU, SMT et cœurs CPU) sont enregistrés dans
  `~/.local/state/switch-launcher/` et rétablis au démarrage après un
  redémarrage.
  - *Réglages* : jauges de luminosité (grisée quand un écran externe est
    branché : seule la dalle interne se règle) et de volume, sortie audio ; tuiles
    **Wi-Fi**, **Bluetooth** et **Avion** (**A** bascule ; activer le mode
    avion demande un second appui sur **A** dans les 4 s pour éviter de couper
    le Bluetooth par erreur ; avion = toutes les radios coupées) et une ligne
    **WireGuard** (← / → : *Désactivé* ou un tunnel, un seul à la fois) ;
    tuiles **Mode nuit**, **Microphone**, **Pavé tactile** et **Gyroscope**
    (les deux dernières avec InputPlumber seulement ; choix mémorisé et remis
    après une veille ou un redémarrage) ; **Clavier virtuel** quand une
    application tourne sous Gamescope (ouvre le clavier à la manette en overlay
    sans mettre l'appli en pause et y injecte directement les frappes via X11
    XTest) ; puis les options épinglées depuis la configuration de jeu.
  - *Graphismes* : une micro-barre « Pipeline » résume la chaîne active
    (`OptiScaler → MAKO`) et chaque moteur détecté (**MAKO** et **OptiScaler**)
    s'ouvre en dépliant exclusif avec sous-titre de rôle et pastille d'état
    (ouvrir l'un replie l'autre en 1 ligne résumée), exposant les réglages sans
    passer par la touche clavier `Inser` : upscaler, ratio de rendu, netteté
    RCAS, gén. d'images, mise à l'échelle sortie, CAS, biais mipmap, menu
    OptiScaler et *Afficher les FPS* (les changements d'`OptiScaler.ini`
    s'appliquent au prochain lancement, avec mise à jour par section préservant
    commentaires et clés tierces). En dessous, le filtre *Image* de Gamescope
    (FSR, NIS…) avec sa netteté (0 à 20, 20 = le plus net ; avec FSR ou NIS
    seulement), *Stats* (mangoapp) et *HDR*.
  - *Performance* : le profil modifié (par défaut ou du jeu), les mesures en
    direct, puis le *Mode* (Éco, Équilibré, Perf, Perso), la puissance (TDP ;
    la régler passe tout seul en *Perso*), la limite d'images/s et la fréquence
    d'écran. Seules les limites que l'écran tient exactement sont proposées
    (30, 48, 60, 72 et 144 sur la Legion Go). La fréquence d'écran suit la
    limite : la plus basse fréquence de l'écran qui en est un multiple, sinon
    la plus basse qui suffit, la plus haute sans limite ; sur la Legion Go, 60
    Hz pour 30 et 60, 144 Hz pour 48, 72, 144 et *Illimité*. Quand la limite
    demande une fréquence plus coûteuse que la plus basse, elle est écrite à
    côté (« 48 IPS · 144 Hz »). Remettre la limite
    à la valeur héritée retire aussi la fréquence qu'elle avait amenée. Même
    règle dans la configuration de jeu et les *Paramètres*.
  - ***Optimiser ce jeu*** (en jeu) cherche la puissance la plus basse qui tient
    la limite d'images : choisir la limite, appuyer sur **A**, fermer le menu et
    jouer quelques minutes une scène exigeante. Le launcher baisse le TDP de 2 W
    en 2 W (environ 40 s par essai), garde le plus bas qui tient 95 % de la
    cadence et l'enregistre dans le profil du jeu. **A** de nouveau arrête et
    rétablit les réglages d'avant ; ouvrir un menu recommence l'essai en cours.
    Sans limite d'images, la cadence de départ sert de référence. Demande une
    session gamescope qui publie ses images par seconde (`$GAMESCOPE_STATS`),
    sinon la ligne est grisée.
  - ***Pour tenir plus longtemps*** : sur batterie et en jeu, deux conseils au
    plus d'après les réglages et les mesures (pas de limite d'images, écran à
    144 Hz, processeur graphique peu occupé, luminosité haute). Rien n'est
    changé tout seul.
  - Toujours sur *Performance*, sous *Avancé (CPU & GPU)* : horloge GPU
    manuelle (conserve la borne haute observée et remonte silencieusement au
    plancher matériel si `amdgpu` refuse une valeur manuelle plus basse), boost
    CPU, SMT et ombrage demi-taux. *Plus de réglages* déplie les cœurs CPU, la
    préférence d'énergie (EPP, `amd_pstate_epp`) et le mode gyroscope.
  - Les mesures se rafraîchissent chaque seconde uniquement quand l'onglet
    *Performance* est affiché : CPU global et par cœur, température CPU, GPU %,
    fréquence MHz, température et VRAM (combinant VRAM statique et GTT sur les
    APU AMD en mode BIOS *Auto*), RAM système, puissance APU (W),
    puissance batterie (`EnergyRate` UPower), ventilateur (RPM). En jeu, elles
    ajoutent ce que le jeu consomme : *Processeur* (part de tous les cœurs, 0 %
    pour un jeu en pause) et *Mémoire* (cache de fichiers récupérable non
    compté). Un chiffre que le système ne tient pas est absent.
  La bascule *Menu rapide complet par défaut* de *Paramètres › Apparence*
  (`quick_menu_complete`) ouvre le menu avec les réglages experts déjà dépliés.
- **Configuration des jeux (4 catégories)** : vue à deux colonnes
  (*Performance*, *Affichage et graphismes*, *Manette et gyro* si supporté, et
  *Résumé* en mode par jeu) partagée entre les réglages globaux et les
  surcharges par jeu. *Résumé* liste uniquement les réglages personnalisés
  actifs par rapport au profil global avec un bouton *Tout réinitialiser sur
  le global* ; *Affichage et graphismes* signale discrètement les conflits
  (FSR Gamescope + OptiScaler, ou génération d'images MAKO + OptiScaler).
  **L/R** changent de catégorie, **→/A** entrent dans le contenu, **←/→**
  ajustent, **Y** épingle (global) ou réinitialise la ligne (par jeu), **+**
  ouvre l'aide et **B** revient à la barre latérale ou ferme la page. **↑** depuis
  la première catégorie ou la première ligne mène aux profils, **↓** y revient.
- **Réglages matériels & limite VRAM (*Configuration de jeu › Performance*)** :
  - *Auto-TDP* (avec *Puissance min Auto-TDP*, 8 W par défaut) : ajuste le TDP
    en direct pendant le jeu pour tenir la limite d'images (montée rapide en
    cas de chute, baisse prudente après stabilisation, pause dans les menus et
    cession immédiate lors d'un réglage manuel du TDP).
  - *TDP AMD 3 niveaux & limite thermique* : *Plafonner les pics de TDP*
    (SPL+2 W / SPL+5 W), *Boost lent (sPPT)*, *Boost rapide (fPPT)* et *Limite
    thermique* (*Automatique* par défaut, 65–95 °C à partir de 85 °C une fois
    activée) via `lenovo-wmi-other` (`firmware-attributes`) ou repli
    `ryzenadj`.
  - *Bornes d'horloge CPU & GPU* : *Fréquence CPU max* (`scaling_max_freq`) et
    plancher *Fréquence GPU min* en mode horloge GPU manuelle
    (`pp_od_clk_voltage`, repli `steamos-manager`).
  - *Limite VRAM personnalisée* (*Automatique* ou 2–12 Go, 6 Go par défaut une
    fois activée) : injectée au lancement via `DXVK_CONFIG`
    (`dxgi.maxDeviceMemory` / `dxgi.maxSharedMemory`) et `override_vram_size`
    (Mesa/RADV), avec prise en charge Flatpak (`--env=`) tout en laissant
    priorité à `customEnv`.
  - L'accès sysfs sans root sur la Legion Go est accordé par
    `deploy/udev/99-switch-launcher-legion-go.rules`.
- **Profil par jeu** : en jeu, chaque réglage s'applique tout de suite et
  s'enregistre dans le profil de ce jeu ; depuis l'accueil, dans le profil par
  défaut (`perf_profiles.json`). Le profil du jeu s'applique au lancement
  (l'écran de lancement le résume, **Y** ouvre ses réglages dès que le jeu
  tourne). Sur l'accueil, un mode économie transitoire plafonne l'écran à
  **60 Hz** et le TDP à **8 W** (si supporté) sans modifier le profil par défaut
  enregistré ; tout réglage manuel dans le menu rapide sur l'accueil est
  respecté jusqu'au retour suivant, et les jeux retrouvent toujours leur profil
  complet ou la valeur de base. **X** réinitialise le jeu.
  Un réglage que la machine ne propose pas est masqué, un réglage bloqué dit
  pourquoi. La fréquence d'écran et le half-rate shading ont leur ligne quand la
  machine les propose.
- **Heure et batteries en jeu** : les deux panneaux affichent l'heure, la
  batterie des manettes et celle de la machine avec le temps restant.
- **Alerte de batterie faible & mode éco automatique** : seuil réglable dans
  *Paramètres › Énergie & écran › Alerte batterie faible* (*Désactivé*, ou **5
  % à 25 %** par pas de 5 %, 15 % par défaut ; plus une alerte critique à 5 %
  si le seuil est supérieur), et un réglage dédié *Alerte batterie faible
  manette* (*Désactivé*, ou **5 % à 25 %** par pas de 5 %, 25 % par défaut,
  également disponible sur un PC sans batterie machine) lorsqu'une manette
  devient faible — visible par-dessus le jeu sans le mettre en pause ni lui
  prendre les commandes. *Paramètres › Énergie & écran › Mode éco automatique*
  (activé par défaut) plafonne aussi le TDP (8 W par défaut), la limite
  d'images/s (30 FPS par défaut) et la fréquence (60 Hz) en jeu sous le seuil
  choisi (30 % par défaut), coupe le boost CPU et baisse la luminosité (50 % au
  plus par défaut), sans modifier les profils enregistrés ; brancher la console
  rend la main. Un réglage changé à la main dans le menu rapide l'emporte, dans
  ce jeu seulement.
- **Choix d'autonomie** : *Paramètres › Énergie & écran › Ce qui compte le plus*
  règle d'un coup les plafonds sur batterie, le mode éco, l'extinction, la
  veille et les LEDs : *Autonomie max* (8 W, 60 Hz, éco à 6 W), *Équilibré* (les
  valeurs par défaut) ou *Performance* (20 W, 144 Hz). *Personnalisé* s'affiche
  dès qu'une valeur s'en écarte. **+** explique chaque ligne de cette page.
- **Dalle économe** : *Économie de rétroéclairage* (0 à 4) baisse le rétroéclairage
  de la dalle interne sur batterie en compensant l'image (`panel_power_savings`
  d'amdgpu) ; les couleurs perdent en fidélité aux niveaux hauts. Rien n'est
  écrit tant qu'on n'y a pas touché ; la ligne est masquée sans ce matériel, ou
  sans la règle udev qui en donne l'écriture
  (`deploy/udev/99-switch-launcher-legion-go.rules`, à copier dans
  `/etc/udev/rules.d/`). Après un passage par le Bureau KDE, le noyau peut
  refuser le réglage jusqu'au redémarrage : le launcher le signale.
- **Résolution de rendu** (*Configuration de jeu › Affichage et graphismes*) :
  un jeu Steam dessine en 100, 75 ou 50 % de l'écran (2560 × 1600, 1920 × 1200
  ou 1280 × 800 sur la Legion Go) et gamescope agrandit l'image, de préférence
  avec le filtre FSR. Pris en compte au prochain lancement, rendu à l'écran à la
  fin du jeu. Les autres jeux gardent la taille de l'écran.
- **Centre Manettes & Bluetooth** : la page *Manettes* (depuis le dock ou
  *Paramètres › Manettes*) liste les manettes connectées (intégrée, Bluetooth et
  USB, avec pastille de batterie) et gère l'appairage **Bluetooth** via BlueZ
  (activer le Bluetooth, rechercher des manettes, appairer et connecter,
  déconnecter, oublier — avec un agent BlueZ `NoInputNoOutput` intégré pour que
  l'appairage fonctionne en session Gamescope dédiée sans environnement de
  bureau). **← / →** passent des manettes aux appareils Bluetooth
  affichés à côté, **↑ / ↓** parcourent une colonne. **X** lance ou arrête la
  recherche, **Y** oublie un appareil (après confirmation). Sous InputPlumber (Legion
  Go), les manettes externes Bluetooth/USB fonctionnent en parallèle de la
  manette intégrée (entrées hybrides avec isolation synchronisée), l'onglet
  *Manette* d'un jeu propose une bascule **Navigation clavier** (désactivée par
  défaut : D-pad et stick gauche → flèches, **A** → Entrée, **B** → Échap pour
  les applis pilotées au clavier), les boutons
  spéciaux Legion sont routés exclusivement vers D-Bus sans fuite vers les jeux,
  et le remapping du bouton Guide est masqué lorsque le backend ne supporte pas
  l'apprentissage.

- **Connexions** (*Paramètres › Connexions*, Linux) :
  - Interrupteurs *Wi-Fi* et *Bluetooth*, les mêmes que dans le menu rapide ;
    **← / →** passent de l'un à l'autre.
  - *Réseaux Wi-Fi* : les réseaux à portée, celui en service puis les
    enregistrés d'abord. **A** connecte (le mot de passe se tape au clavier
    virtuel, un mot de passe refusé n'est pas gardé), **Y** oublie. Les
    réseaux masqués, WEP ou à identifiant (entreprise, eduroam) ne sont pas pris
    en charge.
  - La page d'un réseau enregistré s'ouvre avec **A** sur celui en service,
    **X** sur les autres : *Déconnecter* ou *Connecter*, *Bande*, *Rester sur
    cette borne*, *Oublier*, puis puissance du signal, fréquence et canal,
    vitesse de connexion, sécurité, adresse IP, passerelle, serveurs DNS et adresse MAC (ce qui n'est
    connu qu'une fois connecté apparaît alors). *Bande* garde le réseau sur 2,4,
    5 ou 6 GHz, selon la carte Wi-Fi, au lieu d'*Automatique* : utile si la
    connexion se coupe quand la console change de bande. Le réseau en service
    est rejoint aussitôt ; si la bande ne marche pas, la précédente est
    rétablie.
    *Rester sur cette borne* garde celle en service, parmi celles qui partagent
    le nom du réseau : la console n'en cherche plus de meilleure, une recherche
    qui peut causer des saccades ou couper la connexion en jeu. **+** l'explique.
    À désactiver si vous changez de pièce ou de box.
  - *Appareils Bluetooth* : rechercher, appairer, connecter, déconnecter et
    oublier tout appareil, casque compris ; mêmes actions que dans *Manettes*.
  - *WireGuard* : *Importer une configuration…* choisit le fichier `.conf` de
    votre VPN. Son nom devient celui du tunnel (15 caractères au plus, sans
    espace). **A** connecte ou déconnecte un tunnel, **Y** le supprime. Un tunnel
    importé se connecte aussitôt, puis à chaque démarrage de la machine.
    *Importer depuis un téléphone…* affiche un QR code : scannez-le avec un
    téléphone connecté au même réseau, puis choisissez le fichier `.conf` ou
    collez son contenu sur la page qui s'ouvre. La console affiche le serveur et
    demande confirmation avant d'ajouter le tunnel. Le lien sert une seule fois,
    pendant 2 minutes. La configuration, clé privée comprise, traverse le réseau
    local sans chiffrement (HTTP) : évitez un Wi-Fi public.

  Les réseaux Wi-Fi et les tunnels sont gardés par NetworkManager, pas par le
  launcher ; sans lui, les listes l'indiquent.

### Bibliothèque & sources
- **Jeux PC (dossiers locaux)** : ajoutez vos dossiers dans *Paramètres › Bibliothèque ›
  Dossiers locaux › Dossiers de jeux* (une page avec
  *Ajouter un dossier…* et vos dossiers ; retirer demande confirmation). Détection automatique des exécutables (Linux ELF / scripts
  `#!`, `.AppImage`, `.exe` via `exe_runner` — laissé vide (*Automatique*),
  `umu-run` est utilisé automatiquement s'il est dans le `PATH` avec un préfixe
  Wine isolé par jeu et l'éligibilité FSR 4, avec repli sur `wine`, et choix
  manuel toujours possible dans *Paramètres › Bibliothèque* ou `config.toml` —
  et `.app` sur macOS) et des jaquettes locales (`cover`, `poster`, `boxart`,
  `folder`, nom du jeu, `icon`).
- **Applications ajoutées à la main** : *Paramètres › Applications* liste vos
  applications (vignette, nom, commande). *Ajouter une application…* propose
  dans une seule liste les Flatpak, les entrées du bureau (`.desktop`) et les
  programmes (`.exe` si `exe_runner` est réglé ou détecté automatiquement via
  `umu-run`/`wine`, `.AppImage`) trouvés dans
  `~/Games`, `~/Applications`, vos téléchargements et votre bureau. **A** ajoute
  sans quitter la liste ; ce qui a déjà sa tuile est signalé. Pour le reste,
  *Choisir un fichier…* (**Y**, ou dernière ligne) ouvre le navigateur : fichier
  exécutable ou `.desktop`. **A** sur une application ouvre sa page :
  - *Lancement* : bouton **Lancer** direct depuis la fiche (pratique si
    l'appli est masquée de l'accueil), fichier (le remplacer change aussi nom,
    commande et dossier), commande, arguments (`"deux mots"`, `\` pour
    échapper ; aucun shell), dossier de travail (**Y** l'efface), plein écran
    (Sway seulement) ;
  - *Infos du jeu* (sous-menu) : **Jaquette** (recherche en ligne, **Y**
    réinitialise), **Image de fond** (recherche de bannière, **Y** retire) et
    **Identifiant du jeu** (ID Steam / SteamGridDB, utilisé automatiquement
    pour la recherche de jaquette et de fond) ;
  - *Identité* : nom, sous-titre, badge (au clavier virtuel) ;
  - *Comportement* : bouton Guide (*Ouvre le menu Guide*, *Revient à
    l'accueil* ou *La ferme*) et, si le menu s'ouvre, ce que devient
    l'application (*La met en pause*, *La laisse affichée* pour le streaming,
    *La laisse jouer derrière* pour la musique) ;
  - *Suppression* : après confirmation ; le fichier n'est pas supprimé.
- **Applications installées (Linux, hors ligne)** :
  - **Steam** : lecture des manifestes locaux et jaquettes du cache ; Steam
    n'est démarré qu'au lancement d'un jeu. Démarré par le launcher, il est
    refermé 5 s après la fin du jeu (`close_steam_after_game`), sauf si un
    autre jeu Steam est lancé entre-temps ; s'il tournait déjà, il reste ouvert.
  - **Flatpak** & **entrées `.desktop`** : détection automatique sans doublon.
  - **Émulation (EmuDeck)** : ROMs Nintendo Switch (`~/Emulation/roms/switch/`)
    lancées via Ryujinx si présent (jaquettes téléchargées une seule fois dans
    `~/.local/share/switch-launcher/covers/switch/`). Tant que cette source
    liste des jeux, les entrées Flatpak et `.desktop` de Ryujinx (EmuDeck
    compris) sont masquées dans *Applications* ; une entrée ajoutée à la main
    reste.
- **Graphismes** (*Paramètres › Perfs & profils jeux › Graphismes*, Linux) :
  les systèmes qui s'ajoutent aux jeux, chacun avec ses options. **+** ouvre
  une bulle d'aide sur une ligne. Chaque système affiche *Détecté*, *Non
  installé* ou *Non configuré*, et l'aide dit quoi faire.
  - **FSR 4** : remplace FSR 3.1 dans les jeux Windows lancés par `umu-run`,
    avec un indicateur à l'écran pour vérifier qu'il est actif.
  - **MAKO** ([génération d'images](https://github.com/eugeniosegala/MAKO), à
    installer soi-même) : une **cible** (60, 90, 120, 144 FPS ou la fréquence de
    l'écran) ou un **multiplicateur** (×2, ×3, ×4), changeable en jouant.
  - MAKO couvre les jeux de vos dossiers, les applications Windows ajoutées à
    la main (`.exe` / Wine / Proton, quelle que soit la position de l'argument)
    et les émulateurs (choisir Vulkan dans l'émulateur). Les applications
    **Flatpak** aussi, une fois l'[extension Flatpak de MAKO](https://github.com/eugeniosegala/MAKO/blob/main/engine/docs/FLATPAK-GUIDE.md)
    installée et *Aussi dans les applications Flatpak* activé ; leurs
    permissions ne sont pas modifiées.
  - **Jeux Steam** : *MAKO dans les jeux Steam* et *FSR 4 dans les jeux Steam*
    (coupés par défaut, à choisir plutôt jeu par jeu). Le launcher ajoute alors
    `steam-run <appid>` devant `%command%` dans les options de lancement du jeu,
    sans toucher aux vôtres. Il l'écrit au lancement si Steam est fermé, après
    une copie du fichier, et la retire au lancement suivant une fois le réglage
    coupé. FSR 4 demande que le jeu utilise GE-Proton. À éviter dans les jeux en
    ligne (anti-triche).
  - Les entrées `.desktop` ne sont pas touchées.
  - Dans le profil global, **Y** ajoute une option au **menu rapide** (ou l'en
    retire). En jeu, elle s'y
    règle pour ce jeu seulement ; depuis l'accueil, pour tous.
- **Options de tuile (X)** : *Jouer*, *Profil du jeu (perfs & graphismes)*,
  *Ajouter aux favoris*, *Détails techniques* (enrichis avec les métadonnées
  récupérées si disponibles), *Retirer de la liste* (ajoute l'id dans
  `hidden_entries`) et *Fermer le logiciel* (si en cours). *Paramètres ›
  Applications* liste **toutes** les entrées du launcher (applications manuelles
  et jeux auto-détectés Steam, Flatpak, émulation, dossiers locaux) : chaque
  titre permet de chercher une jaquette en ligne (*Chercher une jaquette en
  ligne* : Steam Store sans clé API, plus SteamGridDB quand
  `steamgriddb_api_key` est renseignée dans *Paramètres › Bibliothèque* ; **X**
  modifie la requête par titre, AppID Steam `480490` / `steam:480490`, ou
  `sgdb:<id>`), d'associer directement un *ID fournisseur (Steam / SGDB)* pour
  mettre à jour les métadonnées (`game_metadata.json`) et la bannière hero
  (`heroes/`), d'épingler/masquer la tuile ou d'ouvrir son profil de
  performance. Sur l'accueil, le libellé *Local* inutile est masqué ; quand des
  métadonnées sont en cache, la bande de titre (strictement sur 1 ligne) affiche
  `Genre · Année · ★ Score · Temps de jeu`, la bande basse dédiée affiche un
  synopsis lisible sur 2 lignes (sans jamais mordre sur les jaquettes), et un
  fond dynamique hero animé tout en douceur s'affiche en l'absence de fond
  d'écran personnalisé.

### Barre d'état & profil
- **Profil** : l'accueil ne montre que l'avatar. *Paramètres › Profil* réunit le
  nom (`user_name`, saisi au clavier virtuel), l'avatar (initiale
  colorée ou image choisie dans *Paramètres › Profil › Choisir une image…*), et
  *Statistiques d'activité* (temps de jeu total, nombre de jeux joués, top 5 des
  plus joués et 5 derniers lancements issus de `play_time.json` et `history.json`).
- **Indicateurs** : icônes blanches sans cadre, à la taille de l'interface :
  tunnel WireGuard, réseau (filaire / Wi-Fi), Bluetooth, batterie des manettes
  sans fil, batterie machine, puis l'horloge (24 h / 12 h / masquée) et la date
  dessous. Ce qui est coupé ou hors ligne n'est pas affiché ; seul le chiffre
  d'une batterie faible passe en rouge. Toucher ces icônes ouvre le menu
  rapide. Chaque élément se règle dans *Paramètres › Accueil*, sous *Barre
  d'état et raccourcis*.
- **Informations système, mises à jour & diagnostic** : *Paramètres › Système ›
  Informations système* affiche en lecture seule la machine, le système, le
  noyau, l'uptime, le disque interne, le *Stockage externe* (carte microSD /
  USB, dédupliqué sous Bazzite/ostree, avec rescan automatique du catalogue et
  du stockage au branchement/retrait), la résolution et l'adresse IP.
  *Paramètres › Système › Mise à jour* cherche une version plus récente sur
  GitHub Releases, sur le canal de la ligne *Canal de mise à jour* (*Stable* ou
  *Bêta*), montre ses notes (**↑/↓** défilent, **A** installe, **B** annule),
  puis redémarre le launcher (avec confirmation préalable si un jeu est en
  pause, comme pour la pastille *Bureau*). Une vérification passive
  silencieuse, au plus toutes les 24 h, affiche une pastille discrète sur le
  bouton *Paramètres* du dock et sur la catégorie *Système*. Fonctionnement et
  retour arrière : §*Mises à jour*. *Paramètres › Système › Diagnostic et
  secours* propose un lecteur de *Journal* (`launcher.log`, filtrable par
  niveau et domaine), un bilan *État du système* (InputPlumber, compositeur,
  NetworkManager, UPower, `umu-run`, MAKO, cgroup mémoire, stockage, plus une
  section *Modules et capacités* résumant les fonctionnalités et backends
  détectés ; un service en marche est indiqué *Actif*) et des actions de
  secours à la manette (*Réinitialiser la manette*, *Relancer le Wi-Fi*,
  *Forcer l'arrêt de Steam*, *Sauvegarder la configuration* / restauration via
  `ConfigBackupService`). *Extinction de l’écran*, *Veille automatique*,
  *Minuterie de veille* (compte à rebours avant mise en veille), *Mode dock
  intelligent*, *Limite de charge*, *Alerte batterie faible*, *Mode éco
  automatique* (qui passe aussi
  l'EPP en `power` si disponible) et *Profil secteur / batterie* sont dans
  *Paramètres › Énergie & écran* (catégorie masquée automatiquement si la
  machine n'expose aucune de ces capacités). Le profil secteur / batterie fixe
  le TDP et la fréquence sur
  secteur (25 W, 144 Hz) ; sur batterie, ce sont des **plafonds** (10 W, 60 Hz
  par défaut) : un jeu réglé plus bas (ou
  en mode *Éco*) garde sa valeur. *Paramètres › Manettes* permet aussi de
  choisir la *Manette virtuelle* (`Xbox 360` ou `DualSense` sous InputPlumber,
  sans doublon de périphérique virtuel ; le choix s'enregistre dans
  `controller_profiles.json`, le seul fichier écrit par l'interface ;
  `target_gamepad` de `config.toml` ne sert que de valeur par défaut tant que
  ce fichier n'en a pas), configurer le *Mode gyro* (Natif, Souris ou Stick
  droit en repli ; les réglages non pris en charge par InputPlumber 0.86.1 —
  activation, inversion Y et sensibilité stick — sont masqués automatiquement
  tout en conservant la sensibilité souris), continue d'afficher les batteries
  L/R détachables non appairées à un nœud d'entrée, et les overrides par jeu de
  cible/palettes arrière sont persistés dans `controller_profiles.json` et
  appliqués/restaurés automatiquement par session. *Configuration de jeu ›
  Performances › Avancé* expose aussi *Cœurs CPU* (nombre de cœurs logiques
  actifs) ; l'affinité CPU est automatiquement désactivée sur les jeux Steam.
  Les profils par jeu prennent aussi en charge un lanceur personnalisé
  (`customRunner`) et des variables d'environnement (`customEnv`).
  Les lectures/écritures matérielles de performance passent par une file
  séquentielle ré-entrante unique (`PerfProfileApplier`) pour éviter les
  courses et le scintillement. Les LEDs des joysticks signalent batterie faible
  (rouge), mode Éco Max et charge lorsqu'elles ne sont pas réglées sur
  *Désactivé*, et la vibration écrit aussi `EV_FF` / `FF_GAIN` sous Linux pour
  les manettes externes compatibles.

---

## Contrôles

| Entrée | Action |
|---|---|
| **← / →** (D-pad / stick) | Se déplacer dans la rangée ; maintenu, la direction se répète (400 ms puis toutes les 90 ms), dans le launcher uniquement |
| **↑ / ↓** | Passer des tuiles au dock (ou changer de rangée dans un dossier) |
| **A** | Valider / lancer / reprendre la session conservée |
| **B** | Revenir d'un niveau, sur l'élément d'où l'on vient / fermer un menu |
| **X** | Menu *Options* de la tuile (*Informations*, *Retirer*, *Fermer*) |
| **Y** | Épingler / détacher des favoris (ou afficher les dossiers cachés dans un navigateur de fichiers) ; dans le menu Guide, le menu rapide et pendant un démarrage : profil du jeu |
| **L / R** ou **+ / −** | Changer de section (depuis l'accueil, **−** ouvre directement la recherche dans la bibliothèque et annuler une recherche vide ramène à l'accueil ; dans le menu rapide, **L/R** basculent entre *Réglages* et *Performances* et **+ / −** ouvrent l'aide ; dans *Tous les logiciels*, **L/R** filtrent, **+** change le tri, **−** ouvre la recherche ; grand pas sur les réglages numériques des *Paramètres*) |
| **Guide** | Ouvrir le menu Guide (configurable et apprenable dans *Paramètres › Manettes*) |
| **Legion L / Legion R** (`F1` au clavier) | Legion Go (InputPlumber) : Guide / **Menu rapide** |
| **Volume + / −** | ±5 % du volume système (`wpctl`), rappelé par un petit indicateur en haut à gauche (idem pour la luminosité) |
| **Bouton power** (session de jeu Legion Go) | Mise en veille, même pendant un jeu. Ignoré 5 s après une mise en veille, pour que l'appui qui réveille la console ne la rendorme pas. Pas d'appui long : le bouton ACPI envoie appui et relâchement ensemble (le menu *Alimentation* reste dans le dock) ; tenu ~4 s, le firmware coupe la machine |
| **Tactile / souris** | 1er appui = sélectionner, 2e appui = **A** sur les tuiles d'accueil et les confirmations destructives ; 1 seul appui sur les tuiles toggle du menu rapide, *Avancé* et les catégories de la barre latérale des *Paramètres* ; glisser pour défiler ; les rappels **A/B/X/Y/L/R** sont cliquables |

Une direction mène à l'élément affiché de ce côté, et la direction opposée y
revient. Une touche sans effet joue le son de butée au lieu de rester muette.
Chaque catégorie des *Paramètres* s'ouvre sur la ligne où vous l'aviez laissée,
tant que vous ne quittez pas les *Paramètres*.

### Clavier virtuel

Un panneau en bas de l'écran pour saisir un texte à la manette (AZERTY si
l'interface est en français, sinon QWERTY ; couche de symboles pour les lignes
de commande, lettres accentuées en accès direct). Il prend toutes les touches
tant qu'il est ouvert (volume et bouton power exceptés). Il sert au nom du
profil, aux textes d'une application ajoutée et — depuis *Menu rapide ›
Réglages › Clavier virtuel* en session Gamescope — à saisir directement dans
une application en cours sans la mettre en pause (**+** / **OK** envoie Entrée
et ferme ; **B** ferme). En session Gamescope, il s'ouvre aussi automatiquement
lorsqu'un champ texte d'une application GTK ou Qt prend le focus (routé vers
IBus via `GTK_IM_MODULE=ibus` / `QT_IM_MODULE=ibus`, observé sur
`org.freedesktop.IBus.Panel`).

| Entrée | Action |
|---|---|
| **D-pad / stick** | Se déplacer sur les touches (la ligne boucle) |
| **A** | Frapper la touche (Maj : un appui = la prochaine lettre, deux = verrouillée) |
| **B** | Annuler : ferme sans rien changer |
| **X** | Effacer avant le curseur |
| **Y** | Espace |
| **L / R** | Déplacer le curseur dans le texte |
| **+** | Valider (**OK**) ; refusé si une valeur obligatoire est vide |
| **−** | Lettres ↔ symboles |
| **Tactile / souris** | Un appui frappe la touche |
| **Clavier physique** | La saisie va dans le texte ; **Retour arrière** / **Suppr** effacent, flèches et **Début** / **Fin** déplacent le curseur, **Entrée** valide, **Échap** annule |

Maintenus, le D-pad, **X**, **L** et **R** se répètent. Ouvrir le menu Guide ou
quitter les Paramètres ferme le clavier sans valider.

> 💡 **Astuce** : si une application utilise déjà le bouton Guide, configurez
> un **combo** (ex. View+Menu) ou un **appui long** dans *Paramètres › Manettes*.

### Paramètres › Applications et dossiers de jeux

| Entrée | Action |
|---|---|
| **A** sur une application | Ouvrir sa page |
| **B** sur une sous-page | Revenir à la liste, sur la même ligne |
| **L2 / R2** | Sauter plusieurs lignes, dans le navigateur de fichiers aussi |
| **Y** sur *Image* ou *Dossier de travail* | Retirer la valeur |
| **A** sur un dossier de jeux | Le retirer (après confirmation) |
| **L / R** | Changer de catégorie ; sans effet sur une sous-page, que **B** quitte |

### Paramètres › Perfs & profils jeux › Graphismes

| Entrée | Action |
|---|---|
| **A** | Basculer ou régler l'option ; sur un système absent, ouvrir l'aide |
| **+** / **−** | Bulle d'aide de la ligne (**B** la ferme) |
| **Y** | Profil global : ajouter l'option au menu rapide, ou l'en retirer ; profil d'un jeu : réinitialiser la ligne |

### Modifier un réglage

- **Interrupteur** (oui/non) : **A** le bascule tout de suite.
- **Valeur à plusieurs choix** (image de profil, langue, couleur, taille, forme
  des tuiles, extinction de l'écran, dossiers, ordre et nombre de tuiles,
  colonnes, horloge, volume) : **A** entre dans la ligne (ou dans le bloc des
  couleurs, parcouru aussi avec **↑ / ↓**), **← / →** changent la
  valeur, **A** enregistre, **B** annule. Les listes s'arrêtent à leurs deux
  bouts. Sur les nombres, **L / R** font un grand pas : ±10 (tuiles, colonnes),
  ±25 % (taille de l'interface, par pas de 5 %), ±20 % (volume, de 5 à 100 %
  par pas de 5 %).
- Une valeur écrite à la main dans `config.toml` hors de la liste s'affiche
  *Personnalisé* (ou sous son propre nom) et reste tant qu'on n'en valide pas
  une autre.

---

## Installation

> **Prérequis** : le SDK Flutter **≥ 3.47.0** (Dart **≥ 3.9.0**) et un
> compilateur C++ sont requis pour compiler (voir `pubspec.yaml`).

### Debian 12 + Sway (session kiosk)

1. **Installer les dépendances système** :
   ```bash
   sudo apt install \
     sway swaybg swayidle xwayland dbus-user-session seatd foot git \
     clang cmake ninja-build pkg-config libwayland-dev wayland-protocols \
     libegl-dev libgles-dev libx11-dev libxrandr-dev libxi-dev libxkbcommon-dev \
     libssl-dev libcurl4-openssl-dev libexpat1-dev \
     libavahi-client-dev libavahi-common-dev \
     libavcodec59 libavutil57 libswresample4 libsdl2-2.0-0 \
     libva2 libva-drm2 libva-wayland2 libva-x11-2 vainfo \
     mesa-va-drivers intel-media-va-driver \
     libdrm2 libgbm1 libegl1 libgles2 libevdev2 libudev1 \
     libasound2 libpulse0 dkms linux-headers-$(uname -r) \
     grim wtype
   # Optionnel pour lancer des jeux Windows (.exe) :
   sudo apt install wine
   ```
   Pour le décodage matériel Intel :
   ```bash
   sudo usermod -aG render kiosk
   ```

2. **Compiler et déployer** :
   ```bash
   # Tout en une fois :
   ./deploy/install.sh all

   # Ou étape par étape :
   ./deploy/install.sh build         # build_embedder.dart --mode=release
   ./deploy/install.sh binary        # installe pour l'utilisateur kiosk (sudo -u)
   sudo ./deploy/install.sh system   # autologin, xpadneo, udev, polkit
   ./deploy/install.sh user          # config Sway, service systemd, config.toml
   ```
   Le build télécharge le moteur Flutter *release* et vérifie sa somme
   SHA-256 (`tool/flutter_engine_pins.json`). Le launcher est installé dans
   `~/.local/lib/switch-launcher-embedder` de l'utilisateur `kiosk`
   (`KIOSK_USER`), ce qui lui permet de se mettre à jour. `config.toml` n'est
   écrit que s'il n'existe pas. L'ancien `/opt/switch_launcher` ne sert plus et
   se supprime à la main.

   Sans cloner le dépôt : extraire l'archive d'une release et lancer
   `bash install.sh --session sway` en tant que `kiosk` (l'étape `system`
   demande toujours le clone).

3. **Manette Xbox One (Bluetooth)** : installer `xpadneo` (`xone` pour le dongle
   2.4 GHz) :
   ```bash
   git clone https://github.com/atar-axis/xpadneo && cd xpadneo && sudo ./install.sh
   ```
   Ajouter `deploy/getty/bash_profile.snippet` à `~/.bash_profile` pour lancer
   Sway automatiquement sur `tty1` (s'il lance encore `dbus-run-session sway`,
   remplacer par `sway`). La config Sway démarre `switch-launcher.service`, seul
   lanceur du launcher : ne pas faire de `systemctl enable`.

### Bazzite / Legion Go (gamescope)

Rien n'est installé au niveau système : tout vit dans le dossier personnel. La
procédure complète (build distant, copie du bundle, restauration) est dans
[`docs/legion_go_runbook.md`](docs/legion_go_runbook.md).

Depuis une release, sur la console (mode Bureau) :

```bash
mkdir switch-launcher && tar -xzf switch-launcher-linux-x86_64.tar.gz -C switch-launcher
bash switch-launcher/install.sh --session bazzite   # --battery : batteries Legion (sudo)
steamosctl switch-to-game-mode                      # ouvre le launcher
```

**Wi-Fi mort jusqu'au redémarrage** (facultatif, sudo) :
`bash switch-launcher/install.sh --integration-only --wifi-recovery`, ou
`./deploy/install.sh bazzite-wifi` depuis un clone. Quand une connexion perdue
n'est pas revenue au bout de 10 s, le launcher fait recharger le pilote Wi-Fi,
une fois par coupure ; *Relancer le Wi-Fi* (*Paramètres › Système*) le fait à la
demande. Un service root est installé, qui ne sait que recharger le pilote de la
carte Wi-Fi PCI, avec une règle polkit qui autorise votre utilisateur à démarrer
ce seul service.

**Vitesse du ventilateur sur Legion Go (`83E1`)** (facultatif, sudo) : le
module noyau `lenovo_wmi_other` masque le ventilateur par défaut en l'absence
de la table WMI `capdata_fan`. Activer `expose_all_fans=1` expose `fan1_input`
dans `hwmon`, lu automatiquement par le launcher dans l'onglet *Performance* :

```bash
echo 'options lenovo_wmi_other expose_all_fans=1' \
  | sudo tee /etc/modprobe.d/lenovo-fan.conf
sudo modprobe -r lenovo_wmi_other
sudo modprobe lenovo_wmi_other expose_all_fans=1
```

Depuis un clone : `./deploy/install.sh bazzite` (après `build`), et
`./deploy/install.sh bazzite-remove` rétablit le mode jeu d'origine.

Prérequis Bazzite : autologin SDDM sur `gamescope-session-ogui-steam.desktop`,
mode de démarrage `game` (`steamosctl set-default-login-mode game`) et Steam
connecté une première fois depuis le Bureau.

---

### Mises à jour

```
~/.local/lib/switch-launcher-embedder/
  start-embedder.sh   superviseur, écrit par install.sh seulement
  versions/<id>/      un bundle complet par version
  current, previous   liens vers la version active et la précédente
```

Une mise à jour vérifie la somme SHA-256 de l'archive et la
signature de la release, l'installe **à côté** de la version en cours, puis
bascule `current`. Seules les versions courante et précédente sont gardées.

Le nouveau bundle doit confirmer son démarrage (15 s après la première image
affichée). Sinon le superviseur revient à `previous` : après deux sorties en
erreur, ou immédiatement s'il ne confirme rien en 60 s (écran noir, blocage).
La version écartée n'est plus signalée par la pastille, mais reste installable
à la main. Sous gamescope, trois échecs de démarrage sans retour possible
basculent vers le Bureau KDE.

**Installation antérieure à ce découpage** : elle ne sait pas se mettre à jour
(*Mise à jour* le dit). Lancer une fois l'`install.sh` d'une release ; après
une mise à jour faite par l'ancien launcher, il est déjà dans le dossier :
`~/.local/lib/switch-launcher-embedder/install.sh --session bazzite`, puis
relancer la session.

---

## Configuration (`config.toml`)

Le fichier `~/.config/switch-launcher/config.toml` est créé au premier
lancement. Exemple complet et commenté :
[`config/config.example.toml`](config/config.example.toml).

```toml
[settings]
accent        = "#38BDF8"
guide_binding = "GAMEPAD_BTN_MODE" # ou "combo:0x13a+0x13b", "long:0x13c@600"
app_workspace = 2

[[menu]]
name = "Media"
[[menu.entry]]
id           = "retroarch"
title        = "RetroArch"
icon         = "icons/retroarch.png" # relatif au dossier de config
exec         = "retroarch"
profile      = "pausable"            # pausable | realtime | background
guide_action = "pause_menu"          # pause_menu | open_menu | background | disconnect | close
```

### Modifier la config à chaud

Le launcher surveille `config.toml` : une modification faite hors du launcher
(éditeur, `sed -i` en SSH, autre outil) est rechargée 300 ms après la dernière
écriture, sans redémarrage, et un toast *Configuration rechargée* le confirme.
Le rechargement passe par le même chemin qu'un changement fait dans
*Paramètres* : les tuiles, leur `exec`/`args` et les réglages suivent
aussitôt ; le compositeur et les périphériques d'entrée ouverts au démarrage,
eux, ne sont pas recréés. Un fichier qui ne se lit plus (TOML invalide) ne
remplace pas la config en cours : toast d'erreur *Configuration non
rechargée*, et le journal donne le détail. Les sauvegardes du launcher
lui-même ne déclenchent rien.

Si le fichier est déjà invalide au démarrage, le launcher démarre avec les
réglages par défaut et un toast *Configuration invalide, valeurs par défaut
utilisées* ; vos tuiles reviennent dès que le fichier est corrigé, sans
redémarrage. Si un réglage est enregistré entre-temps, le fichier invalide est
d'abord copié dans `config.toml.invalid`.

```bash
# Depuis un autre poste : changer la couleur d'accentuation de la cible
ssh <cible> "sed -i 's/^accent *=.*/accent = \"#FF4081\"/' ~/.config/switch-launcher/config.toml"
ssh <cible> "grep 'config reloaded' ~/.local/state/switch-launcher/launcher.log"
```

### Clés principales (`[settings]`)

| Clé | Défaut | Effet |
|---|---|---|
| `background` / `wallpaper_dim` / `wallpaper_blur` | — / `0.0` / `0.0` | Chemin du fond d'écran, assombrissement (`0.0`–`0.8`) et flou gaussien (`0.0`–`24.0`) ; assombrissement et flou omis à `0.0` |
| `accent` | `"#38BDF8"` | Couleur d'accentuation / focus (prédéfinies dans *Paramètres › Apparence* : Cyan Bazzite, Bleu Steam, Émeraude, Ambre, Corail, Violet) |
| `ui_scale` | `1.0` | Échelle globale (`0.75` à `1.5`) |
| `animations` | `true` | Micro-animations de l'interface (*Paramètres › Apparence › Animations de l'interface*) ; `false` : tout est instantané |
| `screen_off_minutes` | `2` | Extinction de l'écran au repos à l'accueil, en session de jeu gamescope : `0` (jamais), `2`, `5`, `10`, `15` ou `30` ; une autre valeur est ramenée à la plus proche |
| `auto_sleep_minutes` | `15` | Mise en veille (`s2idle`) après extinction de l'écran sur batterie : `0` (jamais), `15` ou `30` (*Paramètres › Énergie & écran › Veille automatique*) |
| `led_mode` | `"off"` | Mode des LEDs des joysticks sur le matériel compatible (`"off"`, `"accent"`, `"white"`) (*Paramètres › Manettes › LEDs des joysticks*) |
| `ac_battery_profile_enabled` | `true` | *Profil secteur / batterie* |
| `ac_tdp_watts` / `ac_refresh_rate` | `25` / `144` | Puissance et fréquence sur secteur |
| `battery_tdp_watts` / `battery_refresh_rate` | `10` / `60` | Plafonds sur batterie |
| `battery_eco_enabled` / `battery_eco_threshold_percent` | `true` / `30` | *Mode éco automatique* et son seuil |
| `battery_eco_tdp_watts` / `battery_eco_fps_limit` | `8` / `30` | Plafonds du mode éco |
| `battery_eco_brightness_percent` | `50` | Luminosité la plus haute en mode éco (`20` à `100`, `100` : inchangée) |
| `panel_saving_level` | `0` | Économie de rétroéclairage sur batterie (`0` à `4`) ; `0` : le launcher ne touche pas à la dalle |
| `rumble_intensity` | `"high"` | Intensité de vibration des manettes intégrées sur le matériel compatible (`"off"`, `"low"`, `"medium"`, `"high"`) (*Paramètres › Manettes › Vibration*) |
| `home_order` | `"recent"` | Ordre des tuiles : `"recent"` ou `"config"` |
| `home_row_limit` | `12` | Tuiles avant *Tous les logiciels* (`6` à `100`) |
| `grid_columns` | `5` | Colonnes, au moins, de la grille d'un dossier ouvert et de *Tous les logiciels* (`3` à `10`, *Paramètres › Accueil › Colonnes de la grille*) |
| `folder_sources` | `[]` | Dossiers activés (`steam`, `emulation`, `pcGames`, `applications`, `mine`) |
| `game_folders` | `[]` | Dossiers scannés pour les jeux PC |
| `exe_runner` | `""` | Lanceur `.exe` sous Linux : vide = automatique (`umu-run` si dans le `PATH`, sinon `wine`), ou choix manuel (ex. `"wine"`, `"umu-run"`) |
| `quick_pins` | `["mako_output"]` | Options graphiques ajoutées au menu rapide, dans l'ordre (`fsr4`, `fsr4_indicator`, `fsr4_steam`, `mako`, `mako_output`, `mako_quality`, `mako_overlay`, `mako_steam`, `mako_flatpak`) |
| `source_steam` / `source_flatpak` / `source_emulation` | `true` | Active ou masque chaque source |
| `source_desktop` | `false` | Inclut les lanceurs `.desktop` du système |
| `close_steam_after_game` | `true` | À la fin d'un jeu Steam, ferme le client (`steam -shutdown`, après 5 s) si c'est le launcher qui l'avait démarré (*Paramètres › Bibliothèque › Fermer Steam après la sortie du jeu*) |
| `hidden_entries` / `favorite_entries` | `[]` | Tuiles masquées (menu **X**) / épinglées (touche **Y**) |
| `user_name` / `avatar` | `"Kiosk"` / absent | Nom affiché et couleur `"#RRGGBB"` ou chemin d'image |
| `sound_effects` / `sound_volume` / `sound_device` | `true` / — / `"default"` | Sons synthétisés, volume (`0.0`–`1.0`), sortie ALSA |
| `show_clock` / `clock_format` / `show_date` | `true` / `"24h"` / `false` | Horloge et date de la barre d'état |
| `show_network` / `show_battery` / `show_controller_battery` | `true` | Indicateurs réseau et batteries |
| `update_channel` | `"stable"` | Canal de mise à jour : `stable` ou `beta` (préversions comprises) |
| `show_desktop_button` | `true` | Pastille *Bureau* sur Bazzite |

`[settings.enhancements]` garde les choix de l'onglet *Graphismes* du profil
global ; une clé absente ou inconnue vaut le défaut :

| Clé | Défaut | Valeurs |
|---|---|---|
| `fsr4` / `fsr4_indicator` / `fsr4_steam` | `"off"` | `"on"`, `"off"` (l'ancien `fsr4_upgrade = true` est repris) |
| `mako` / `mako_overlay` / `mako_steam` / `mako_flatpak` | `"off"` | `"on"`, `"off"` |
| `mako_output` | `"x2"` | `"off"`, `"screen"`, `"60"`, `"90"`, `"120"`, `"144"`, `"x2"`, `"x3"`, `"x4"` |
| `mako_quality` | `"balanced"` | `"quality"`, `"balanced"`, `"performance"`, `"extra-performance"` |

Les applications ajoutées depuis *Paramètres › Applications* s'enregistrent
comme `[[menu.entry]]` sans shell implicite (`exec` et `args` séparés).

---

## Dépannage rapide

### Logs et inspection Sway (SSH)
```bash
export SWAYSOCK=$(ls /run/user/$(id -u kiosk)/sway-ipc.*.sock | head -1)
journalctl --user -u switch-launcher -f   # logs du launcher
swaymsg reload                            # recharge Sway
swaymsg -t get_tree                       # vérifie fenêtres et workspaces
```

### Journal du launcher (`launcher.log`)

Chaque ligne : `2026-12-21T10:15:03.042 INFO  [lifecycle] "steam:620" starting -> running`
(horodatage à la milliseconde, niveau, domaine, message ; erreur et pile sur les
lignes suivantes, indentées). Deux destinations : **stderr** (donc
`journalctl`) et **`$XDG_STATE_HOME/switch-launcher/launcher.log`**
(`~/.local/state/switch-launcher/launcher.log` par défaut), tourné à 1 Mio :
l'ancien contenu passe dans `launcher.log.1`.

```bash
tail -f ~/.local/state/switch-launcher/launcher.log
# images hors budget, par écran (lecture : docs/legion_go_runbook.md)
grep '\[frames\]' ~/.local/state/switch-launcher/launcher.log | tail -20
grep -E "\[(lifecycle|process|gamescope)\]" ~/.local/state/switch-launcher/launcher.log | tail -50
```

Domaines : `app`, `lifecycle`, `process`, `gamescope`, `sway`, `input`,
`guide`, `quickmenu`, `perf`, `catalog`, `config`, `settings`, `audio`,
`power`, `network`, `battery`.

Niveau par `SWITCH_LAUNCHER_LOG` = `debug` | `info` | `warning` | `error`
(défaut : `info` en release). `debug` ajoute les commandes Sway, les focus et
les changements d'état réseau/batterie ; il ne journalise jamais chaque image
ni chaque sondage. Pour un essai sur la console, ajouter
`-E SWITCH_LAUNCHER_LOG=debug` à `systemd-run` (voir
[`docs/legion_go_runbook.md`](docs/legion_go_runbook.md)).

### Manette inactive sous gamescope après un arrêt brutal (Legion Go)
En cas de `kill -9` ou d'arrêt de gamescope, InputPlumber peut rester en mode
d'interception. Rendez la main à Steam :
```bash
busctl --system set-property org.shadowblip.InputPlumber \
  /org/shadowblip/InputPlumber/CompositeDevice0 \
  org.shadowblip.Input.CompositeDevice InterceptMode u 1
```

### Problèmes courants

| Symptôme | Quoi vérifier |
|---|---|
| Manette perdue après un redémarrage d'InputPlumber | Le launcher la reprend seul en quelques secondes ; sinon relancer la session (`steamosctl switch-to-game-mode`) |
| « Périphériques d’entrée illisibles » au démarrage (sans InputPlumber) | L’utilisateur n’est pas dans le groupe `input` : `sudo usermod -aG input <utilisateur>`, puis se reconnecter. Avec InputPlumber, les nœuds refusés sont ceux qu’il masque : pas de message |
| Bouton Guide non détecté | Permissions `/dev/input/event*` (groupe `input` ou règle udev) et binding appris dans *Paramètres › Manettes* |
| L'écran ne s'éteint pas au repos (session de jeu) | La ligne *Extinction de l'écran* n'apparaît qu'avec `XDG_CURRENT_DESKTOP=gamescope` dans l'environnement du launcher ; sinon, `launcher.log` (`screen:`) et `gamescopectl drm_sleep_internal_screen 1` / `0` à la main |
| La ligne *Limite de charge* est absente ou refuse de changer | `upower -d` doit indiquer `charge-threshold-supported: yes` ; l'état en cours est entre crochets dans `/sys/class/power_supply/BAT*/charge_types` (`Long_Life` = limitée). Sinon, `launcher.log` (`charge limit`) |
| Le launcher ne démarre pas sous Sway | `systemctl --user status switch-launcher.service` et `journalctl --user -u switch-launcher` ; la config Sway doit venir de `deploy/sway/config` |
| Launcher mal placé sous Sway | `swaymsg -t get_tree` doit montrer `app_id: fl_launcher`, attendu par `deploy/sway/config` : lancer le launcher avec `--backend wayland` (sous X11, la fenêtre a une classe à la place) |
| Texte flou | `swaymsg -t get_outputs` : laisser `scale 1` dans Sway et utiliser *Taille de l'interface* |
| Écran du launcher ou fenêtre vide alors que le jeu tourne (gamescope) | `DISPLAY=:0 xprop -root GAMESCOPE_FOCUSED_WINDOW` puis `xprop -id <fenêtre du jeu> STEAM_GAME` : la fenêtre du jeu doit porter l'appid de la base layer. Le launcher le pose sur toute fenêtre ouverte par le groupe de process de l'appli (frontend d'AppImage qui lance le vrai jeu) ; voir [`docs/legion_go_runbook.md`](docs/legion_go_runbook.md) §5 |
| Jeu Linux / `.exe` qui ne démarre pas | Bit `+x`, partition non `noexec`, dépendances (`ldd`), ou `exe_runner` présent dans le `PATH` du service. Avec `umu-run`, le premier démarrage peut télécharger GE-Proton : la fenêtre est attendue 3 minutes |
| *Graphismes* indique « Non installé » ou « Non configuré » | FSR 4 : `umu-run` dans le `PATH` du launcher, avec `exe_runner` laissé vide (Automatique) ou réglé sur `"umu-run"` (« Non configuré » : un autre lanceur est forcé). MAKO : `mako-launch` dans `~/.local/bin` ou le `PATH`. Flatpak : `flatpak list --runtime` doit montrer `…VulkanLayer.makorender` |
| Option grisée dans le menu rapide | Elle est sans effet sur ce jeu ; la raison est écrite dessous (réglage coupé pour Steam, extension Flatpak absente ou d'une autre version que le runtime…) |
| MAKO sans effet | *Charger MAKO dans les jeux* était-il actif **avant** le démarrage du jeu ? Afficher *Mesures de MAKO*, puis regarder `~/.local/state/switch-launcher/mako/mako.toml` et `enhancements in` dans `launcher.log` |
| « Steam est ouvert : fermez-le, puis relancez le jeu » | Steam réécrit ses options en se fermant : la première écriture attend qu'il soit fermé (`steam -shutdown`). Ensuite, les réglages changent même Steam ouvert |
| « Steam n'a pas gardé l'option de lancement » | L'option a été remplacée (synchronisation Steam, autre outil) : regarder *Propriétés › Options de lancement* du jeu, puis `launch options` dans `launcher.log` |
| Un jeu Steam ne démarre plus après suppression du launcher | Retirer `…/switch-launcher/steam-run <appid>` de ses options de lancement. Copies du fichier de Steam (les 5 dernières) : `~/.local/state/switch-launcher/steam/copies/` |
| Jeu ou jaquette absents | Dossier dans `game_folders`, profondeur ≤ 6, image nommée `cover`/`poster`/`boxart`/`folder`/nom du jeu/`icon` (PNG/JPEG/WebP), puis *Analyser à nouveau* |
| *Mise à jour* demande de lancer `install.sh` | Installation à plat ou lancée hors de `versions/<id>/` : voir §*Mises à jour* |
| La version précédente est revenue après une mise à jour | Retour automatique : `journalctl --user -b \| grep start-embedder`, version écartée dans `~/.local/state/switch-launcher/update_rolled_back` |
| Menu Alimentation sans effet | Règle polkit `/etc/polkit-1/rules.d/50-switch-launcher.rules` installée par `./deploy/install.sh system` |
| Batterie de manette absente | Pilote exposant `/sys/class/power_supply/*` de portée `Device` (ex. `xpadneo` en Bluetooth) |
| *Réseaux Wi-Fi* ou *WireGuard* indique « Indisponible » | NetworkManager doit être lancé et gérer l'adaptateur : `nmcli device` ne doit pas le donner `unmanaged` |
| Connexion à un réseau ou import d'un tunnel refusé | La session a besoin des droits de NetworkManager : `nmcli general permissions` (`settings.modify`, `network-control`), et `NetworkManager` dans `launcher.log` |
| Le Wi-Fi se coupe ou saccade en pleine partie, sur un réseau à plusieurs bornes ou bandes | *Paramètres › Connexions › Réseaux Wi-Fi*, **A** sur le réseau en service, *Bande*, *5 GHz*, puis *Rester sur cette borne* : la bande seule ne suffit pas si le réseau y a plusieurs bornes |
| Plus aucun réseau ne répond jusqu'au redémarrage, ou *Relancer le Wi-Fi* indique que son service n'est pas installé | `install.sh --integration-only --wifi-recovery` (§*Bazzite / Legion Go*), puis `journalctl -u switch-launcher-wifi-reset` |
| Le téléphone n'ouvre pas la page d'import | Téléphone et console sur le même réseau (pas de Wi-Fi invité ni d'isolation des clients, données mobiles coupées). Avec un pare-feu, autoriser les connexions TCP entrantes du réseau local sur les ports 32768 à 60999 : `firewall-cmd --list-all` |
| Icône réseau / batterie figée | Repli sur sondage (5 s réseau, 15 s manettes) si les événements netlink sont indisponibles |

---

## Développement & tests

```bash
export PATH="$HOME/flutter/bin:$PATH"

dart run tool/check.dart                        # format + analyze + tests paquets, app et C++ (cache + bundles)
dart run tool/check.dart --changed              # incrémental : seulement paquets, natifs et tests impactés depuis origin/main
flutter test --update-goldens test/screenshot_test.dart  # aperçus UI dans test/goldens/
dart run tool/rebuild_bench/run.dart            # widgets reconstruits par action (Sway sans écran)
dart run tool/play_sounds.dart                  # écouter les sons synthétisés (--wav <dossier>)
dart run tool/release.dart --dry-run            # répétition d'une release (rien n'est publié)
```

### Publier une release

```bash
dart run tool/release.dart                 # auto : feat → mineure ; fix, perf, refactor → correctif
dart run tool/release.dart patch           # ou minor, ou beta (préversion)
dart run tool/release.dart major --confirm-major=1.0.0
dart run tool/release.dart --resume v1.2.3 # terminer une release interrompue
```

Tout se fait depuis ce poste, sur un `main` propre, avec `gh` connecté : la
version est déduite des commits conventionnels, `pubspec.yaml`, `kAppVersion`
et `CHANGELOG.md` sont écrits, puis `tool/check.dart`, le build release,
l'archive et un essai d'installation de celle-ci. Ce n'est qu'ensuite que
viennent le commit `chore(release)`, le tag, le push atomique et la release
GitHub. Un échec avant le commit restaure les fichiers. `--dry-run` s'arrête
avant le commit. Règles de version : [`AGENTS.md`](AGENTS.md) § *Versions et
releases*.

**Signature** : chaque release est signée, et un launcher refuse toute mise à
jour qui ne l'est pas. Donner la clé privée à l'outil :

```bash
export SWITCH_LAUNCHER_SIGNING_KEY=~/.ssh/switch_launcher_release  # ou --signing-key
```

La clé privée ne quitte pas ce poste : en garder une sauvegarde. La partie
publique est `kReleaseSigningPublicKey`
(`lib/src/features/update/models/release_signing.dart`). Clé perdue : en créer
une autre (`ssh-keygen -t ed25519 -f <fichier> -C release@switch-launcher`),
remplacer la constante, puis réinstaller chaque machine une fois avec
`install.sh`, car les launchers en place refusent la nouvelle clé.

Les tests C++ de `native/daemon` et `native/embedder` (sans le moteur Flutter)
sont construits dans `build/check/`. Ils sont sautés, et le résumé le dit, sous
Windows ou sans cmake, ninja ou compilateur C++. Une bibliothèque de
développement manquante fait échouer l'étape, et CMake la nomme.

Un hook pre-push peut lancer `tool/check.dart --changed` avant chaque push et
refuser le push s'il échoue. Il s'active au choix, dans chaque clone :

```bash
git config core.hooksPath tool/hooks            # git push --no-verify passe outre une fois
```

> ⚠️ **Windows** : ne jamais activer de vrais sockets `AF_UNIX` dans les tests
> (bug noyau `afunix.sys` sur Windows 11 24H2). Les garde-fous de
> `test/support/no_unix_sockets.dart` et `tool/check.dart` le vérifient.

---

## Documentation

| Document | Contenu |
|---|---|
| [`AGENTS.md`](AGENTS.md) | Commandes, conventions de portabilité (`*Port`), workflow goldens |
| [`docs/guide-developpeur.md`](docs/guide-developpeur.md) | **Point d'entrée pour développer** : architecture, état, règles de rebuild, recettes, pièges, tests |
| [`docs/regles-de-gestion.md`](docs/regles-de-gestion.md) | Règles fonctionnelles numérotées (`RG-…`), avec le code et les tests concernés |
| [`docs/ui-architecture.md`](docs/ui-architecture.md) | Organisation des écrans, système de thème (`context.style`) et journal (`shared/logging/`) |
| [`docs/monorepo.md`](docs/monorepo.md) | Découpage des packages `packages/launcher_*` (entrée, système, `launcher_ui`) |
| [`docs/guide-window.md`](docs/guide-window.md) | Embedder natif, fenêtre Guide et isolation input |
| [`docs/legion_go_runbook.md`](docs/legion_go_runbook.md) | Déploiement, test et restauration sur Legion Go / Bazzite |
| [`docs/legion_go_tests.md`](docs/legion_go_tests.md) | Essais réels à dérouler sur la Legion Go (cases à cocher, relevés de watts et de mémoire) |
| [`docs/audit-performance.md`](docs/audit-performance.md) | Notes d'audit performance |
| [`TODO.md`](TODO.md) · [`BUGS.md`](BUGS.md) | Suivi produit (ce qui reste à faire) et bugs connus |
| [`docs/archive/`](docs/archive/README.md) | Plans et chantiers terminés, plus tenus à jour |

---

*Références d'inspiration : Nintendo Switch (ergonomie), Pegasus (soin visuel),
Flex Launcher (configuration simple). Aucun asset propriétaire Nintendo.*
