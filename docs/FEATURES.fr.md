<!-- SPDX-License-Identifier: Apache-2.0 -->
# Ce que fait Trailwarden

La liste complète. Le [README](../README.fr.md) montre ceux que tu rencontres le premier jour ; tout le reste est ici, dans les mêmes mots, avec une note à la fin sur la façon dont l'historique de chaque agent est lu.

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
- **38 règles de risque** — suppressions destructrices, `curl … | sh`, lectures de secrets et du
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
- **Ce qu'il te reste, si tu le demandes** — enregistre une clé d'API dans les Réglages, et « Demander maintenant » dans Aperçu montre ce qu'il reste chez opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita ou Synthetic : la part utilisée de chaque fenêtre et sa réinitialisation, ou le solde et, d'après les dernières lectures, combien de temps il durera à peu près. Une requête par clic au service lui-même ; la clé reste dans le trousseau de macOS. OpenAI, Anthropic et Google n'y sont pas : ils ne montrent un solde qu'à la clé d'administration d'une organisation, ou pas du tout.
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
