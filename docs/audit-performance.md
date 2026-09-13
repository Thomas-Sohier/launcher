# Audit Flutter / Riverpod — 13 septembre 2026

Cette première passe couvre la composition UI, les abonnements Riverpod, le bootstrap et les interfaces des services. Les modifications ciblent les invalidations évitables ; aucun gain de FPS ou de mémoire n'a été mesuré sur une machine Linux.

## Corrections appliquées

- **Accueil :** `HomeContainer` ne surveille plus tout le focus ni chaque sélection de l'overlay. Le contenu observe la section ; un adaptateur proche du carrousel observe la tuile et la région actives. La barre d'état et le fond restent en place pendant la navigation. Le dock conserve ses sélecteurs par bouton, les indicateurs leurs sélecteurs par pastille.
- **Overlay :** sa présence dépend uniquement de sa visibilité. Changer Resume / Quit / Settings met à jour les boutons concernés sans reconstruire l'accueil ni recréer le menu complet.
- **Dimensions :** suppression de `screenSizeProvider` et de sa mutation en microtask depuis `MaterialApp.builder`. Un seul `LayoutBuilder` calcule les métriques, y compris overscan, ratio, arrondis et échelle, et les transmet au dock et aux indicateurs. L'égalité des métriques prend maintenant en compte les arrondis.
- **Composition :** `HomeScreen` reste un composant sans Riverpod et expose des builders recevant les métriques pour composer ses zones. Les adaptateurs Riverpod sont proches des zones réactives. Les modèles de réglages et d'overlay sont extraits des fichiers de widgets ; les notifiers n'importent plus ces vues.
- **Thème :** suppression du deuxième provider de thème dans `theme.dart`. Le provider de `config_providers.dart` reste l'unique instance mise en cache ; le modèle visuel ne dépend plus de Riverpod.
- **Images :** suppression de `existsSync` pendant le build du fond ; fallback via `errorBuilder`. Résolution de chemins partagée pour Windows et Linux. Clés des tuiles basées sur l'identifiant de configuration, et non sur le titre potentiellement dupliqué. Décodage avec une seule dimension pour préserver le ratio original, puis recadrage par `BoxFit.cover`.
- **Bootstrap :** la configuration est lue pour l'initialisation sans transformer chaque sauvegarde en redémarrage du shell. Les services conservent leurs mécanismes de mise à jour dédiés. Le host observe le notifier du shell plutôt que son mode ; le routeur est libéré à la destruction du provider.

## Validation

Les tests unitaires existants ont été remis en cohérence avec les constructeurs actuels. Deux tests de régression couvrent l'absence de redémarrage du bootstrap et la conservation des sous-arbres sans changement pendant la navigation (y compris deux applications ayant le même titre).

Les tests de captures utilisent maintenant les providers injectés, chargent une police depuis le SDK actif sous Windows et préchargent la même variante redimensionnée que les tuiles. Les images de référence et les jaquettes suivies par Git sont conservées. Les comparaisons pixel à pixel restent en échec : les anciennes références ne correspondent pas exactement au rendu actuel. L'horloge réelle et les polices dépendantes de l'environnement empêchent aussi une comparaison reproductible. La capture 1080p finale a été inspectée visuellement, mais cela ne remplace pas une suite golden verte.

## Priorités suivantes

1. **Backend de développement Windows.** Introduire des contrats d'entrée et de gestion d'applications avec implémentations Linux et simulées, sélectionnées par injection Riverpod. Aujourd'hui, les services concrets utilisent evdev, Sway, les signaux POSIX et `/proc`. Pouvoir naviguer dans un test Flutter ne valide pas ces services sous Windows. Faire converger clavier de développement et gamepad vers les mêmes intentions de navigation.
2. **Cycle de vie observable.** Exposer un snapshot immuable via Riverpod à partir des événements du contrôleur. `appControllerProvider` expose une instance mutable : observer son identité ne rend pas ses champs `active` et `state` réactifs. Le titre de l'overlay est actuellement relu à son ouverture. Garder les profils pausable / realtime / background pour distinguer les besoins des applications, notamment Moonlight.
3. **Travail bloquant côté Linux.** `AppController` parcourt `/proc` et lit les fichiers `stat` de façon synchrone sur l'isolate principal. Mesurer le coût avec beaucoup de processus, puis déplacer ce travail vers un service asynchrone ou un isolate. Les scans evdev dans l'isolate d'entrée ne sont pas le même problème.
4. **Propriété et fermeture des ressources.** Dans `swayBootProvider`, un échec après l'ouverture du premier socket ne ferme pas systématiquement celui-ci : le nettoyage des sockets est dans un `catch` autour d'un appel nullable. Clarifier qui possède les clients IPC et leur fermeture, y compris pendant une initialisation interrompue. Amorcer aussi les abonnements de périphériques depuis `InputService.currentDevices` pour ne pas perdre le premier événement broadcast.
5. **Réglages et grandes bibliothèques.** `SettingsContainer` observe encore toute la navigation des réglages. Appliquer la séparation sidebar / contenu / aide si les mesures le justifient. `PageIndicator` crée une pastille par entrée : pour de grandes listes, préférer un indicateur borné ou un compteur. Le carrousel limite déjà les tuiles montées, mais les sauts rapides entre sections pendant une animation méritent une vérification visuelle.
6. **Tests de rendu reproductibles.** Injecter une horloge fixe et fournir les mêmes polices dans les tests Linux et Windows avant de renouveler les références. Ajouter ensuite les cas 720p / 4K, liste vide, titre long, changement de section et branchement de manette.

## Mesure sur la cible

Profiler une build Linux en mode profile : navigation continue au gamepad, ouverture du Guide, changement de section, jaquettes volumineuses et nombreuses applications. Observer séparément durée du thread UI, rasterisation, allocations et mémoire des images. Un `RepaintBoundary` isole la peinture ; il ne bloque pas les rebuilds et ne garantit pas une mise en cache GPU. Éviter d'en ajouter partout sans mesure.
