# Changelog

## 0.5.0 — 2026-12-31

Nouveautés :

- catalogue : jaquettes et infos en ligne (Steam/SteamGridDB), synchro globale et fond dynamique sur sélection
- perf : calcul RAM/VRAM unifié (APU) et affichage côte à côte dans le menu rapide

Corrections :

- ui : bordure de focus stable et ombre non coupée sur les bords de l'accueil
- lifecycle : nettoyage des scopes systemd orphelins et garde de déploiement

Améliorations :

- ci : cache par hash, --changed, bundles de tests et build_embedder incrémental

## 0.4.0 — 2026-12-30

Corrections :

- accueil : éviter la recréation de TileRow lors de l'ajout du premier favori
- réseau : synchroniser autoconnect WireGuard pour respecter la sélection au réveil
- paramètres : revue complète (FilePanel, config TOML, UX, perf, découpage) et retrait overscan
- game-config : bulle d'aide, resetAll sûr, bornes matérielles et découpage perf

## 0.3.4 — 2026-12-30

Corrections :

- perfs : toujours afficher la section Avancé dans Perfs & profils jeux

## 0.3.3 — 2026-12-30

Corrections :

- cycle-de-vie,ui : TimeoutStopSec pour systemd-run, overscan sans flou et pastille favori sur la rangée

## 0.3.2 — 2026-12-30

Nouveautés :

- cycle-de-vie : lancement direct systemd-run --scope, OOMPolicy/MemoryHigh, cgroup.kill/StopUnit et détection auto umu-run

## 0.3.1 — 2026-12-30

Nouveautés :

- perfs : limite VRAM, télémétrie VRAM/GTT, Auto-TDP, 3 paliers TDP, limite thermique, CPU max et plage GPU

## 0.3.0 — 2026-12-28

Nouveautés :

- console : stockage SSD/SD/USB, modules système, sauvegarde config, minuterie de veille, calibrage overscan, volume par sortie et overrides par jeu
- autonomie : Autonomie max en un choix, assistant Optimiser ce jeu, résolution de rendu et limites de batterie tenues
- navigation : oubli Bluetooth confirmé, sous-pages quittées par B seul, catégories qui retiennent leur ligne
- navigation : manettes et Bluetooth côte à côte, couleurs choisies dans un bloc
- ui : barre haute épurée, bouton Steam Big Picture, grille d'un bord à l'autre
- ui : boutons de l'accueil agrandis et centrés, grille pleine hauteur, sorties audio identifiées
- ui : thème éclairci, accueil épuré, luminosité grisée sur écran externe
- ui,theme : refonte 1:1 des maquettes, nettoyage thème et suite verte
- ui : Bazzite UI migration, ISO Google Studio layout, i18n and store wiring
- applications : liste des applications installées pour l'ajout manuel
- réseau : option pour rester sur la borne Wi-Fi en service
- réseau : page d'un réseau Wi-Fi, choix de la bande et relance du pilote
- … et 1 autres changements

Corrections :

- énergie : régler l'EPP même quand des cœurs CPU sont coupés
- navigation : aller-retour exact, B ramène d'où l'on vient, plus de touche muette
- inputplumber : ignore CEC Remote, filter ForceFeedback loss and verify targets
- santé : état du système entièrement en français, avertissements du Journal en jaune
- led : resynchroniser le profil après déconnexion et mettre à jour quick-menu.jpg
- led,audio,perf : gérer la sourdine, les erreurs LED transitoires et éviter le rebond 144 Hz
- énergie : ne plus relever le TDP d'un jeu sur batterie

Améliorations :

- architecture : packages modulaires matériel/réseau/audio/bluetooth, socle anti-crash et découpage des gros fichiers
- matériel : découverte sysfs dynamique LED/vibrations, EPP transactionnel et libellés agnostiques
- ui : réglages branchés sur un point d'entrée unique, thème commun et code mort retiré
- game-config : unify GameConfigView, remove legacy GameConfigPage, wire panel refresh

## 0.2.0 — 2026-12-25

Nouveautés :

- réseau : importer un tunnel WireGuard depuis un téléphone

## 0.1.0 — 2026-12-25

Nouveautés :

- mise à jour : n'accepter que les releases signées
- release : publication locale avec montée de version automatique
- mise à jour : versions côte à côte, rollback fiable et installateur dans l'archive
- legion-go,qol : blindage session, diagnostic/secours, correctifs et QoL console
- paramètres,menu rapide : Wi-Fi, Bluetooth et WireGuard
- réseau : Wi-Fi et WireGuard par NetworkManager
- embedder : pointeur, tactile, molette et curseur
- embedder : envoyer flutter/lifecycle selon le focus clavier
- embedder : clavier sous Wayland et X11
- embedder : cadencer Wayland sur wl_surface_frame
- embedder : répondre au vsync à la fréquence de l'écran
- legion,quick-menu,embedder : batterie C++, alerte manette, refonte menu rapide et resize dynamique X11
- … et 92 autres changements

Corrections :

- deploy : rallumer les écrans après la mort du launcher
- veille,dock : écrire tous les écrans dès la création de l'arbitre
- bluetooth : retirer le signal de l'état et du tri des appareils
- bluetooth : ne plus publier un état égal au précédent
- deploy : le service systemd est le seul lanceur sous Sway
- bench : remettre la fenêtre du Guide au-dessus avant la capture X11
- embedder : suivre l'échelle de l'écran de l'accueil
- embedder : ouvrir le Guide sur l'écran de la vue principale
- embedder : envoyer les langues du système au moteur
- bench : couper aussi le bus système
- manettes : garder le curseur sur le même appareil pendant une recherche
- bench : partie home du banc de rebuilds
- … et 62 autres changements

Améliorations :

- bluetooth : actions et décodage D-Bus partagés
- guide : retirer SurfaceTrace et le dessin du Guide masqué
- guide : retirer aboveApplicationsOnly
- linux : supprimer le runner GTK
- guide : ne plus reconstruire l'accueil à la première ouverture du Guide
- deploy : deploy_legion.sh ne déploie plus que l'embedder
- deploy : une seule session Bazzite, avec l'embedder
- deploy : installer l'embedder sur le PC Debian / Sway
- embedder : retirer les accesseurs sans appelant
- embedder : un seul état par vue, partagé entre les deux threads
- tool : le banc de la fenêtre Guide ne mesure que l'embedder
- tool : le banc de reconstructions tourne sur l'embedder natif
- … et 63 autres changements
