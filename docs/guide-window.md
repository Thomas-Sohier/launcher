# Fenêtre Guide secondaire (prototype)

Le runner Linux contient une preuve de faisabilité pour le menu Guide : une
seconde `FlView` partage le moteur Flutter principal et est hébergée par une
fenêtre `gtk-layer-shell` sur la couche `overlay` de Sway. Elle est ancrée aux
quatre bords, ne réserve aucune zone exclusive et réutilise le même
`ProviderScope` que l'accueil.

## Dépendance native

Le build cible doit fournir le paquet de développement correspondant :

```bash
sudo apt install libgtk-layer-shell-dev
```

Le fichier pkg-config attendu est `gtk-layer-shell-0.pc`. Si la dépendance
n'est pas présente, CMake compile volontairement un fallback mono-vue : le
pont natif répond `unsupported` et le menu reste rendu dans la fenêtre
principale. Cela permet aux tests et aux builds de développement de rester
exécutables, mais ne fournit pas la superposition.

Le minimum Flutter est désormais **3.47.0**. Le runner utilise
`fl_view_new_for_engine()` et l'application utilise `runWidget`, `View` et
`ViewCollection` pour conserver un moteur, un bootstrap, un contrôleur de
cycle de vie et un lecteur input uniques. Après une régénération de `linux/`,
réappliquer `docs/linux-runner-patch.md`, conserver `guide_window.cc/.h` dans
`linux/runner/` et relancer `flutter pub get` avant le build.

## Matrice de transition et d'input

| Surface | Locale pausable | Moonlight actif | Isolation attendue |
|---|---|---|---|
| Menu Guide | `SIGSTOP`, « Reprendre » | aucun signal, « Retour au stream » | grab acquitté avant navigation |
| Retour à l’accueil | reste `paused`, première tuile « En pause » | reste `running`, première tuile « Stream actif » | grab conservé, session visible dans l’accueil |
| Paramètres depuis Guide | session inchangée | session inchangée | grab conservé ; retour au menu Guide |
| Quitter / Déconnecter | fermeture locale | fermeture du client/stream local | libération après neutralisation |
| A sur la tuile de la session | reprend la session existante | reprend le stream existant | ne lance pas de nouvelle application |
| A sur une autre tuile | *Fermer le logiciel ?* (Annuler par défaut) | idem | fermeture complète, puis lancement de la nouvelle application |

Le fallback mono-vue conserve les transitions métier mais ne constitue pas une
preuve de composition au-dessus d’un fullscreen. Les tests Dart/widget valident
la FSM, l’ordre acquisition → interface, les libellés et la navigation ; ils ne
peuvent pas valider le forwarding réseau ni le focus d’un compositeur.

`Déconnecter` termine le groupe du client Moonlight local. L’option
`-quitappafter` peut demander à Sunshine de fermer l’application distante, mais
la fin du PID local ne constitue pas une confirmation de cette fermeture.

## Limites de cette tranche

- Le code n'a pas été validé sous Sway, avec un écran réel ou avec une fenêtre
  fullscreen Wayland/XWayland. La visibilité au-dessus du fullscreen reste à
  vérifier sur la machine cible.
- Le contrat d'isolation input est désormais présent dans
  `launcher_input`, et le backend Linux peut acquérir les nœuds evdev connus
  avec `EVIOCGRAB`. L'acquisition n'est acquittée qu'après retour à l'état
  neutre ; la libération attend également le relâchement et garde le grab en
  cas de timeout. Elle ne peut pas retirer rétroactivement un événement déjà
  lu par Moonlight avant l'acquisition. L'orchestrateur attend cette acquisition avant de publier `guideMenu` et
  expose le numéro de génération pour ignorer les réponses tardives.
- La fenêtre native reste un port de présentation : elle ne pilote ni le
  cycle de vie ni la pause métier. `AppController` orchestre l'ordre
  isolation → pause éventuelle → retour Sway → affichage, puis masque la
  fenêtre avant le focus/reprise et la libération.
- La capacité est explicitement limitée aux `/dev/input/event*` découverts.
  Elle ne bloque pas SDL, hidraw, Moonlight réseau ou d'autres voies non
  contrôlées. La couverture hotplug est une réacquisition périodique best
  effort et n'est donc pas annoncée comme garantie continue ; une exigence
  de couverture atomique échoue proprement.
- `gtk-layer-shell` est prévu pour Wayland. Sous X11 ou sur un compositeur qui
  ne le supporte pas, le fallback mono-vue est utilisé.

Le callback `first-frame` de la fenêtre secondaire ne l'affiche jamais de sa
propre initiative : seule la demande Dart explicite `show` peut la rendre
visible. `hide` conserve la `FlView` et son view ID afin d'éviter de recréer le
moteur à chaque ouverture.
