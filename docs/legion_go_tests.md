# Essais réels sur la Legion Go

À dérouler console en main, dans l'ordre : les premiers essais conditionnent les
suivants. Écrit le 21/12/2026 pour la version `f08c8eb` (menus en jeu refaits,
fin du sondage). Rien de ce qui suit n'a encore été vérifié sur la console.

Cocher ce qui passe. Sinon, noter sous la ligne ce qui s'est passé **et
l'heure** : elle suffit à retrouver le passage dans le journal.

## 0. Préparer

- [ ] Console à jour : build et déploiement selon
      [`legion_go_runbook.md`](legion_go_runbook.md) §2 et §3 (Claude peut s'en
      charger, console allumée et libre).
- [ ] Console en mode jeu, **sur batterie**, chargée à plus de 50 %.
- [ ] Trois jeux déjà lancés une fois : un Steam, un non-Steam (Prey, Ryujinx…)
      et un léger. Une manette sans fil, si possible.
- [ ] Suivre le journal depuis le PC :

```bash
ssh thomas@10.0.0.76 'tail -f ~/.local/state/switch-launcher/launcher.log'
```

Valeurs réellement en place, à lire pendant un jeu (sur la console, par SSH) :

```bash
# Propriétés absentes = valeurs par défaut de gamescope
# Limite d'images réellement active : GAMESCOPE_LIMITER_FEEDBACK = 1
DISPLAY=:0 xprop -root GAMESCOPE_FPS_LIMIT GAMESCOPE_LIMITER_FEEDBACK GAMESCOPE_NEW_SCALING_FILTER GAMESCOPE_SHARPNESS
# Profil de puissance, puis TDP (n'existe qu'en « Perso »)
M='com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1'
busctl --user get-property $M.PerformanceProfile1 PerformanceProfile
busctl --user get-property $M.TdpLimit1 TdpLimit
```

## 1. Bases

- [ ] L'accueil s'affiche, la manette, le tactile et le son répondent.
- [ ] Un jeu Steam se lance, sans rester sur « Démarrage… » ni planter.
- [ ] Un jeu non-Steam se lance, et la manette y fonctionne.
- [ ] Quitter le jeu **depuis son propre menu** ramène tout de suite à l'accueil
      (Steam et non-Steam).
- [ ] Après plusieurs minutes de jeu, l'accueil affiche tout de suite la bonne
      heure, avec la même tuile sélectionnée.
- [ ] Volume + / − : un seul cran par appui, à l'accueil et en jeu.
- [ ] Après les essais, `grep '\[frames\]'` dans le journal : les `Hz` sont ceux
      de l'écran ; noter les écrans avec des images hors budget
      ([runbook](legion_go_runbook.md#lire-les-logs-du-launcher)).

## 2. Menu de droite (Legion R), en jeu

- [ ] Il s'ouvre par-dessus le jeu, qui **continue** derrière.
- [ ] La manette ne commande plus le jeu tant que le menu est ouvert, et le
      commande de nouveau dès qu'il est fermé.
- [ ] Heure, batterie et temps restant sont justes, et à jour à chaque ouverture.
- [ ] Batterie de la manette sans fil affichée, si elle la donne.
- [ ] Luminosité et volume changent vraiment.
- [ ] Wi-Fi, Bluetooth et Avion basculent, puis reviennent.
- [ ] Pavé tactile et Gyroscope basculent et gardent leur état après une veille.
- [ ] Le menu rouvre sur la dernière ligne utilisée.
- [ ] Tout tient à l'écran, *Avancé* ouvert compris.
- [ ] Tactile : tuiles, choix du mode, curseurs.

Lignes absentes ou bloquées (les noter, avec la raison affichée) :

> …

## 3. Réglages de performance

Mettre *Stats* sur « Détaillé » pour voir l'effet.

- [ ] **Stats** : chaque niveau change l'affichage sans relancer le jeu.
- [ ] **Images/s** : 30, 48, 60, 72, 144 proposés et respectés par le compteur ;
      « FPS illimités » libère.
- [ ] **Mode** : Éco, Équilibré, Perf et Perso changent les watts affichés.
- [ ] **TDP** depuis un autre mode que Perso : passe seul en Perso, sans message
      d'erreur. Délai constaté : … s (limite : 2 s)
- [ ] **TDP** à 8 W puis 20 W : watts et images/s suivent.
- [ ] **Fréquence GPU** : une valeur basse se voit, « Automatique » la relâche.
- [ ] **Image**, jeu réglé en 1280×800 : différence visible entre Lisse, FSR et
      Pixels nets.
- [ ] **Netteté** (avec FSR) : 20 est plus net que 0. Elle disparaît avec Lisse.
- [ ] Dix appuis rapides sur le TDP : la valeur finale est la bonne.

## 4. Profil par jeu

- [ ] Régler 40 images/s dans le jeu A : l'en-tête dit « A · Profil du jeu » et
      « Modifié ».
- [ ] **Ouvrir le menu Guide puis reprendre : toujours 40 images/s** (bug
      corrigé, le plus important de cette partie).
- [ ] Retour à l'accueil, jeu gardé en pause : le profil par défaut revient.
      Reprendre le jeu : 40 images/s de nouveau.
- [ ] Fermer puis relancer A : la carte de démarrage résume le profil, et il
      s'applique.
- [ ] Lancer B : il n'hérite pas des réglages de A.
- [ ] **X** réinitialise A sur le profil par défaut.
- [ ] À l'accueil avec un jeu en pause, Legion R règle le « Profil par défaut ».
- [ ] **Y pendant un démarrage** ouvre le profil dès que le jeu tourne :
      non-Steam, puis Steam.
- [ ] Redémarrer la console : les profils sont conservés.

## 5. Menu de gauche (Legion L)

- [ ] Le jeu se met en pause ; jaquette et durées sont justes.
- [ ] *Reprendre*, et **B**, rendent le jeu avec le son et la manette.
- [ ] *Retour au launcher* garde le jeu en pause en première tuile.
- [ ] *Changer de jeu* : 3 derniers jeux, confirmation, l'ancien se ferme
      vraiment, le nouveau démarre. **B** à la confirmation revient à la liste.
- [ ] *Profil du jeu*, et **Y**, ouvrent le menu de droite par-dessus ; **B**
      revient sur la même ligne.
- [ ] Legion L avec le menu de droite ouvert : passe au menu de gauche sans
      clignoter ni revenir au jeu.
- [ ] *Fermer le jeu* demande confirmation, *Annuler* d'abord.
- [ ] Tactile sur chaque ligne et dans les confirmations.

## 6. Veille et branchements

- [ ] *Mettre en veille* depuis le menu, puis réveil : menu toujours là, jeu
      toujours en pause, puis reprise normale.
- [ ] Bouton power en plein jeu : veille, et le réveil ne rendort pas.
- [ ] Après réveil : manette, Legion L, Legion R, volume et power répondent.
- [ ] Détacher puis rattacher les manettes de la console, en jeu et à l'accueil.
- [ ] Brancher puis débrancher une manette externe en jeu.
- [ ] Le jeu Steam ne voit qu'**une** manette.

## 7. Alerte de batterie faible

À faire en dernier : il faut descendre sous 15 %.

- [ ] Sous 15 % en jeu : le message s'affiche environ 4 s **par-dessus le jeu**.
- [ ] Pendant le message, le jeu ne se met pas en pause et garde la manette.
- [ ] Une seule alerte à 15 %, une autre à 5 %. *(Enregistrer sa partie avant.)*
- [ ] Rebrancher, recharger au-dessus de 15 %, redescendre : l'alerte revient.
- [ ] Manette sans fil faible : alerte en jeu, ou seulement au retour à
      l'accueil ? Noter le modèle : …

## 8. Watts et mémoire

Sur batterie, luminosité fixe, Wi-Fi allumé, chaque relevé après 2 min sans rien
toucher. Par SSH :

```bash
upower -i "$(upower -e | grep -m1 BAT)" | grep energy-rate      # watts
top -b -d 10 -n 2 -p "$(pgrep -d, -x switch_launcher)" | tail -n 1   # % d'un cœur
grep Pss: /proc/$(pgrep -x switch_launcher)/smaps_rollup     # Ko
```

| Situation | Watts | CPU launcher | Mémoire launcher |
|---|---|---|---|
| Accueil, sans rien toucher | | | |
| Jeu A, sans limite | | | |
| Jeu A, 40 images/s et 10 W | | | |
| Jeu A, menu de droite ouvert | | | |
| Jeu gardé en pause, à l'accueil | | | |

- [ ] CPU du launcher proche de 0 % à l'accueil et en jeu.
- [ ] Veille d'une nuit : … % au coucher, … % au réveil, durée … h.

## 9. À essayer avant de les ajouter aux menus

Rien à cocher dans le launcher : ces essais disent si la fonction vaut le coup.
Claude peut lancer les commandes pendant que tu regardes l'écran.

- [ ] **VRS** : gain et perte de qualité dans un jeu lourd.
- [ ] **Capture d'écran** par gamescope : image correcte, sans ralentissement.

## 9 bis. Autonomie

Validé le 27/12/2026 sauf mention contraire.

- [x] *Paramètres › Énergie & écran › Ce qui compte le plus › Autonomie max* :
      sur batterie, un jeu réglé à 18 W passe à 8 W et 60 Hz (14,6 W pour toute
      la machine sur l'écran titre de Longshot, ~22,7 W relevés à 18 W le même
      jour).
- [x] TDP changé à la main dans un jeu (14 W), puis un autre jeu lancé : ce
      dernier retrouve le plafond de batterie (profil à 10 W, 8 W appliqués).
- [x] *Optimiser ce jeu* (sinon : `$GAMESCOPE_STATS` est vide dans
      l'environnement du launcher) : écran titre de Longshot, de 12 à 5 W en
      gardant ~59 images/s ; valeur gardée dans le profil. MangoHud au même
      moment : 59,3 images/s en moyenne, mais 37 pour le 1 % le plus lent.
- [ ] Le même essai en pleine partie, dans une scène chargée.
- [x] Menu Guide ouvert sur un jeu en pause : luminosité baissée puis écran
      éteint au délai choisi ; la première touche ne fait que rallumer.
- [ ] Pendant l'essai : ouvrir le menu, mettre en pause, fermer le jeu.
- [ ] Sous 30 % de batterie : luminosité baissée, boost coupé, tout revient au
      branchement.
- [ ] *Économie de rétroéclairage* : ligne présente, watts à 0 puis 3, couleurs
      acceptables ; la valeur tient après une veille.
- [x] *Résolution de rendu* 1280 × 800 sur SpeedRunners : fenêtre du jeu en
      1280 × 800, image plein écran, launcher net, taille rendue à la fermeture.
- [ ] La même avec FSR et un jeu 3D (Proton) : watts gagnés face à 2560 × 1600.

## 10. Pause par cgroup

- [ ] Un jeu Steam (Proton) : pause, reprise avec le son, fermeture ; Steam
  reste ouvert.
- [ ] Un jeu Flatpak : pause et reprise.
- [ ] Un jeu en pause pendant une veille, puis repris.
- [ ] Un jeu en pause, puis passage au Bureau : le jeu ne reste pas en mémoire.
- [ ] Menu rapide en jeu : la ligne *Processeur · Mémoire* apparaît, mémoire
  comprise (contrôleur `memory` actif sur Bazzite), et concorde avec
  `systemd-cgtop --user` (CPU de `systemd-cgtop` en % d'un cœur : le diviser par
  le nombre de cœurs ; sa mémoire compte le cache, donc plus haute). Jeu Steam,
  puis jeu Flatpak.

## 11. Graphismes (FSR 4, MAKO)

- [ ] *Paramètres › Perfs & profils jeux › Graphismes* : FSR 4 « Détecté » ; MAKO aussi une fois
  installé, sans relancer le launcher.
- [ ] Prey avec *Remplacer FSR 3.1 par FSR 4* et l'indicateur : version lue : …
- [ ] Prey avec MAKO en ×2, puis cible 120 depuis le menu rapide : effet
  immédiat, *Mesures de MAKO* concordantes.
- [ ] Pause, reprise, fermeture du jeu avec MAKO : aucun processus `mako` restant.
- [ ] Ryujinx (`Ryujinx.sh`, Vulkan) avec MAKO : le jeu démarre, *Mesures de
  MAKO* s'affiche.
- [ ] **Steam, sur un seul jeu solo d'abord** : fermer Steam, *MAKO dans les jeux
  Steam* pour ce jeu, le lancer. Vérifier *Mesures de MAKO*, la ligne dans
  *Propriétés › Options de lancement*, et qu'elle y est encore après avoir
  fermé puis rouvert Steam (synchronisation).
- [ ] Le même jeu lancé depuis Steam, sans le launcher : il démarre, sans MAKO.
- [ ] Réglage coupé, jeu relancé Steam fermé : l'option a disparu.
- [ ] Une application Flatpak avec l'extension MAKO de son runtime : même
  contrôle ; sans l'extension, la ligne du menu rapide est grisée et le dit.
- [ ] Limite d'images à 60 avec ×2 : le jeu dessine 30 images.

## En cas de blocage

- Manette sans effet ou écran figé : ne pas forcer l'extinction tout de suite,
  suivre [`legion_go_runbook.md`](legion_go_runbook.md) §5 (état de la manette,
  fenêtre au premier plan).
- Garder le journal : `~/.local/state/switch-launcher/launcher.log` (et
  `launcher.log.1`).
- Un défaut confirmé va dans [`BUGS.md`](../BUGS.md) ; un essai réussi se coche
  aussi dans [`TODO.md`](../TODO.md).

## Notes

> …
