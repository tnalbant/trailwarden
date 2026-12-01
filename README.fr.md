<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

[English](README.md) · [Türkçe](README.tr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · **Français**

**Tes agents effacent leur historique. Trailwarden le garde.**

https://github.com/user-attachments/assets/ec0de5a4-0ab7-476f-8e58-2060e3848f21

**Le journal d'audit de tes agents de code.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot et Hermes Agent notent déjà tout ce qu'ils font sur ton Mac. Trailwarden lit
ces transcriptions, te prévient dès qu'un agent lance quelque chose de risqué, montre quel
agent a touché quel fichier, et résume un mois de travail des agents en une page que tu peux
lire, ou transmettre à quelqu'un d'autre, masquée.

Rien de ce que font tes agents ne quitte la machine : pas de compte, pas de serveur,
pas de télémétrie. L'app ne va sur le réseau que pour deux choses, toutes deux depuis
un seul fichier. La vérification des mises à jour est un GET pour un petit fichier
JSON sur la dernière version GitHub, déclenché quand tu cliques dessus ou, si tu
l'actives dans les Réglages, au plus une fois par semaine ou par mois (désactivé par
défaut). « Mettre à jour les prix » est un GET pour le `prices.json` public de ce
dépôt, utilisé pour l'estimation du coût, fait seulement quand tu cliques. La CI
échoue si une API réseau apparaît ailleurs dans `Sources/`.

> État : **v1.0.0** — voit ce qu'un agent a installé et lancé de lui-même, et quand il a continué alors que personne ne regardait ; des alertes en mots simples, en six types, à copier pour interroger un assistant ; recherche dans chaque message et ⌘K, tours, tes protections vérifiées, Aperçu avec graphiques, quota et coût, 36 règles.
> Interface en anglais (US), turc, allemand, espagnol, italien et français.

![Aperçu](docs/screenshots/report-light.png)

## Pourquoi

Un agent qui a lancé 400 commandes pendant la nuit laisse trois choses : des fichiers `.jsonl`
bruts, une longue conversation et une vague impression. Trailwarden répond aux questions que
cette impression soulève :

| Question | Où |
|---|---|
| Un agent vient-il de faire quelque chose que j'aurais arrêté ? | **Veille en direct** — une notification en quelques secondes |
| Quel agent a modifié ce fichier, et quand ? | `trailwarden who <file>` · panneau de détail · MCP |
| Qu'ont fait mes agents ce mois-ci ? | **Aperçu** |
| La CI peut-elle échouer quand un agent a fait quelque chose de risqué ? | `trailwarden scan --fail-on critical` |
| Qu'est-ce qui a été exécuté exactement, et comment reprendre cette session ? | **Sessions** + commande de reprise |

## Captures d'écran

En clair, dans Sessions, avec les filtres et l'inspecteur :

![Sessions](docs/screenshots/timeline-light.png)

En sombre, dans Aperçu :

![Aperçu](docs/screenshots/usage-dark.png)

Chaque capture d'écran est prise sur une base de données inventée (`scripts/seed-demo.py`),
donc aucun vrai projet n'y apparaît.

Le premier court métrage, 21 secondes, en papier :

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Ce qu'il fait

- **Boîte de réception** — les alertes que tu n'as pas encore vues, les pires d'abord. Marque-les Vérifié, Attendu dans ce projet ou Fausse alerte ; le badge de la barre des menus ne compte que les alertes critiques non vérifiées.
- **Autorisations** — dis qu'une commande, une règle dans un projet, un motif ou une règle partout est acceptable, pour un jour, 30 jours ou pour toujours. Une correspondance autorisée ne notifie jamais et reste hors de la boîte. L'onglet Règles les liste.
- **Titres** — les sessions portent le nom de leur sujet, et la barre latérale les range en Aujourd'hui, Hier, Cette semaine, Plus ancien. Si le fichier source disparaît, la session reste, marquée « Source supprimée — conservée dans Trailwarden ».
- **Archive (désactivée par défaut)** — une copie compressée des transcriptions de Claude Code, Codex, Gemini CLI et Copilot, pour que le nettoyage de l'agent ne les efface pas. Privée (0600/0700), en ajout seul, sous `~/Library/Application Support/Trailwarden/Archive/`.
- **Conservation** — le journal est gardé pour toujours par défaut ; choisis 1 an ou 90 jours dans les Réglages.
- **Recherche** — ⌘K, depuis n'importe quel onglet, trouve un message dans toutes les sessions et montre le passage avec tes mots surlignés. Filtres : `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) et « phrases entre guillemets ». Copier la commande copie la commande qui reprend la session ; Ouvrir saute à la session.
- **Tours** — une session se lit comme « Toi : … », les actions qui ont suivi (modifications, commandes, avertissements) et « Agent : … ». Déplie un tour pour voir ses actions ; le flux brut est à un clic.
- **Modifications** — chaque modification est gardée comme un diff masqué (16 Ko au plus), avec la demande qui l'a provoquée ; une session liste les fichiers qu'elle a changés.
- **Fait en dehors du projet** — LaunchAgents, crontab, fichiers de démarrage du shell, `~/.ssh`, `~/.aws`, réglages des agents, installations globales et suppressions hors du projet, dans la session et dans Aperçu. Jamais de notification.
- **Ta protection s'est-elle appliquée ?** — Trailwarden lit les listes d'interdiction que tu as définies (Claude Code `permissions.deny`, exclusions d'outils de Gemini CLI) et garde un instantané masqué de ce qui était en vigueur et quand. Si un agent a exécuté quelque chose que ta propre liste aurait dû arrêter, « Votre protection ne s'est pas appliquée » (R30) est critique et notifie par défaut ; une exception la rend muette, et « Vous pouvez faire bloquer ceci par Claude Code » propose des entrées d'interdiction en texte à copier, chacune avec une case à cocher ; les commandes de tous les jours ne sont jamais suggérées. Les protections sont seulement lues, jamais écrites. Codex n'a pas de liste d'interdiction, donc pas de R30.
- **Modes de session** — un badge indique qu'une session s'est exécutée Sans surveillance, dans un Bac à sable ou en Auto (le mode habituel n'en montre aucun) ; Aperçu donne la part des sessions au mode connu exécutées sans surveillance.
- **Des alertes en mots simples** — chaque alerte dit ce qui s'est passé (« Un programme a été installé et ouvert ») et appartient à l'un de six types : suppression, mots de passe et clés, installer et lancer des programmes, réglages et sécurité du Mac, contrôle des agents, changements en ligne. La boîte de réception se filtre sur un type ; Copier place l'alerte et son explication dans le presse-papiers, prête à demander à un assistant IA ce qu'elle signifie.
- **Et maintenant ?** — chaque constat s'accompagne d'étapes simples pour se remettre, certaines avec une commande à copier. Trailwarden ne les exécute jamais.
- **Enchaînements** — un secret lu puis envoyé vers un hôte non local, une rafale de suppressions, des déplacements répétés au même endroit : des avertissements dans une session, jamais une notification.
- **Session terminée (désactivé par défaut)** — Réglages › Veille en direct › « Me prévenir quand une longue session se termine » : une note quand une session sans surveillance d'au moins 30 minutes et 50 actions est silencieuse depuis 10 minutes, avec ses commandes, fichiers modifiés, avertissements et un coût estimé.
- **Un thème macOS** — Réglages › Apparence › Thème : Papier (par défaut) ou macOS, qui suit ta couleur d'accentuation et « Augmenter le contraste ».
- **Veille en direct** — FSEvents prévient Trailwarden dès qu'un agent ajoute des lignes à sa
  transcription ; les nouvelles lignes sont analysées, les règles s'exécutent, et un constat
  critique devient une notification macOS. Clique dessus et Sessions s'ouvre sur cet événement.
  Pas de polling, pas de démon, rien n'est envoyé nulle part. Le même flux est disponible dans le
  terminal : `trailwarden watch`.
- **36 règles de risque** — suppressions destructrices, `curl … | sh`, lectures de secrets et du
  trousseau, clés d'API collées dans une commande, `--dangerously-skip-permissions`,
  `git commit --no-verify`, persistance via launchd/cron, modifications du démarrage du shell et des
  réglages des agents, modifications des workflows CI, `DROP TABLE`, `terraform destroy`, effacement
  de disque, reverse shells, Gatekeeper/SIP désactivés, un agent qui supprime ses propres
  transcriptions, un logiciel installé pour tout le Mac puis lancé, et un agent qui a continué
  après que son app lui a dit de poursuivre alors que personne ne regardait.
  Chaque règle portant sur une seule commande est une donnée dans [`rules.json`](Sources/TrailwardenCore/Resources/rules.json)
  et possède un tableau de commandes qui doivent et ne doivent pas correspondre.
- **Agent blame** — `trailwarden who src/App.swift` liste chaque agent qui a
  modifié, lu ou lancé une commande sur un fichier, du plus récent au plus ancien, avec la commande pour
  reprendre la session qui l'a modifié en dernier. Fonctionne aussi sur les dossiers.
- **Sessions** — chaque session, chaque appel d'outil, regroupés par projet, avec la
  branche et le répertoire de travail dans lesquels l'agent tournait.
- **Garde-fou CI** — `trailwarden scan --since 1d --fail-on critical` renvoie le code 1 quand un
  constat égal ou supérieur au seuil se trouve dans la fenêtre.
- **Export d'audit** — `trailwarden export --md` produit un enregistrement lisible et masqué
  pour une plage de dates (les clés d'API, jetons, clés privées et longs blocs base64
  sont masqués ; les chemins du dossier personnel sont raccourcis en `~`).
- **Aperçu** — le travail des agents sur une période (7, 30, 90 jours ou Tout) sur une page : commandes, modifications, fichiers modifiés, qui a fait le travail, les fichiers les plus modifiés et les constats qui méritent un coup d'œil ; « Copier le résumé » te donne uniquement des totaux et des noms de règles, sans risque à coller. Puis un graphique de tokens empilé par agent, une répartition par agent et par modèle, et un coût « équivalent API » par session et par projet. C'est une estimation, pas une facture : avec un abonnement, les mêmes tokens coûtent autre chose. Les prix sont intégrés, se mettent à jour à la main, et un prix que tu saisis (ou marques comme gratuit) l'emporte toujours. Le quota vient lui aussi des transcriptions et reste marqué comme estimé : taux de remplissage de la limite Codex et heure de réinitialisation, et épisodes « limite d'utilisation atteinte » de Claude Code. S'il n'y a rien à montrer, il est masqué.
- **En un coup d'œil** — Aperçu montre trois graphiques (Tokens par agent, Coût aux tarifs de l'API, Déclenchements de règles), avec le total au centre et le montant au survol, les tokens quotidiens par agent au survol, les longues listes repliées derrière « Tout afficher (N) », et les tuiles critique et avertissement ouvrent la boîte filtrée sur elles.
- **Reprendre** — la commande exacte pour continuer à partir d'une session (`claude --resume`,
  `codex resume`, `gemini --resume`, `opencode --session`, `hermes --resume`),
  correctement échappée et prête à copier.
- **Serveur MCP** — `trailwarden-mcp` parle JSON-RPC sur stdio pour que d'autres agents
  puissent poser les mêmes questions (`search_events`, `list_sessions`, `get_event`,
  `file_history`, `audit_summary`, `search_sessions`, `session_summary`). `file_history` permet à un agent de vérifier qui d'autre
  travaille sur un fichier avant de le modifier. `search_sessions` renvoie à l'agent qui demande de courts passages masqués de tes messages. Réglages › Pour vos agents affiche la ligne à ajouter pour brancher le serveur à Claude Code, Codex ou Cursor, avec Copier ; Trailwarden ne modifie jamais leurs fichiers.
- **Pensé pour l'usage quotidien** — lancement à l'ouverture de session (un échec est affiché, pas caché), taille du texte Standard, Grand ou Plus grand, et lignes sobres par défaut : active « Afficher les détails techniques » pour voir les identifiants de règle, les noms d'outils bruts et les erreurs brutes. VoiceOver lit chaque ligne comme une phrase, et la liste de Sessions se pilote avec ↑/↓, ⏎, Échap et ⌘C.

Le nouveau « code mode » de Codex enveloppe chaque appel dans un petit programme JavaScript ;
Trailwarden en extrait les commandes shell et les fichiers modifiés, de sorte que
Sessions affiche `git push --force`, et non `text(await tools.exec_command({cmd:…`.
Codex compresse les anciennes sessions en `.jsonl.zst` ; Trailwarden les lit aussi,
avec le décodeur Zstandard officiel intégré (aucune installation supplémentaire), si bien que des mois
d'historique Codex ne manquent pas dans Sessions.

Les agents qui gardent leur historique dans SQLite (Hermes : `~/.hermes/state.db`, opencode :
`~/.local/share/opencode/opencode.db`) sont lus de façon incrémentale via un
filigrane, donc une analyse ne traite que ce qui est nouveau. Seules les tables d'historique sont lues ;
la table `credential` d'opencode n'est jamais ouverte.

Cursor garde ses conversations d'agent dans la base d'état de l'éditeur
(`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`).
Trailwarden n'y lit que les enregistrements de conversations et d'étapes (`composerData:*`,
`bubbleId:*`), jamais les réglages de l'éditeur ni les données de connexion stockées à côté.
L'agent de GitHub Copilot (le Copilot CLI et l'app Copilot) écrit un journal par
session dans `~/.copilot/session-state/<id>/events.jsonl` ; ce journal est lu
comme n'importe quelle transcription. Copilot Chat dans VS Code n'est pas encore pris en charge.

C'est un **observateur en lecture seule** : Trailwarden ne lance pas d'agents, ne les intercepte
pas et ne modifie pas leurs fichiers. Il lit `~/.claude`, `~/.codex`, `~/.gemini`,
`~/.copilot` et les bases de données ci-dessus comme tu le ferais toi-même, et garde son propre index SQLite dans
`~/Library/Application Support/Trailwarden/`.

## Installation

```bash
brew trust tnalbant/trailwarden   # once: recent Homebrew asks before using a third-party tap
brew tap tnalbant/trailwarden     # once
```

| Méthode | Installe |
|---|---|
| `brew install --cask trailwarden` | app de la barre des menus |
| `brew install trailwarden-cli` | CLI + serveur MCP |
| DMG depuis [Releases](https://github.com/tnalbant/trailwarden/releases) | app de la barre des menus |
| `npm install -g trailwarden-mcp` | serveur MCP |
| `git clone … && make install` | CLI + serveur MCP |

Voir [docs/INSTALL.md](docs/INSTALL.md) (en anglais) pour chaque méthode, y compris pour brancher
le serveur MCP dans un client.

## Prérequis

- macOS 14 (Sonoma) ou plus récent
- Toolchain Swift 6 (Xcode 16+) pour compiler depuis les sources

## Ligne de commande

```bash
trailwarden scan                           # index new transcript lines, list findings
trailwarden watch                          # live: print each finding as it happens
trailwarden who Sources/App.swift          # which agent touched this file
trailwarden scan --since 1d --fail-on warn # CI gate: exit 1 on a warning or worse
trailwarden export --md --since 7d > audit.md
trailwarden rules test "git push --force origin main"
trailwarden rules apply                    # re-run the rules over the whole index
trailwarden scan --include-reviewed       # liste aussi les alertes déjà vérifiées
trailwarden doctor --share                 # chiffres pour un rapport de bug : ni chemins, ni commandes, ni noms
trailwarden doctor --formats               # quels types d'enregistrement écrivent tes agents
trailwarden doctor
```

Codes de sortie : `0` rien à signaler, `1` constats égaux ou supérieurs à `--fail-on` (par défaut `critical`),
`2` erreur d'utilisation.

## L'essayer sans tes propres données

```bash
swift build
python3 scripts/seed-demo.py /tmp/trailwarden-demo.sqlite   # 30 invented days, real rules

# after `xcodegen generate` + an xcodebuild, point the app at the demo index:
TRAILWARDEN_DB=/tmp/trailwarden-demo.sqlite \
  "$(xcodebuild -project Trailwarden.xcodeproj -scheme Trailwarden -configuration Debug \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {print $2; exit}')/Trailwarden.app/Contents/MacOS/Trailwarden"
```

La CLI lit le même fichier : `trailwarden who --db /tmp/trailwarden-demo.sqlite src/router.ts`.

`TRAILWARDEN_DB` pointe l'app, la CLI et le serveur MCP vers un autre index : la démo,
ou une copie faite pour un rapport de bug ; en ligne de commande, `--db` l'emporte. La veille en direct reste désactivée pour un tel index (elle y écrirait tes
vraies transcriptions) sauf si `TRAILWARDEN_LIVE=1` est défini.

## Développement

```bash
swift build          # TrailwardenCore, trailwarden (CLI), trailwarden-mcp
swift test
xcodegen generate    # produces Trailwarden.xcodeproj for the menu-bar app
open Trailwarden.xcodeproj
```

Le projet Xcode est généré, pas versionné : `project.yml` fait foi.
Installe XcodeGen avec `brew install xcodegen`.

### Organisation

```
Sources/TrailwardenCore   parsers, event model, rule engine, store, redaction
Sources/CZstd             vendored Zstandard decompressor (BSD-3-Clause, unmodified)
Sources/TrailwardenCLI    `trailwarden` command line tool
Sources/TrailwardenMCP    stdio MCP server
Sources/TrailwardenApp    SwiftUI menu-bar app (driven by project.yml)
Tests/                  synthetic fixtures only — real transcripts are never committed
```

## Confidentialité

Trailwarden est conçu pour les personnes qui ne veulent pas que les transcriptions de leurs agents soient
envoyées quelque part. Deux règles en découlent, appliquées par la CI :

1. Aucun code réseau dans `Sources/`, à l'exception de la vérification des mises à jour dans
   `Sources/TrailwardenApp/Update/UpdateChecker.swift`, qui s'exécute quand tu cliques
   dessus, ou selon le rythme hebdomadaire/mensuel que tu peux activer dans les Réglages (désactivé par
   défaut). La CI vérifie les deux moitiés : une API réseau ailleurs fait échouer la compilation,
   et ce fichier qui perdrait sa raison d'être la fait échouer aussi. La veille en direct utilise
   FSEvents (notifications de changement de fichiers fournies par le noyau) et des notifications locales ;
   aucune des deux ne touche au réseau.
2. Aucune vraie transcription `.jsonl` dans le dépôt ; les tests n'utilisent que des fixtures
   synthétiques écrites à la main.

La base de données de l'index et chaque export sont écrits avec le mode `0600`. Le modèle de
menaces et la procédure de signalement se trouvent dans [THREATMODEL.md](THREATMODEL.md) et
[SECURITY.md](SECURITY.md).

## Licence

Apache-2.0. Chaque fichier source porte un en-tête SPDX.

### Logiciels tiers

- [swift-argument-parser](https://github.com/apple/swift-argument-parser)
  (Apache-2.0), uniquement pour la ligne de commande.
- [Zstandard](https://github.com/facebook/zstd) v1.5.7, décompresseur uniquement,
  Copyright (c) Meta Platforms, Inc. and affiliates, utilisé sous la
  licence BSD-3-Clause. Le texte de la licence se trouve dans
  [Sources/CZstd/LICENSE](Sources/CZstd/LICENSE) et est livré dans l'app sous le nom
  `Acknowledgements.txt`.
