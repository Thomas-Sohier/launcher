# Plan — Gestion des manettes

## 1. Définir l’écran « Manettes »

Créer une page dédiée, accessible depuis le bouton **Manettes** du dock :

- liste des manettes connectées ;
- nom et chemin système (`/dev/input/eventN`) ;
- état connecté/déconnecté ;
- bouton **Actualiser** ;
- message clair si aucune manette n’est détectée.

## 2. Brancher les données existantes

Réutiliser l’infrastructure déjà présente :

- `connectedGamepadsProvider` pour la liste ;
- `inputDevicesProvider` pour les changements ;
- `InputService.rescan()` pour actualiser ;
- détection automatique toutes les 3 secondes déjà assurée sous Linux.

## 3. Ajouter la navigation

- Faire ouvrir `/controllers` par `DockAction.controllers`.
- Permettre une navigation complète à la manette.
- **A** : sélectionner ou tester une manette.
- **B** : revenir à l’accueil.
- Conserver correctement le focus au retour.

## 4. Ajouter une fiche par manette

Afficher pour chaque périphérique :

- nom ;
- chemin evdev ;
- statut de connexion ;
- dernière activité ;
- test des boutons, gâchettes et sticks en temps réel ;
- indication du bouton Guide détecté.

Cette étape nécessitera d’enrichir `InputDeviceInfo` et les événements exposés par `launcher_input`.

## 5. Ajouter les actions utiles

Dans la fiche :

- **Tester les entrées** ;
- **Réassigner le bouton Guide** ;
- **Rechercher à nouveau les manettes** ;
- éventuellement calibrer les zones mortes des sticks.

L’appairage Bluetooth restera hors application dans un premier temps, car il nécessite une intégration avec BlueZ.

## 6. Gérer les erreurs

Afficher des diagnostics compréhensibles :

- permissions insuffisantes sur `/dev/input` ;
- manette détectée mais non lisible ;
- pilote absent ou incompatible ;
- déconnexion pendant un test ;
- conseils `xpadneo` pour la manette Xbox cible.

## 7. Tests

- Tests unitaires avec `ManualInputService`.
- Tests de connexion et déconnexion à chaud.
- Tests de navigation clavier/manette.
- Goldens de la liste vide, d’une manette et de plusieurs manettes.
- Validation finale sur Debian 12 avec la manette Xbox Bluetooth.

## Découpage conseillé

1. **MVP** : page, liste, actualisation et retour.
2. **Diagnostic** : permissions, pilote et connexion.
3. **Test interactif** : visualisation des boutons et sticks.
4. **Configuration avancée** : Guide et zones mortes.
5. **Optionnel** : appairage Bluetooth via BlueZ.
