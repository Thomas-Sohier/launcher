# Développer dans Pi : Astra → Luna

Le workflow est une **extension Pi locale**, sans script externe, Python,
sous-processus ni installation npm supplémentaire. Tout se passe dans le chat :

```text
/plan Améliorer la navigation manette du dock sans casser le clavier
… discuter avec Astra, répondre aux questions, affiner le plan …
/dev
```

`/dev` ouvre le plan dans l'éditeur Pi pour relecture/correction, puis demande
une **confirmation explicite** avant de sélectionner Luna et d'activer l'écriture.
Échap ou « Non » annule le passage au développement.

## Activer l'extension

1. Lancer `pi` **à la racine du dépôt** et accepter la confiance du projet.
   Les extensions exécutent du code avec tes droits : relire leur source.
2. Si Pi était déjà ouvert : `/reload` pour découvrir l'extension.
   Si le projet n'était pas approuvé : `/trust`, puis redémarrer Pi.
3. `/workflow` affiche les commandes et les modèles configurés.
4. Au besoin : `/login` → OpenAI Codex (authentification dans Pi, pas dans un
   CLI Codex séparé), puis vérifier les modèles avec `/model`.

L'extension est auto-découverte dans `.pi/extensions/ai-workflow/index.ts`.
Elle n'est active que pour ce projet. Elle ne remplace pas le prompt système
Pi et conserve les règles de `CLAUDE.md`.

Si une autre extension possède déjà `/plan` ou `/dev`, Pi attribue des suffixes
comme `/plan:1`, `/plan:2`. Utiliser l'autocomplétion pour choisir notre commande,
ou désactiver l'extension concurrente. Ne pas cumuler plusieurs modes plan.

## Commandes

| Commande | Action |
|---|---|
| `/plan <demande>` | Sélectionner Astra, activer la lecture seule et envoyer la demande |
| `/plan` | Activer le profil plan sans envoyer de message ; décrire ensuite la demande |
| `/dev` | Relire la dernière réponse complète du mode plan, approuver, puis lancer Luna |
| `/dev docs/PLAN-feature.md` | Même validation, mais à partir d'un fichier existant |
| `/plan-save docs/PLAN-feature.md` | Exporter la dernière réponse complète du mode plan, sans écraser un fichier |
| `/workflow` | Afficher le mode, les modèles configurés et l'aide |
| `/new` | Ouvrir une session normale, hors workflow |

Les chemins sont relatifs au dossier courant de Pi. Le reste de l'argument est
le chemin complet : espaces permis, **sans guillemets ni préfixe `@`**.
Les commandes de transition sont refusées pendant un tour actif ou lorsqu'il
reste des messages en attente : attendre, ou interrompre avec Échap.

### Planification

Astra dispose uniquement de `read`, `grep`, `find`, `ls`. Un garde bloque aussi
les appels aux autres outils si une autre extension les réactive. Il inspecte
le code et propose des étapes, critères d'acceptation et tests ; il ne peut pas
exécuter les tests ni modifier le code.

Discuter normalement pour corriger le plan. Avant `/dev`, demander une **version
finale complète et autonome** : la commande reprend la dernière réponse, elle
ne reconstitue pas automatiquement un plan dispersé dans plusieurs messages.
Une réponse interrompue, en erreur ou tronquée par la limite de génération est
refusée. Une réponse terminée n'est pas forcément un bon plan : la relecture
humaine reste indispensable, notamment pour résoudre les questions bloquantes.

`/plan-save` écrit via l'extension (pas via le modèle). L'export est optionnel.
Un fichier existant n'est jamais remplacé ; utiliser `-v2.md` pour une nouvelle
version. Les corrections dans l'éditeur de `/dev` ne modifient pas ce fichier :
elle sont transmises dans le message approuvé conservé dans la session.

### Développement

Après relecture et confirmation, Luna reçoit le texte approuvé et dispose de
`read`, `grep`, `find`, `ls`, `bash`, `edit`, `write`. Les consignes demandent de
préserver les modifications existantes, rester sur `main`, vérifier les tests
et ne pas committer ou déployer sans demande explicite.

**Le passage Astra → Luna conserve la même session et son historique.** Ce sont
deux profils spécialisés successifs, pas des sous-agents parallèles à contextes
isolés. Le plan approuvé remplace les propositions antérieures, mais Luna peut
encore consulter toute la discussion. Avantage : aucune perte des clarifications.

Pour isoler le contexte : `/plan-save docs/PLAN-feature.md`, puis `/new`, puis
`/dev docs/PLAN-feature.md`. Seul le plan est alors transmis à la nouvelle session.
Ne lancer qu'un développeur à la fois sur cet arbre de travail.

Relire le diff et les résultats des tests avant de décider de committer.
Pour l'UI, les agents suivent la revue visuelle de `CLAUDE.md` : génération puis
lecture des PNG. Les validations Sway/manette restent distinctes du headless.

## Modèles et consignes configurables

Les valeurs par défaut sont dans `.pi/workflow.json` :

```json
{
  "plan": {"provider": "openai-codex", "model": "gpt-6-astra", "thinking": "high"},
  "dev": {"provider": "openai-codex", "model": "gpt-5.6-luna", "thinking": "high"}
}
```

Modifier ce fichier pour remplacer Astra/Luna ou régler le raisonnement. La
configuration est relue à chaque `/plan` ou `/dev` ; **aucun `/reload` nécessaire**.
Les instructions sont dans `.pi/roles/planner.md` et `developer.md`, également
relues à chaque activation. Les noms des commandes restent stables.

Les modèles sont recherchés par provider et ID exacts. Un modèle inconnu ou sans
authentification interrompt la transition : pas de repli silencieux sur un autre.
Les identifiants ci-dessus étaient disponibles dans le catalogue local lors de
la mise en place ; leur disponibilité dépend de ton compte et peut évoluer.

Dans le terminal, si besoin :

```bash
pi update --models
pi --list-models astra
pi --list-models luna
```

Pi ajuste les niveaux de raisonnement aux capacités du modèle. La notification
après activation affiche le niveau effectif. Les commandes ne changent pas les
modèles par défaut globaux de Pi.

Pour une surcharge ponctuelle, utiliser `/model` et `/thinking` **après activation**
du profil. Cela conserve le rôle et ses outils ; le prochain `/plan` ou `/dev`
réapplique la configuration. Le footer standard montre le modèle réel ;
`/workflow` montre les modèles configurés pour les prochaines activations.

## Reprise et changement de direction

- `/name navigation-dock` nomme la session ; `/session` donne son identifiant.
- `/resume` ou `pi --session <id-ou-chemin>` reprend la session choisie.
- Le rôle et une copie de ses instructions sont persistés dans la session.
  `/reload`, reprise et navigation `/tree` restaurent le rôle et ses outils
  depuis la branche active. Pi restaure lui-même le modèle et le raisonnement.
- Après modification des consignes, réactiver le profil pour utiliser leur
  nouvelle version ; une session reprise conserve sinon ses consignes enregistrées.
- Si le périmètre change : arrêter Luna, `/plan <nouvelle demande>`, affiner,
  puis `/dev` avec une nouvelle approbation. Aucun reset du dépôt n'est effectué.
- `/new` sort du workflow sans supprimer les fichiers ou la session précédente.

## Sécurité et limites

Ce n'est **pas une sandbox**. Astra peut lire des fichiers accessibles à ton
utilisateur et les transmettre au fournisseur. Luna a tes droits via bash ;
les consignes « pas de commit/déploiement » ne sont pas une barrière système.
Utiliser un environnement isolé pour du code non fiable, ne jamais inclure de
secrets dans les plans ou prompts. Les credentials restent dans la configuration
personnelle Pi, jamais dans le dépôt.

Les autres extensions Pi restent chargées. Le garde du mode plan bloque les
outils non autorisés, mais ne protège pas contre une extension arbitraire qui
exécute elle-même du code ou remplace un outil de lecture. Les commandes `!`/`!!`
tapées par toi ne sont pas bloquées. Désactiver cette extension désactive aussi
ses protections ; ne pas reprendre un plan avec `--no-extensions` en pensant
rester en lecture seule.

Les coûts/quota, annulations, streaming et sessions sont ceux de Pi : aucun
appel IA caché n'est ajouté par l'extension. L'éditeur et la confirmation ne
consomment pas de tokens. Les tests n'appellent pas le fournisseur.

## Vérifier l'extension

Node ≥ 22.6 (fourni avec l'installation Pi actuelle) :

```bash
node --experimental-strip-types --test tool/ai-workflow.test.mjs
```

Tests de commandes avec API Pi simulée : profils, restrictions, approbation,
annulation, erreur d'authentification, reprise, export et import du plan.
La prise en charge TypeScript de l'extension en usage normal est assurée par Pi,
aucune compilation ni dépendance npm à installer dans ce projet Flutter.

Test manuel dans Pi : `/reload`, `/workflow`, `/plan`, vérifier le footer et les
outils ; discuter du plan, `/dev`, annuler une fois, puis recommencer et approuver.

Références officielles :
[extensions](https://github.com/earendil-works/pi-mono/blob/main/packages/coding-agent/docs/extensions.md),
[exemple preset](https://github.com/earendil-works/pi-mono/blob/main/packages/coding-agent/examples/extensions/preset.ts),
[modèles](https://github.com/earendil-works/pi-mono/blob/main/packages/coding-agent/docs/models.md).
