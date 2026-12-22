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

## Éléments restant à valider

1. **Backend de développement Windows.** Introduire des contrats d'entrée et de gestion d'applications avec implémentations Linux et simulées, sélectionnées par injection Riverpod. Aujourd'hui, les services concrets utilisent evdev, Sway, les signaux POSIX et `/proc`. Pouvoir naviguer dans un test Flutter ne valide pas ces services sous Windows.
2. **Travail bloquant côté Linux.** `AppController` parcourt `/proc` et lit les fichiers `stat` de façon synchrone sur l'isolate principal. Mesurer le coût avec beaucoup de processus, puis déplacer ce travail vers un service asynchrone ou un isolate. Les scans evdev dans l'isolate d'entrée ne sont pas le même problème.
3. **Performance sur cible.** Le carrousel limite les tuiles montées, mais les temps build/raster, allocations et mémoire des images doivent encore être profilés sur une build Linux réelle.
4. **Captures reproductibles.** Injecter une horloge fixe et fournir les mêmes polices dans les tests Linux et Windows avant de renouveler les références golden. Les cas 720p / 4K, liste vide, titre long et branchement de manette restent à compléter.
5. **Validation matérielle et intégration.** Tester Sway, evdev, groupes de processus, RetroArch sur la cible kiosk ; ces vérifications ne sont pas remplaçables par les tests headless.

## Mesure sur la cible

Profiler une build Linux en mode profile : navigation continue au gamepad, ouverture du Guide, changement de section, jaquettes volumineuses et nombreuses applications. Observer séparément durée du thread UI, rasterisation, allocations et mémoire des images. Un `RepaintBoundary` isole la peinture ; il ne bloque pas les rebuilds et ne garantit pas une mise en cache GPU. Les compteurs de tests mesurent les builds/services, mais ne remplacent pas ce profilage. Éviter d'en ajouter partout sans mesure.

## Seconde passe — 22 décembre 2026

Audit des abonnements et de l'état, mesuré en comptant les widgets reconstruits
dans un test (pas de mesure sur la console). Avant correction : 92 widgets pour
un cran de volume dans le menu rapide, 47 pour un déplacement dans la
confirmation d'alimentation ; l'accueil était déjà fin (26 par déplacement,
aucune tuile). Le détail des changements est dans `TODO.md` § Architecture, les
règles à suivre dans [guide-developpeur.md](guide-developpeur.md) § 4 et 5, et
les tests `modal_rebuild_test.dart`, `quick_menu_rebuild_test.dart` et
`provider_disposal_test.dart` empêchent un retour en arrière.

## Parcours de `/proc` — 22 décembre 2026

Répond au point 2 ci-dessus. Mesuré en Dart compilé sur le poste de
développement (435 processus), pas sur la console : trouver les processus d'une
application passe de 15 ms, presque une image à 60 Hz, à 4,6 ms. `ProcFs` lit
par `readSmallFile` (`launcher_linux_ffi`) et analyse `stat` sans chaîne. Le
même parcours en C prend 2,7 ms : le langage n'était pas le problème. L'attente
d'un jeu Steam, qui recommence toutes les 250 ms pendant l'écran de lancement,
tourne dans un isolate.

Écarté : ne suivre que `/proc/<pid>/task/<tid>/children`. Il faut une lecture
par thread (2,3 ms pour un seul processus de 400 threads), donc le coût suit la
taille du jeu.
