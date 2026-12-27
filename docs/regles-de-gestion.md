# Règles de gestion

Ce que le launcher doit faire, règle par règle, et où c'est écrit dans le code.
À lire avant de changer un comportement ; pour savoir *comment* le code est
construit, voir [guide-developpeur.md](guide-developpeur.md).

- Chaque règle a un numéro stable (`RG-LAN-03`) : on peut le citer dans un
  commit, un test ou un bug. Une règle supprimée garde son numéro, barré.
- **Changer une règle = changer cette page dans le même commit.**
- Si le code et cette page se contredisent, l'un des deux est un bug : trancher,
  puis corriger. Ne pas aligner la page sur le code sans se poser la question.
- Chemins relatifs à `lib/src/`, tests relatifs à `test/`.

## Vocabulaire

| Terme | Sens |
|---|---|
| **Application** | Tout ce qui se lance : jeu, émulateur, client de streaming, logiciel |
| **Tuile** | Représentation d'une application ou d'un dossier sur l'accueil |
| **Rangée** (section) | Ligne de tuiles de l'accueil ; **L/R** passe de l'une à l'autre |
| **Session** | Une application lancée, de son démarrage à sa fermeture |
| **Session conservée** (`retained`) | Session gardée pendant que l'accueil est utilisé |
| **Menu Guide** | Panneau de gauche ouvert par le bouton Guide |
| **Menu rapide** | Panneau de droite : luminosité, volume, radios, performance |
| **Profil d'application** | `pausable`, `realtime` ou `background` : peut-on la geler ? |
| **Profil de performance** | Réglages (TDP, images/s…) appliqués pendant un jeu |
| **Modale** | Menu ou question posé par-dessus un écran |

Les deux « profils » n'ont aucun rapport entre eux : `AppProfile` et
`GamePerfProfile` dans le code.

## 1. Lancement — `RG-LAN`

Code : `lifecycle/app_controller.dart`, `lifecycle/launch_pipeline.dart`,
`app/shell/input/home_input.dart`.
Tests : `lifecycle_controller_test.dart`, `launch_pipeline_test.dart`,
`launch_notice_test.dart`,
`retained_session_navigation_test.dart`, `steam_process_launcher_test.dart`.

| N° | Règle |
|---|---|
| RG-LAN-01 | **Une seule application à la fois.** Un lancement demandé pendant qu'une session existe, ou qu'un autre lancement est en cours, est refusé. |
| RG-LAN-02 | Deux appuis sur **A** en moins de 300 ms sur l'accueil comptent pour un. |
| RG-LAN-03 | Une application n'est « lancée » que lorsque **sa fenêtre est apparue**. Un processus sans fenêtre est encore en démarrage. |
| RG-LAN-04 | Sans fenêtre au bout de `launch_timeout_ms` (8 s par défaut), le démarrage échoue : l'application est fermée et une erreur s'affiche. |
| RG-LAN-05 | Un jeu Steam a deux attentes de 3 min : une pour que Steam démarre le jeu, une pour sa fenêtre (Proton peut compiler des shaders pendant plusieurs minutes). |
| RG-LAN-06 | **B** pendant un démarrage l'abandonne, y compris quand on attend encore le client Steam. |
| RG-LAN-07 | **Y** pendant un démarrage demande le profil de performance : il s'ouvre dès que le jeu tourne. La demande est oubliée si le démarrage échoue. |
| RG-LAN-08 | Si l'application ouvre une nouvelle fenêtre après la première, la plus récente devient la sienne (cas d'un AppImage qui lance le vrai jeu). |
| RG-LAN-09 | Sans compositeur disponible, l'accueil reste utilisable et **A** affiche une erreur. |
| RG-LAN-10 | Un second **A** pendant un démarrage est ignoré sans message. |
| RG-LAN-11 | À la fin d'un jeu Steam (fermé ou quitté), si `close_steam_after_game` est actif (lu à ce moment) et si le launcher a démarré le client, `steam -shutdown` est demandé 5 s plus tard. Un jeu Steam lancé entre-temps annule la demande ; si elle est déjà partie, le lancement attend la fin du client (30 s au plus). Un client qui tournait déjà n'est jamais fermé. Un échec de l'arrêt est seulement journalisé. |
| RG-LAN-12 | Tant que le lancement dure, un écran plein écran montre la jaquette (ou sa couverture générée), le titre, « Démarrage… » et le résumé du profil de performance du jeu s'il en a un ; il reste derrière le jeu qui dessine. **B** y est rappelé, **Y** aussi quand il y a un profil ; après **Y**, un message confirme la demande à la place du rappel. |

## 2. Session, pause et reprise — `RG-SES`

Code : `lifecycle/` (menu Guide et retour au jeu : `overlay_coordinator.dart`),
`app/shell/input/overlay_input.dart`. Séquences détaillées :
[SPEC.md](SPEC.md) §6. Tests : `lifecycle_controller_test.dart`,
`guide_menu_test.dart`, `lifecycle_test.dart`.

| Profil d'application | Gelée (cgroup, sinon `SIGSTOP`) à l'ouverture du menu Guide ? | Exemple |
|---|---|---|
| `pausable` (défaut) | oui | jeu local, émulateur |
| `realtime` | non, et elle reste affichée derrière le menu | Moonlight |
| `background` | non | lecteur de musique |

| `guide_action` | Effet du bouton Guide |
|---|---|
| `pause_menu` (défaut), `open_menu` | ouvre le menu Guide ; c'est le **profil** qui décide du gel |
| `background` | retour à l'accueil, session conservée, sans menu |
| `disconnect`, `close` | ferme l'application |

| N° | Règle |
|---|---|
| RG-SES-01 | Le menu Guide ne s'ouvre qu'une fois la **manette isolée** du jeu. Si l'isolation échoue, le menu ne s'ouvre pas : un bouton ne doit jamais agir à la fois sur le menu et sur le jeu. |
| RG-SES-02 | À la reprise, le jeu ne retrouve la manette qu'une fois **tous les boutons relâchés**. |
| RG-SES-03 | Un appui sur Guide pendant une transition est ignoré. |
| RG-SES-04 | *Retour au launcher* conserve la session. Sa tuile passe en tête de la rangée et prend le curseur ; elle est déplacée, pas dupliquée. |
| RG-SES-05 | Avec une session conservée, **A** sur sa tuile la reprend ; **A** sur une autre demande confirmation avant de la fermer. |
| RG-SES-06 | Si la fermeture demandée en RG-SES-05 échoue, **rien n'est lancé** et une erreur s'affiche. |
| RG-SES-07 | *Changer de jeu* propose les 3 dernières applications lancées encore au catalogue, sauf celle en cours. S'il n'y en a aucune, la ligne disparaît. |
| RG-SES-08 | Toute action qui fait perdre une session ou éteint la machine demande confirmation, *Annuler* étant sélectionné. Exceptions : *Fermer le logiciel* du menu Options et `guide_action = "close"` / `"disconnect"` ferment directement. |
| RG-SES-09 | Fermer = réveiller si gelée, demander l'arrêt, puis forcer après `close_timeout_ms` (5 s par défaut). |
| RG-SES-10 | Une application qui s'arrête seule ramène à l'accueil, sans message d'erreur. |
| RG-SES-11 | **Une application ne reste jamais gelée par la faute du launcher.** La session en pause est notée sur disque *avant* le gel ; au démarrage suivant, elle est réveillée si c'est bien le même processus. Dans le doute, aucun signal n'est envoyé. |
| RG-SES-12 | Un échec d'affichage du menu ne tue pas une application en bonne santé. Un échec de gel ou de réveil, si : son état n'est plus sûr. |
| RG-SES-13 | Si *Retour au launcher* échoue alors que l'application tourne encore, elle reprend la manette et une erreur s'affiche. Si la manette ne peut pas être rendue, le menu Guide réapparaît. Une application gelée garde la manette isolée. |

## 3. Catalogue et accueil — `RG-CAT`

Code : `features/catalog/`, `features/home/application/focus_provider.dart`.
Tests : `favorites_test.dart`, `hidden_entries_test.dart`,
`home_row_limit_test.dart`, `library_filter_test.dart`,
`launch_history_test.dart`, `folder_grid_test.dart`.

### Identité d'une tuile

L'identifiant est `<source>:<id>` (`local:retroarch`, `steam:620`). **C'est lui
qui est enregistré** dans `favorite_entries`, `hidden_entries`, l'historique et
les profils de performance, jamais l'`id` nu de `config.toml`.

| N° | Règle |
|---|---|
| RG-CAT-01 | Ordre des rangées : *Tout*, *Favoris*, sections de `config.toml`, *Jeux*, puis les sources installées. Une rangée vide n'apparaît pas ; seule la section vide du premier démarrage reste, pour porter le message « aucune application ». |
| RG-CAT-02 | *Tout* n'existe que s'il y a au moins deux rangées, et jamais en mode dossiers. |
| RG-CAT-03 | En mode dossiers (`folder_sources` non vide), une seule rangée *Accueil* : les dossiers, puis les applications non groupées. *Favoris* reste en tête. |
| RG-CAT-04 | Chaque application appartient à **une seule** catégorie : *Steam*, *Émulation*, *Jeux PC*, *Applications* (Flatpak et `.desktop`) ou *Mes ajouts*. `LibraryFilter.categoryOf` est le seul endroit qui le décide. |
| RG-CAT-05 | Tri par défaut (`home_order = "recent"`) : dernier lancement d'abord, puis les jamais lancées dans leur ordre d'origine. Un dossier prend le rang de son contenu le plus récent. |
| RG-CAT-06 | Une rangée plus longue que `home_row_limit` est coupée et finit par *Tous les logiciels*. **Les favoris ne sont jamais coupés.** |
| RG-CAT-07 | *Tous les logiciels* est toujours trié par dernier lancement, même avec `home_order = "config"`. Ses filtres vides sont sautés ; le filtre revient à *Tout* à chaque ouverture ou fermeture de dossier. |
| RG-CAT-08 | Un favori reste aussi dans sa rangée d'origine. Un favori dont l'application a disparu est ignoré, pas effacé : il revient avec elle. |
| RG-CAT-09 | *Retirer de la liste* masque la tuile et la retire des favoris. Rien n'est désinstallé. Pour l'afficher à nouveau, retirer son identifiant de `hidden_entries`. |
| RG-CAT-10 | Supprimer une application ajoutée à la main efface aussi son favori et son masquage : la rajouter la rend de nouveau visible. |
| RG-CAT-11 | Quand le catalogue change, le curseur **reste sur la même tuile** (retrouvée par identifiant), sinon sur la même position. |
| RG-CAT-12 | Rouvrir un dossier replace le curseur sur la dernière tuile choisie. |
| RG-CAT-13 | Un émulateur dont la source *Émulation* liste au moins un jeu (non retiré) n'est pas répété parmi les Flatpak et les `.desktop`. Source désactivée ou sans jeu : il reste listé. Une application ajoutée à la main n'est jamais masquée. |

### Historique

| N° | Règle |
|---|---|
| RG-HIS-01 | Un lancement est noté quand l'application passe à `running`, une fois par session. Un démarrage raté ou une reprise ne comptent pas. |
| RG-HIS-02 | 200 entrées au plus. Un fichier absent ou abîmé vaut un historique vide : il ne bloque jamais le démarrage. |
| RG-HIS-03 | « Dernier lancement … il y a 2 h » se met à jour tout seul, chaque minute. |
| RG-HIS-04 | Le temps de jeu d'une application ne compte que lorsqu'elle tourne à l'écran (menu rapide compris, menu Guide compris sur un flux `realtime`) : ni démarrage, ni pause, ni session laissée à l'accueil, ni veille. |
| RG-HIS-05 | Il est enregistré à chaque pause et fin, et toutes les 5 min en jeu. Il n'est pas plafonné comme l'historique et survit au retrait d'une application. Une application dégelée après un crash du launcher n'est plus comptée. |
| RG-HIS-06 | Affichage sur la ligne *Dernier lancement* : rien sous 1 min, « 25 min jouées », « 1 h 30 jouées », heures entières à partir de 10 h. |

### Dossiers de jeux

| N° | Règle |
|---|---|
| RG-JEU-01 | Chaque sous-dossier direct d'un dossier de jeux est **un** jeu. Un seul exécutable : le jeu prend le nom du dossier. Plusieurs : chacun garde le sien. |
| RG-JEU-02 | Recherche sur 6 niveaux au plus. Fichiers cachés, installeurs, désinstalleurs, runtimes et anti-triche sont écartés (`game_scanner.dart`). |
| RG-JEU-03 | Jaquette, par priorité : `cover`, `poster`, `boxart`, `folder`, nom du jeu ou de l'exécutable, `icon`. |
| RG-JEU-04 | Retirer un dossier de jeux ne touche pas aux fichiers. Il demande une confirmation, *Annuler* sélectionné par défaut. |

### Applications ajoutées (*Paramètres › Applications*)

| N° | Règle |
|---|---|
| RG-APP-01 | Retirer une application demande une confirmation, *Annuler* sélectionné par défaut. Seule l'entrée de configuration est supprimée, jamais le fichier. |
| RG-APP-02 | Le nom et la commande sont obligatoires ; sous-titre, badge et arguments peuvent être vides. |
| RG-APP-03 | Les arguments s'écrivent sur une ligne : les espaces séparent, `"…"` ou `'…'` groupent, `\` prend le caractère suivant tel quel. Un guillemet non fermé est refusé et rien n'est enregistré. Aucun shell n'intervient. |
| RG-APP-04 | Remplacer le fichier change aussi le nom, la commande et le dossier de travail. |
| RG-APP-05 | Si l'application ouverte disparaît de la configuration, la page revient à la liste sans rien écrire. |
| RG-APP-06 | *Ajouter une application* liste ensemble, par ordre alphabétique, les Flatpak, les `.desktop` et les programmes (`.exe`, `.AppImage`) des dossiers habituels, même si leur source est désactivée. Steam et l'émulation n'y sont pas. Le navigateur de fichiers vient après. |
| RG-APP-07 | Une application déjà lancée par une entrée de la configuration est *Déjà ajoutée*, une application dont la source a mis la tuile est *Déjà à l'accueil* : **A** n'y fait rien. Une tuile masquée peut être ajoutée. |
| RG-APP-08 | L'image d'une application ajoutée depuis la liste est copiée dans `icons/`, à côté de `config.toml`. |

## 4. Entrées — `RG-ENT`

Code : `app/shell/shell_controller.dart`, `app/shell/input/`. Tests :
`key_repeater_test.dart`, `power_button_test.dart`, `touch_input_test.dart`,
`modal_slot_test.dart`, `text_entry_test.dart`.

| N° | Règle |
|---|---|
| RG-ENT-01 | Une touche n'agit que sur **une** surface : le clavier virtuel, sinon la modale ouverte, sinon le menu Guide, sinon la page affichée. |
| RG-ENT-02 | Quand un jeu occupe l'écran, l'accueil derrière lui ne réagit pas. |
| RG-ENT-03 | Le volume et le bouton power agissent partout, même en jeu. |
| RG-ENT-04 | Une seule modale à la fois ; en ouvrir une remplace la précédente. |
| RG-ENT-05 | Guide ferme d'abord la modale ouverte. Exception : depuis le menu rapide en jeu, il passe directement au menu Guide. |
| RG-ENT-06 | Sur la page *Manettes*, Guide sert au diagnostic et n'ouvre rien. |
| RG-ENT-07 | Seules les directions se répètent quand on les maintient : 400 ms, puis toutes les 90 ms. La répétition s'arrête si la surface change. Dans le clavier virtuel, **X**, **L** et **R** se répètent aussi. |
| RG-ENT-08 | Bouton power = veille. Il est ignoré 5 s après, pour que l'appui qui réveille ne rendorme pas. |
| RG-ENT-09 | Tactile : le premier appui sélectionne, le second vaut **A**. |
| RG-ENT-10 | Un curseur en butée le signale par un son différent de celui du déplacement. Une touche sans effet sur la surface affichée joue ce même son ; aucune n'est muette. |
| RG-ENT-11 | Si le service de manette redémarre (InputPlumber), le launcher la **reprend seul**, avec l'isolation qui correspond à la situation du moment (launcher, menu ou jeu) ; aucune touche ne reste enfoncée. |
| RG-ENT-12 | En session de jeu gamescope, l'écran d'un accueil au repos s'atténue 30 s avant le délai choisi, puis s'éteint ; jamais avec une application au premier plan ou en démarrage, mais bien avec le menu Guide ouvert sur un jeu en pause. Sur batterie, la machine s'endort après *Veille automatique* (15 min par défaut) ; débranchée écran éteint, le délai part de là. |
| RG-ENT-13 | L'appui qui rallume un écran éteint ne fait rien d'autre, relâchement et répétition compris. Sur un écran seulement atténué, il agit. |
| RG-ENT-14 | Le clavier virtuel ouvert prend toutes les touches, clavier physique compris ; seuls le volume et le bouton power passent. |
| RG-ENT-15 | Un texte n'est changé que s'il est validé (**+**, **OK**, Entrée) : **B**, Échap, Guide ou un changement de page l'abandonnent. |
| RG-ENT-16 | Une valeur obligatoire vide (ou faite d'espaces) ne se valide pas. La longueur maximale compte les caractères affichés (un accent ou un emoji = 1). |

## 5. Menu rapide et profils de performance — `RG-PERF`

Code : `features/quick_menu/`, `lifecycle/overlay_coordinator.dart` (ouverture et
fermeture). Tests : `quick_menu_test.dart`,
`perf_profile_test.dart`, `perf_layers_test.dart`, `power_source_profile_test.dart`, `quick_settings_test.dart`, `pad_sensors_test.dart`,
`game_usage_test.dart`.

| N° | Règle |
|---|---|
| RG-PERF-01 | Le menu rapide **ne met jamais le jeu en pause** ; il isole seulement la manette. |
| RG-PERF-02 | Chaque réglage s'applique tout de suite et s'enregistre : dans le profil du jeu s'il y en a un à l'écran, sinon dans le profil par défaut. Une session conservée compte comme « accueil ». |
| RG-PERF-03 | Un champ non réglé dans le profil d'un jeu est **hérité** du profil par défaut, champ par champ. |
| RG-PERF-04 | Le profil s'applique quand le jeu tourne ; à la fermeture ou au retour à l'accueil, le profil par défaut est rétabli. |
| RG-PERF-05 | Ce que le profil par défaut ne fixe pas retrouve sa valeur d'avant le jeu. **Seuls les réglages modifiés sont rétablis.** La fréquence GPU repasse en automatique. |
| RG-PERF-06 | Un réglage refusé par la machine n'empêche pas les autres et ne bloque jamais le jeu. |
| RG-PERF-07 | Le TDP n'est réglable qu'en mode *Perso* : le modifier bascule dans ce mode. |
| RG-PERF-08 | Une ligne que la machine ne propose pas est **masquée** ; une ligne bloquée pour l'instant reste visible et **dit pourquoi**. |
| RG-PERF-09 | La netteté n'apparaît qu'avec les filtres FSR et NIS. |
| RG-PERF-10 | **X** efface le profil du jeu ; il suit de nouveau le profil par défaut. |
| RG-PERF-11 | Le mode avion n'est pas un réglage enregistré : il est actif quand toutes les radios connues sont coupées. |
| RG-PERF-12 | Le pavé tactile et le gyroscope sont des réglages de la **console**, pas du profil d'un jeu. Le choix est enregistré, puis remis au démarrage et à chaque retour de la manette (veille, redémarrage d'InputPlumber). |
| RG-PERF-13 | Un capteur jamais réglé dans le menu garde l'état donné par la console ; un changement refusé affiche un message et n'est pas enregistré. |
| RG-PERF-14 | En jeu, le menu rapide montre le processeur (part de **tous** les cœurs) et la mémoire du jeu, en lecture seule. Un chiffre inconnu est absent (aucune ligne s'ils le sont tous) ; rien depuis l'accueil. |
| RG-PERF-15 | Une option de *Paramètres › Perfs & profils jeux › Graphismes* ajoutée au menu rapide suit RG-PERF-02, 03 et 10. Elle est masquée si son système manque ou si l'option dont elle dépend est coupée ; sans effet sur le jeu en cours (coupée pour Steam, extension Flatpak absente…), elle est grisée et dit pourquoi. |
| RG-PERF-16 | Une option qui ne change pas en jeu, ou dont le système n'a pas été chargé au démarrage du jeu, dit qu'elle s'appliquera au prochain démarrage. |
| RG-PERF-17 | Un système graphique qui échoue affiche un message ; le jeu démarre sans lui. |
| RG-PERF-18 | Les options de lancement d'un jeu Steam ne sont modifiées que Steam fermé, après une copie, et seulement par l'ajout ou le retrait de notre commande. Une ligne ambiguë n'est pas touchée. Un échec est dit, et le jeu démarre quand même. |
| RG-PERF-19 | Trois couches automatiques passent au-dessus du profil, sans jamais le modifier : *Profil secteur / batterie* (sur secteur, fixe TDP et fréquence ; sur batterie, les plafonne sans jamais les relever), puis le *mode éco* (plafond : il ne fait qu'abaisser ; il coupe aussi le boost CPU et baisse la luminosité, rendue ensuite sauf si le joueur l'a changée) ; sur l'accueil, un plafond 60 Hz / 8 W. Une couche retirée rend la main à ce qu'il y a dessous, avec sa valeur **du moment**. Elles valent aussi pour un jeu sans aucun réglage. |
| RG-PERF-20 | Un réglage fait à la main sur un champ d'une couche l'annule : la valeur choisie reste, le reste de la couche garde la sienne jusqu'à la fermeture du jeu. Le jeu suivant retrouve les couches entières. Le mode éco se réarme après une charge, le profil secteur / batterie au prochain branchement ou débranchement. |
| RG-PERF-21 | Un plafond ne quitte pas le mode `low-power` (sauf si le profil secteur l'a déjà fait). Celui de la batterie ne le quitte pas non plus. |
| RG-PERF-22 | La consommation d'un jeu est relevée une fois par minute, sur batterie et jeu à l'écran seulement, et moyennée par TDP (ou mode) et limite d'images. Rien n'est affiché avant 5 min. Le launcher ne change aucun réglage d'après ces chiffres : il estime l'autonomie et donne des conseils, sur batterie seulement, deux au plus. |
| RG-PERF-23 | La fréquence d'écran suit la limite d'images, depuis le menu rapide, la configuration de jeu et les Paramètres : la plus basse fréquence de l'écran qui en est un multiple, sinon la plus basse qui suffit, la plus haute sans limite. Remettre la limite à « hériter » retire aussi la fréquence qu'elle avait amenée ; une fréquence choisie autrement reste. Une fréquence au-dessus de la plus basse est écrite à côté de la limite. |
| RG-PERF-24 | *Optimiser ce jeu* n'enregistre rien avant d'avoir fini. L'arrêter rétablit le profil du jeu ; fermer le jeu l'arrête ; un TDP changé entre-temps l'arrête et reste. Une pause ou un menu recommence l'essai en cours. |
| RG-PERF-25 | La résolution de rendu ne vaut que pour un jeu lancé par Steam, à son prochain lancement, et ne passe jamais à l'application suivante. Elle est réécrite une fois dès que le processus du jeu est suivi : Steam impose la sienne juste avant de le créer. Un refus n'empêche pas le lancement. |
| RG-PERF-26 | Un choix d'autonomie (*Autonomie max*, *Équilibré*, *Performance*) écrit des réglages ordinaires, modifiables ensuite un par un ; les profils des jeux ne bougent pas. |

## 6. Batteries et notifications — `RG-NOT`

Code : `app/low_battery_alerts.dart`, `app/in_game_notice.dart`,
`features/battery/application/low_battery_tracker.dart`,
`shared/notifications/`. Tests : `low_battery_test.dart`, `toast_test.dart`.

| N° | Règle |
|---|---|
| RG-NOT-01 | Machine : une alerte **sous 15 %**, une autre à **5 %**, une seule fois chacune par décharge. Brancher réarme les deux. |
| RG-NOT-02 | Manette : une alerte à 25 % ou moins (ou au niveau « faible » du pilote). Elle se réarme quand la manette est vue en charge ou rechargée, pas quand elle se déconnecte. |
| RG-NOT-03 | Au-dessus d'un jeu, l'alerte s'affiche sans le mettre en pause ni lui prendre la manette. |
| RG-NOT-04 | Un message à la fois, 4 s. Les alertes de batterie et les avis du mode éco passent l'un après l'autre ; une nouvelle du mode éco remplace la précédente. |
| RG-NOT-05 | Toute action refusée ou ratée donne un message d'erreur **traduit**. Rien n'échoue en silence. |

## 7. Configuration et paramètres — `RG-CFG`

Code : `config/`, `providers/config_providers.dart`, `features/settings/`.
Tests : `config_test.dart`, `config_reload_test.dart`,
`settings_merge_test.dart`, `settings_navigation_test.dart`.

| N° | Règle |
|---|---|
| RG-CFG-01 | `config.toml` est la source de vérité et peut être modifié à la main. Il est créé au premier démarrage. |
| RG-CFG-02 | Une modification externe est relue 300 ms après la dernière écriture. Un fichier invalide **ne remplace pas** la configuration en cours : une erreur s'affiche. |
| RG-CFG-03 | Un réglage est actif dès qu'il est enregistré ; si l'écriture échoue, l'ancienne valeur reste et une erreur s'affiche. |
| RG-CFG-04 | Deux enregistrements rapprochés ne s'écrasent pas : seuls les champs réellement modifiés sont repris. |
| RG-CFG-05 | Une valeur hors limites est ramenée dans les limites : `ui_scale` 0,75–1,5, `home_row_limit` 6–100, `grid_columns` 3–10, `sound_volume` 0–1. |
| RG-CFG-06 | Un réglage à plusieurs valeurs (nombre ou liste) se modifie en brouillon : **A** entre dans la ligne, **←/→** changent, **A** enregistre, **B** annule. Une valeur inchangée n'écrit rien ; une valeur hors liste est conservée. Un interrupteur bascule dès **A**. |
| RG-CFG-07 | Les dossiers inconnus de cette version dans `folder_sources` sont conservés à l'enregistrement. |
| RG-CFG-08 | Changer de langue confirme dans la langue choisie. |
| RG-CFG-09 | `animations` (*Apparence › Animations de l'interface*, actif par défaut) coupé, chaque changement est immédiat, dans la fenêtre principale comme dans la fenêtre Guide. L'option d'accessibilité du système coupe les animations quel que soit le réglage. Une animation ne retarde jamais une entrée. |

## 8. Où sont les données

| Fichier | Contenu | Si absent ou illisible |
|---|---|---|
| `~/.config/switch-launcher/config.toml` | réglages, applications ajoutées, favoris, masquées | absent : recréé ; illisible en cours de route : RG-CFG-02 |
| `$XDG_STATE_HOME/switch-launcher/history.json` | historique | historique vide |
| `$XDG_STATE_HOME/switch-launcher/play_time.json` | temps de jeu par application | aucun temps joué |
| `$XDG_STATE_HOME/switch-launcher/energy_log.json` | consommation par jeu, par TDP et limite d'images | aucune mesure |
| `$XDG_STATE_HOME/switch-launcher/perf_profiles.json` | profils de performance | profils vides |
| `$XDG_STATE_HOME/switch-launcher/launcher.log` | journal, tourné à 1 Mio | le launcher tourne sans |

`$XDG_STATE_HOME` vaut `~/.local/state` par défaut. Ce qu'on peut vouloir écrire à
la main va dans `config.toml` ; ce que le launcher note tout seul au fil des
parties (historique, temps de jeu, consommation, profils de performance) va dans `$XDG_STATE_HOME`.
