<!-- SPDX-License-Identifier: Apache-2.0 -->
# Trailwarden 1.5.0

Warnings you can trust, keys that never stay readable, and an index that is quick and stops growing. Your records are there the moment the app opens, and a warning about what an agent did arrives when it happens, not days later.

## New

- **A repository made public (R37, critical).** `gh repo edit --visibility public` and the same through the API.
- **Sent, deleted, published or paid through a connected tool (R38, warning).** Agents also act through MCP servers: an email sent, a repository deleted, a refund made. These calls run no command, so no rule saw them before.
- **More shapes of a secret are masked.** Telegram, SendGrid and age keys, more service tokens, Slack and Discord webhooks, passwords given to `curl -u`, `mysql -p` and `sshpass`, and any value named like a secret (`API_TOKEN=…`, `"password": "…"`, `--api-key …`). R27 warns about the new keys as well.
- **Old records are masked again.** After an update that knows more shapes, every stored record goes through the masks once more, and what they hid is removed from the search index and from the file itself.
- **An agent installed while Trailwarden runs is watched** within a minute, without a restart.
- **Ask what is left of your allowance.** Save an API key in Settings › Remaining allowance and "Ask now" in Insights shows the used windows or the balance at opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita and Synthetic. Off until you add a key, never asked by itself, and the key stays in the macOS Keychain.
- **Prices for 142 models instead of 23.** xAI, Z.ai, Moonshot, MiniMax, Alibaba, Mistral, Xiaomi, Meta and StepFun are in the list, and the newest models of Anthropic, OpenAI, Google and DeepSeek, each from the maker's own price page.

## Changed

- **Fewer false alarms.** An agent writing its own memory notes, a search for `.pem`, a signing command and text written into a file no longer raise a critical warning.
- **Fewer missed dangers.** Other ways to write the same deletion (`rm -rf "$HOME"/*`, `/bin/rm`, `\rm`), a script downloaded and then run, `git -C … push -f`, database resets, emptied cloud storage and reads of `~/.npmrc` or browser cookies are now found.
- **Much faster.** Checking the rules over 310,000 events takes about 17 seconds instead of 7 minutes, and a first scan of the same history about 3 and a half minutes instead of 14 (measured on an M1). "Expected in this project" answers in about a second.
- **Watching starts first.** The live guard watches from the first second and reports what agents do during the first scan. The check of the history after an update runs behind it, and the MCP server answers right away.
- **The index gives space back.** A record that did not change is not written again, and the space of deleted ones is returned to the disk.
- **A new install starts with a quiet badge.** Findings from before the first launch wait in the inbox behind one question and are not counted as unread.
- **The panel says when it is still reading.** Until the first read of the index is done, the menu bar panel shows "Reading your records…" instead of "No data yet — hit Scan.", in all six languages.
- **Rules: 38.** 31 single-command rules in `rules.json` and 7 checks on sequences, files and sessions.

## Fixed

- **Today counts the whole day.** The panel counted the critical findings, warnings and messages of the newest 500 events only.
- **Claude costs.** Cache writes kept for an hour cost more than five-minute ones and are now counted apart; Claude Code's files are read once more for this. Claude Opus 5.6 and 5, Sonnet 5.6 and 5, Fable 5, Haiku 4.5 and the 4.x models have a price.
- **A price change no longer rewrites the past.** Every token was priced with the newest list, also those used before the price changed. The list now knows since when a price holds, and each day is counted at its own. DeepSeek's lower rate outside its peak hours is counted too: it was estimated two to four times too high.
- **Parts of the window that never appeared.** What a session did outside its project, the files it changed, its cost, the cost by project and the usage allowance waited for a load that never started, and stayed empty.
- **An output is called an output.** What a command printed was listed as something the agent ran.
- **Turkish capitals and wording.** Headings read METİN and not METIN, and the app addresses the reader one way. Numbers and durations follow the language of the app, not of the Mac.
- **Tidier rows.** Agent, sign and text stand in columns; two findings on one event no longer break in the middle of a word; the buttons in Settings line up; "read the startup file" names the file.
- **The chart of findings adds up to the boxes above it.** Both count each event once.
- **The panel is filled right after launch.** Two of its numbers, the critical findings waiting for review and the sessions running now, read the whole index before anything was shown: over half a minute each on a 1.2 GB index after a cold start. Both now use an index, and the panel fills in about a second. The scan for new records runs behind it as before. The inbox uses the same faster lookup.
- **Warnings made of several Hermes events are found live.** An install and the start of the installed app (R35), a secret read before a network command (R31), and many deletes or moves in a row (R32, R33) could be missed when Hermes wrote the steps at different moments, and turned up only when the rules were next run over the whole history.
- **An old event no longer notifies as if it had just happened.** A finding that a rule check adds to an event from the past waits in the inbox without a notification, in the app and in `trailwarden watch`.
- **An open permission question no longer stops the watch.** The first time Trailwarden looks at the agent settings of a project in Desktop, Documents or Downloads, macOS asks you. Until that was answered nothing was read and nothing was reported; now the watch goes on and those settings are read later.
- **Insights counts whole days.** "Last 7 days" reached into an eighth. A period is now that many calendar days with today as the last, in the numbers, the charts and the copied summary, and all of them change together when you pick another one.
- **opencode and Hermes tokens stand on the right day and model.** opencode's were put on the first day of a session under one model; they are now read per message. Hermes is read per model, and its background tasks are counted, which were missing. Both databases are read once more for this after the update. Hermes keeps running totals only, so a session of several days still counts on its first.
- **A project is the folder a session was started in.** Every subfolder an agent worked in was listed as a project of its own. Two projects of the same name show the folder above them.
- **Usage allowance.** A Codex window that has been refilled since is no longer shown as full, a window is named by its length, and one at 0 or 1 % shows its number and the day it was read. A Claude limit says which one ran out, the five-hour or the weekly, and whether it has been reset since. Hits are counted over the last 7 days and say so.
- **Charts you can read.** The daily chart shows the whole period with each date under its bar, lists start with the largest, agents have one name everywhere, and numbers are grouped and shortened the way your language does it.
- **The update link leads only to GitHub**, and the price file is readable by your account only.

## Before publishing, check on a Mac

- **Launch with the live guard on.** Quit and reopen the app on a large index: the panel shows today's records within a few seconds while the catch-up scan runs.
- **The first launch after the update.** Within about two minutes the index file is smaller, no notification about old events arrives, and a search for a key that used to be readable finds nothing.
- **Rules tab.** Opening it after a launch shows the counts at once and sends no notification.
- **Expected in this project.** The finding leaves the inbox within a second or two, and stays away after a restart.

# Trailwarden 1.0.0

See what an agent installed and started on its own, and when it carried on while nobody was watching. Warnings now say what happened in plain words, fall into six kinds, and can be copied with their explanation to ask an AI assistant what they mean. opencode commands are read again.

## New

- **Software installed for the whole machine (R34, warning).** Homebrew, global npm, pipx, `pip --user`, `uv tool`, gem, cargo, go, `mas` and `installer -pkg`.
- **An installed app was started (R35, critical, live notification).** An app of the same name opened within half an hour of its install: it is already running and may be reporting the Mac to its maker.
- **The agent carried on while nobody was watching (R36, critical, live notification).** opencode's "server restarted, continue" and "response was interrupted, continue" notes are read as messages from the app, not from you. When you had been away for 2 hours or more, or had dismissed the agent's last question, the first command after the note is flagged once; a message from you ends it. Turns you interrupted and continued yourself stay quiet.
- **Warnings in plain words.** Every warning is named by what happened, in the past tense ("A program was installed and opened"), in all six languages. Notifications lead with it, with the agent and project under it and the command last. The rule's own name and id show with technical details and in the Rules list.
- **Six kinds.** Deleting, passwords and keys, installing and running programs, Mac settings and security, agent oversight, changes online. Each inbox row shows its kind and the inbox narrows to one kind, with a count per kind; the Rules list is grouped the same way.
- **Copy a warning to ask about it.** One finding from its inbox row, everything shown with Copy all, an event from its detail and a finding from its notification. The text says what happened, the explanation, the possible result, the agent, the folder (home shortened to `~`), the command and the suggested steps, and ends with the question to ask. It carries no session id and no user name.
- **A stalled agent is named.** When an agent's commands stop reaching the index while its sessions go on, `trailwarden doctor` marks it stalled and the app says since when.
- **A partial read says so.** When a scan reads opencode only in part, it reports the gap (the CLI says incomplete; the app names the agent and how many turns) instead of keeping an index that looks complete.

## Changed

- **The menu bar panel answers the update check on the same row.** "Check for updates" keeps the list open and shows Checking…, Up to date, the new version (click it for the release page) or Could not check next to it. A new version also stays under the title.
- **"3 live" became "3 sessions running".** It moved from the panel footer to a line under Today, opens Sessions, and its tooltip says it counts sessions that wrote in the last two minutes.
- **The open panel list folds with an up arrow.** The "x" read as "quit".
- **Rules: 36.** 29 single-command rules in `rules.json` (R34 is new) and 7 checks on sequences, files and sessions (R29 to R33, R35, R36).

## Fixed

- **opencode tool calls and replies are read again.** Newer opencode keeps each part of a turn in `session_part` and leaves the message's content empty, so since that change only prompts reached the index. An index read before then rereads the opencode database once, so the missed calls and replies come back; other agents keep their place.
- **Databases left in WAL mode are read.** opencode, Hermes and Cursor databases without their `-wal` and `-shm` files are read as they are, never while a writer's WAL exists.

## Before publishing, check on a Mac

Release checklist. None of this can run in CI; go through it once on a real Mac before the release is published.

- **opencode on a real history.** After the upgrade, opencode sessions since late November show their commands; `trailwarden doctor` lists no stalled agent.
- **Live notifications for R35 and R36.** Each arrives with the plain headline first, the agent and project under it, the command last.
- **Rules tab and inbox kinds.** The Rules list is grouped by kind; the inbox narrows to one kind and Copy all copies only what is shown.
- **Menu bar panel.** "Check for updates" answers on its own row in every language; "N sessions running" opens Sessions; the open list shows an up arrow.

# Trailwarden 0.9.0

Find what your agents did, check that your protections held, and see it at a glance: search across every message with ⌘K, sessions read as turns, quota and cost from the transcripts, a warning when an agent ran something your own deny list should have stopped, recovery steps for every rule, and an Insights tab with charts and plain wording.

## New

### Find and understand

- **Search finds messages.** The search box reads `agent:` `project:` `rule:` `since:` filters and "quoted phrases". `since:` takes `7d`, `2w`, `12h`, `today`, `yesterday` or a date like `2026-11-20`. The filters also take their names in the app's language (`ajan:` `proje:` `kural:` `son:7g` in Turkish); English always works. Anything else with a colon is plain text. A result is one session with the matching passage, the matched words highlighted. File paths are searchable too.
- **⌘K from anywhere.** A search palette on every tab; the menu bar panel has a search row that opens it, and ⌘K works there too. Each row shows the title, the agent, the time and the passage. ↑/↓ move, ⏎ opens, ⌘⏎ copies the resume command, Esc closes; both actions are also offered to VoiceOver.
- **Messages know who said them.** User and agent messages are told apart. Command caveats, interruption markers, local command output and injected text from Claude Code, and system and tool messages and the environment and AGENTS.md text from Codex, count as neither. A slash command you typed is still your prompt.
- **A session read as turns.** "You: …", then "N actions" (edits, commands, warnings), then "Agent: …". Expand a turn to see its actions; step with the keyboard. The newest 3000 events load first, with "Load earlier". The raw stream is still one chip away.
- **Edits are kept as diffs.** Claude Code (Edit, MultiEdit, Write), Gemini CLI, Copilot, Cursor and opencode edits are stored as unified diffs, redacted before they are compared, at most 16 KB each and marked "… (truncated)" when cut. Binary-looking content is stored as "binary content, N bytes". Codex keeps its `apply_patch` text.
- **The request behind a change.** An event's detail shows what you asked and the agent's explanation above the diff, and lists the files the session changed.
- **Done outside the project.** What a session did beyond its own folder: LaunchAgents and LaunchDaemons, crontab, shell startup files, `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.kube`, agent settings files, global installs (`npm -g`, `pip --user`, `pipx`, `brew`, `gem`, `cargo`) and deletes outside the project (not in `/tmp`). Each command of a line counts on its own: `source ~/.zshrc && npm test` changes nothing outside. In Insights each kind has an icon and one plain sentence, secret-key folders and startup items come first, and a row opens to show the commands behind it (up to 20, each opening its session). It never notifies.
- **Quota and cost, from transcripts, estimated.** Codex rate-limit fullness and reset time per window, Claude Code "usage limit reached" episodes and "hit the limit N times this week", and an approximate cost at API prices per session and per project. A menu bar line is available in Settings and off by default. With no quota records, the quota card and the panel line are hidden; the cost still shows. It is an estimate from what the transcripts say, not a bill.
- **MCP: `search_sessions` and `session_summary`.** The server now has seven tools. `search_sessions` takes the same syntax and returns passages and the resume command; `session_summary` returns counts, changed files, findings and the resume command.
- **Settings › For your agents.** The line that adds `trailwarden-mcp` to Claude Code (`claude mcp add --scope user …`, so it is there in every folder), Codex (`~/.codex/config.toml`) and Cursor (`~/.cursor/mcp.json`), with a Copy button. Trailwarden shows the text and never edits those files. It needs the CLI and MCP from Homebrew (`brew install trailwarden-cli`) unless they are bundled.

### Check your protections

- **"Your protection did not apply" (R30).** Trailwarden reads the deny lists you set (Claude Code `permissions.deny`, Gemini CLI tool exclusions) and keeps a redacted snapshot of what was in effect and when. If an agent ran something that list should have stopped, and the entry is known to have been in effect at that time, the finding is critical and notifies by default. A refused or failed call never counts; when in doubt, there is no finding. An allowance silences it. Codex has no deny list, so it has no R30.
- **"You can have Claude Code block these."** Insights offers deny entries built from the critical command findings of Claude Code in the chosen period, each with a checkbox, what it blocks and how many findings it comes from; Copy copies only the ticked ones, and "How to add" says where they go. Everyday commands (`cat >`, `python3 -`, `git` alone and the like) are never suggested, a dangerous form is suggested instead of the whole tool (`git push --force`, not `git push`), and an entry that would also block normal use starts unticked with a note saying so. Claude Code matches entries by prefix, so `Bash(git push --force:*)` does not catch `git push origin main --force`. Trailwarden shows the text and never edits the file.
- **Session modes.** A badge shows a session that ran Unattended, in a Sandbox or on Auto (the usual mode shows none). The strongest mode seen in the session wins. Insights says what share of sessions, among those with a known mode, ran without asking you, with an ⓘ that explains the modes. Gemini CLI shows no mode yet.
- **"What now?" for every rule.** Each finding comes with plain steps to recover: git commands to run in the project folder, Time Machine snapshots, unloading a LaunchAgent (a LaunchDaemon says it needs administrator rights), rotating a leaked key. Some steps have a command with Copy. Trailwarden never runs them.
- **Risky sequences.** R31: a secret was read, then a network command to a non-local host within 10 minutes. R32: 20 or more deletes or overwrites within 5 minutes. R33: 3 or more `mv` to the same target within 10 minutes. They warn and never notify.
- **A note when a long session finishes (off by default).** Settings › Live guard › "Tell me when a long session finishes". When an unattended session of at least 30 minutes and 50 actions has been quiet for 10 minutes, you get one note: "<Agent> finished", with its commands, files changed, warnings and an estimated cost. Once per quiet period, never for a session you are watching, and only while the live guard runs.

### See it at a glance

- **Insights.** Report and Usage are one tab with one period picker: 7, 30, 90 days or All. The tabs are Inbox, Sessions, Insights and Rules (and Settings); ⌘1 to ⌘4.
- **Three charts.** Tokens by agent, cost at API prices by agent, and rule hits by severity, above "Worth a look". The total stays in the middle; pointing at a slice enlarges it and names it with its amount in its own unit (tokens, dollars or hits). They sit side by side and stack in a narrow window or at a larger text size.
- **Daily tokens on hover.** Pointing at a day shows its date, each agent's tokens and the day's total. The legend lists only the agents with data, in the same colours as the charts; each agent has its own colour.
- **Long lists fold.** Lists such as By agent and By model show the first five rows and a "Show all (N)" button.
- **Tiles open their list.** The critical and warning tiles open the Inbox filtered to that severity, with "Show all" to clear it.
- **Numbers in your language.** Token counts and dollar amounts follow the app language ("3,3 Mr" and "153,6 Mn" in Turkish).
- **Plain wording.** Rules › "Commands you silenced" says what an allowance is and how to make one. Checking past warnings against changed rules shows a progress bar and then "Last checked", and the manual re-check sits in a ⋯ menu. The pricing note sits behind an ⓘ, and "Copy summary" says on hover that the summary holds counts and rule names only.
- **A macOS theme.** Settings › Appearance › Theme: Paper stays the default; macOS uses system colours and follows your accent colour and "Increase contrast". Serif headings stay with Paper.

## Changed

- **The index moves to schema 11.** The first start after the update re-reads every transcript once, so existing sessions gain roles, diffs, quota, modes and the wider search index. Review states, allowances, titles, "Source deleted" marks, file findings, quota samples, diffs and roles are kept. The migration runs in one transaction. Transcripts already deleted cannot be re-read: their sessions stay, without the new fields.
- **Insights opens faster.** Each period's card is kept and refreshed in the background, and each command is checked for outside-the-project effects once.
- **Protections are read, never written.** Trailwarden opens agent settings read-only and stores redacted snapshots. A snapshot counts only between the time it was first seen and the time it was last confirmed unchanged; a deleted or unreadable file ends it.
- **MCP returns message text.** `search_sessions` hands the calling agent short passages of your messages, redacted like everything else Trailwarden stores. Add the server only to agents you trust with that; see THREATMODEL.md.
- **Parsers follow today's formats.** Claude Code's permission mode and quota records are read as they are written today, and `trailwarden doctor` counts Codex `.zst` transcripts.
- **Quota rows follow retention.** They are pruned with the events they came from.
- **The rule list stays at 28.** R29 to R33 are extra checks outside that catalogue.

## Fixed

- **The first start after the update does not freeze.** A large index is upgraded in the background while the window and the panel say "Updating the index…". A second process opening the same index meanwhile (the CLI, the MCP server) waits for the upgrade instead of failing with "database is locked".
- **Stopping the live guard while it starts no longer crashes the app.**
- **Agent databases that change shape keep being read.** A Hermes or opencode release that renames or drops a column no longer drops that agent from the scan; only a layout Trailwarden recognises nothing in is reported.
- **A huge transcript line is skipped, not loaded.** A line over 32 MB is dropped as it streams instead of growing memory to the size of the file.
- **The demo index stays a demo.** No scan, Rescan, live guard or `trailwarden watch` reads real transcripts into it, and live scans stay out of any index opened with `TRAILWARDEN_DB`.
- **Accent colours read as text.** In the macOS theme a system accent used for text, symbols or a control tint keeps its hue and moves just far enough to read at 4.5:1; yellow, orange and green were the worst.
- **Larger text sizes fit.** The Sessions columns and the window's minimum grow with the text size, and an open window widens to it at once.
- **Counts, dates and percentages read right in every language.** "1 session · 12 events", one finding in the singular, German "du" throughout, and dates and percentages on charts, quota lines and rules in the app's language rather than the Mac's.
- **Codex app context is not a title.** The page and tool context the Codex app sends as `<external_…>` text no longer names a session or counts as your prompt; sessions already named that way are renamed after your first real prompt, once, without a reread.
- **The search palette's copy button says what it does.** "Copy command" copies the command that resumes the session; the button's tooltip shows it.
- **Search filters in the app's language.** `ajan:` `proje:` `kural:` `son:` in Turkish and the like; the English names always work.

## Before publishing, check on a Mac

Release checklist. None of this can run in CI; go through it once on a real Mac before the release is published.

- **Updating the index.** Open a 0.3 database with 0.9.0 (a copy, with `TRAILWARDEN_DB`): the window says "Updating the index…" and then opens on its own.

- **Upgrade from 0.3.** Open a 0.3 database with 0.9.0. Review states and allowances are kept, search finds old messages, a second launch does not re-read, and the first launch on a large index does not hit "database is locked" when a second window or the CLI is open.
- **`trailwarden doctor --formats` on real data.** A Codex `token_count` record carries `rate_limits` keys; the Codex `turn_context` `approval_policy` and sandbox fields; the Claude Code limit message and permission-mode record shapes, including newer modes such as "auto"; the Gemini CLI approval-mode key (the Gemini mode badge stays off until this is confirmed) and `toolCalls` `status` values; Cursor and opencode edit tool argument names (written from documentation, not from a real transcript); Claude Code `<command-name>` lines show as your prompt and `<local-command-stdout>` lines do not.
- **Real protections are read correctly.** A real Claude Code `permissions.deny` and a Codex `config.toml` show up as expected.
- **R30 on a synthetic session.** Add `Bash(rm -rf:*)` to a test project's deny list and let Trailwarden see it. Run a matching command in a session that bypasses permissions: one notification titled with R30. A refused call: none.
- **A session whose transcript is gone.** Open a session whose transcript was deleted before the upgrade: it shows the flat stream, not one empty turn.
- **⌘K and MCP.** From every tab and from the menu bar panel; Copy command copies the resume command, Open opens the session. Add the MCP server with the Settings line, then run `search_sessions` from Claude Code and read what comes back.
- **Insights.** The All period stays responsive on a large index. The charts react to hover and show the right unit; the tiles open the filtered Inbox; "Show all" opens and folds; a "Done outside the project" row opens its commands; the deny suggestions copy only ticked rows.
- **Layout.** The turns view and Insights at 960 pt wide and Text size = Larger; the tab bar stays on one line in German and Spanish too.
- **Large diffs.** An edit with a diff near 16 KB scrolls smoothly, and selecting a Bash event after it shows no stale diff.
- **Recovery steps.** The "What now?" Copy buttons copy the right text.
- **Session-ended note.** With the setting on, one note for a long unattended session; with it off, none. Starting and stopping the live guard never hangs, and switching it off during a large catch-up does not freeze the window.
- **macOS theme.** With "Increase contrast" and a non-default accent colour, including a light one such as yellow for accent-coloured text. Switching theme updates the main window and the menu bar at once (the Prices window on its next open).
- **VoiceOver.** A palette row (with its actions), a turn, the "What now?" section and a chart are read in full, in a sensible order.

# Trailwarden 0.3.0

Your agents delete their history. Trailwarden keeps it. This release adds an inbox for what needs a look, allowances that say what is fine, titles for every session, and an optional archive of the transcripts themselves.

## New

- **Inbox replaces Today.** Findings you have not reviewed come first, worst first. Each has four actions: Reviewed, Expected in this project, False alarm, Open. The first time, you choose whether to mark findings from before this update as reviewed. The menu bar badge and the panel count only unreviewed critical findings.
- **Allowances replace 30-day mutes.** Allow this command, this rule in this project, a glob pattern, or a rule everywhere, for 1 day, 30 days or forever. Old mutes carry over as command allowances. The Rules tab lists every allowance and lets you change its scope and duration. An allowed match never notifies, stays out of the inbox and is counted as allowed. When an allowance runs out it stops covering new matches; what happened before its end stays allowed. A new allowance or a rule you turn off reaches the live guard and `trailwarden watch` at once.
- **Notifications say what happens.** "Claude Code · Deletes your whole home folder": the project is the subtitle, the command is the body, and there is no rule id. Buttons: Reviewed, Expected in this project, Open; they answer every finding of that command, not only the one in the title. A tap on the summary opens the inbox. Every rule has a one-sentence consequence, in all six languages.
- **Session titles.** Claude Code's own title or summary if the session has one, otherwise the first thing you asked, redacted and cut to 60 characters, otherwise "Untitled session". The sidebar groups sessions into Today, Yesterday, This week and Older.
- **Source deleted, kept in Trailwarden.** When an agent removes a transcript, the session stays, with a badge. Resume is off and says why.
- **A heads-up before Claude Code cleans up.** When `cleanupPeriodDays` is about to delete old sessions, the inbox shows an info row. It reads your Claude Code settings and never changes them. It never sends a notification.
- **Archive (off by default).** Settings › Archive keeps a compressed copy of Claude Code, Codex, Gemini CLI and Copilot transcripts under `~/Library/Application Support/Trailwarden/Archive/`. Files are 0600, folders 0700. It only adds: if a transcript is shortened or rewritten, the earlier copy is kept as a version. Turning it on (in Settings or from the inbox) starts a full scan, so existing transcripts get their copy right away. Settings shows the space used and Show in Finder; a session whose source was deleted offers Show copy in Finder. Cursor, opencode and Hermes are not archived.
- **Retention: Forever, 1 year or 90 days.** Forever is the default. See Changed for what happens to a 0.2.5 setting.
- **R29: secrets left in agent settings files.** `~/.claude/settings*.json`, a project's `.claude/settings*.json`, `~/.codex/config.toml` and `~/.gemini/settings.json` are checked for keys and tokens. They are checked at every full scan, including the one the live guard makes when it starts. A hit is a warning in the inbox, never a notification, and only a masked preview is stored. It shows in the app; `trailwarden scan` does not list it in 0.3. The rule list stays at 28.
- **CLI.** `scan --include-reviewed` also lists reviewed findings. `--fail-on` counts only the findings that are printed. JSON output gains `review` and `allowed`. `doctor --share` prints versions, counts and false-alarm counts per rule id, with no paths, commands or names, so it is safe to paste into a bug report. `doctor --formats` counts the record types and keys in your transcripts, never their values.

## Changed

- **The index moves to schema 9.** The first start after the update re-reads every transcript once, so existing sessions get titles. Nothing is lost. Transcripts already deleted before the update cannot be re-read: their sessions get the "Source deleted" badge, and Claude Code sessions take their title from the first message the index kept.
- **The re-read can bring pruned events back.** Events removed earlier with "Clean up now" return if their transcript is still on disk, because the one-time re-read reads every file in full. Run "Clean up now" again if you want them gone.
- **The 0.2.5 retention setting is not carried over.** 0.3 keeps the record Forever until you pick 1 year or 90 days in Settings; nothing is deleted on its own after the update.
- **`trailwarden watch` grades with your rule settings,** the same rules the app uses (rules you turned off stay off), and picks up allowance and rule changes while it runs.
- **A rotated secret keeps its finding.** An R29 finding is keyed by file, rule and a digest of the masked line, so replacing a key on the same line does not bring a reviewed finding back.

## Before publishing, check on a Mac

Release checklist. None of this can run in CI; go through it once on a real Mac before the release is published.

- **Upgrade from 0.2.5.** Open a 0.2.5 database with 0.3.0. Mutes are kept as command allowances. The "mark findings from before this update reviewed" choice appears once. A session whose transcript was deleted before the upgrade shows the "Source deleted" badge.
- **Retention after the upgrade.** With a 0.2.5 retention setting in place, Settings shows Forever after the upgrade and the upgrade removes no events.
- **Allowances on the live path.** Allow a finding while the live guard is on, then let the agent write to the same transcript: the finding does not come back in the inbox, the badge or a notification.
- **Notification buttons.** Reviewed, Expected in this project and Open, from the lock screen and from Notification Center; on a command with two findings, both are answered. A tap on the summary opens the inbox, and an open inbox updates without a click.
- **Larger text and a narrow window.** The inbox and the sidebar at Text size = Larger, and at 960 pt wide: nothing clipped or overlapping.
- **VoiceOver.** An inbox row and the Allow… sheet are read in full, in a sensible order.
- **Archive.** Turn it on: a scan starts and copies appear for existing, unchanged transcripts too. Delete a test transcript: the session shows the "Source deleted" badge and Show in Finder opens the copy.
- **Titles.** Claude Code 2.x writes `type=custom-title` records; `trailwarden doctor --formats` on real transcripts lists them. Confirm that titles appear in the sidebar.
- **Privacy prompt.** macOS may ask for access to Files & Folders when R29 reads project settings under ~/Desktop or ~/Documents during a background scan. Confirm the prompt is clear, then decide whether to allow it.
- **`doctor --share`.** Read the output once for private text before it goes into any report.

# Trailwarden 0.2.5

Fewer false alarms, an interface that reads plainly and can be made larger, and the app starts when you log in if you want it to.

## New

- **Launch at login.** A switch in the first-run screen and in Settings. If macOS refuses (a copy run from Downloads, say), the reason shows in Settings and as a strip in the panel, instead of the switch silently snapping back.
- **Text size.** Settings › Text size: Standard, Large or Larger. The panel grows with it (340, 380 or 420 pt wide).
- **Plain rows, and "Show technical details".** Rows, the panel and notifications now say what happened in a sentence, with no rule ids or raw tool names. Turn on "Show technical details" in Settings, under Text size, to get them back, along with the regex, the session id, the raw JSON and the token breakdown.
- **Rule examples.** With technical details off, each rule in the Rules tab shows commands it flags and commands it leaves alone.
- **28 rules.** R28 warns on a risky database or deploy command.
- **Keyboard in the timeline.** Click a row, then ↑/↓ moves the selection (and loads more at the end), ⏎ moves to the detail pane, Esc comes back, ⌘C copies the command.
- **VoiceOver.** A row is read as one sentence: severity, summary, agent, time. Pickers announce their names and the active tab says "selected".

## Fixed

- **Fewer false alarms.** Measured on the synthetic corpus in the repository (`Tests/TrailwardenCoreTests/Fixtures/rules-corpus`): harmless shell commands flagged went from 73 of 427 to 52 of 430, and those flagged critical from 36 to 15. Risky commands caught went from 160 of 216 to 198 of 241 (25 risky commands were added to the corpus; all are caught). The CI test now holds these numbers, so they cannot slip back unnoticed.
- **Tool output and descriptions are no longer scanned.** A command's result, or the sentence an agent wrote about it, could trigger a rule that the command itself did not.
- **Wrapped commands are checked.** `bash -c "…"` (quoted or not), `env …` and `VAR=… command` were passed over; the command inside is now looked at. Codex's `["bash", "-lc", "…"]` calls are stored as the script they run.
- **Secret files.** Reading a private key or a credentials file is flagged whatever the command (an upload with `aws s3 cp`, `gsutil`, `rclone` or `gh gist`, `tee`, `mv`, `jq`, `gpg`, `7z`, a `docker -v` mount, a path handed to `xargs`, or `cd ~/.aws && cat credentials`), except commands that cannot read a file's content, such as `ls`, `stat`, `chmod` or `test`.
- **Your history is re-checked after the update.** The first start after an update that changed the built-in rules re-runs them over the whole index once (the app, `trailwarden scan` and the MCP server), with your rule settings and mutes. The index moves to schema 8.
- **Kept severities.** `kubectl delete pvc …` and `kubectl delete deployment.apps/…` stay critical, `find ~/Documents -delete` and `find /Users/demo -delete` are flagged, and so is `git push --force origin HEAD`.
- **Launch at login, unticked in the first-run screen,** no longer shows "Could not change the login item" for an app that was never registered.
- **Contrast.** Every text role is at least 4.5:1 (AA) on both backgrounds, in light and dark. Small links, timestamps and critical counts were the weak spots.
- **Untranslated strings.** Text that stayed in English in the other five languages is translated.
- **Deep links open the event.** A click on a row in Today or in the panel opens the timeline on that event, selected and scrolled into view, even when it is several pages down.
- **Panel and Rules tab.** The version moved into the places list, and the update row appears only when there is something to say. The Rules tab re-runs the rules on opening only when a rule or a mute changed.
- **Wording.** "Other sessions on this file" and "No other session touched it" now agree; a price that could not be saved is reported in a plain sentence, with the raw error only under technical details.
- **A Swift 6 isolation error** that only the app build caught, and the app is now built in CI.

## Before publishing, check on a Mac

None of this can run in CI. Go through it once on a real Mac.

- **Launch at login.** Toggle it in onboarding and in Settings. Untick it in onboarding on a fresh install: no failure strip appears. Run the app once from ~/Downloads (not /Applications) and confirm the failure text appears in Settings and as a strip in the panel. With "Show technical details" on, the raw error is appended.
- **Deep links.** Click a row in Today and in the menu bar panel. The timeline opens on that event, selected and scrolled into view, also for an event several pages down.
- **Text size.** Settings › Text size = Larger. Check the menu bar panel (420 pt wide), the timeline, Today, Usage, Rules (the severity picker) and Settings (the 120 pt control near the agent folders): nothing clipped or overlapping. Also the main window at its minimum width (960) at Larger.
- **Contrast.** In light and dark mode, small links (Copy, Mute, Reapply), timestamps and critical counts are readable.
- **Technical details.** Off: no rule ids (R12) or raw tool names in rows, panel or notifications. On: the raw tool name, rule id, regex, session id, raw JSON and token breakdown are all reachable.
- **VoiceOver.** A panel row and a timeline row are read as one sentence (severity, summary, agent, time). Pickers announce their names. The active tab announces "selected".
- **Keyboard.** Click a timeline row, then ↑/↓ moves the selection (loads more at the end), ⏎ moves focus to the detail pane, Esc returns to the list, ⌘C copies the selected command.

# Trailwarden 0.2.4

Usage now estimates what your tokens would cost at API prices, the app has its own icon, and secrets that slipped past the masking are caught.

## New

- **API cost estimate.** The Usage tab splits tokens by model and shows an "API equivalent": what the same tokens would have cost on each provider's pay-as-you-go API. It is an estimate, not a bill; a subscription costs what you pay for it. Prices are built into the release, "Update prices" in Settings › Prices reads a newer public list from this repository on request (the only network read besides the update check), and a price you enter, or mark as free, always wins.
- **An icon of its own.** A shield with a T on it, in the Dock and in the menu bar.

## Fixed

- **A private key cut off in a preview was stored in clear.** Previews are capped at 500 characters before masking, so `cat ~/.ssh/id_rsa` kept the key's first lines without its footer, and the key rule needed both ends. A key header now masks everything after it when the footer is missing.
- **More secret shapes are masked:** Google API keys (`AIza…`, which rule R27 already flagged), GitLab, Stripe, npm and Hugging Face tokens, JSON Web Tokens, `"Authorization": "Bearer …"` inside JSON, and a password inside a URL (`https://user:secret@host`). The "this looks like a path" exception for long runs of letters and slashes is stricter, so a base64 credential that happens to contain slashes is masked.
- **Dodging a rule with a heredoc.** `cat <<'EOF' | bash` and `python3 - <<'EOF'` had their script treated as file content and never checked. A heredoc that is piped into, or fed to, a shell or an interpreter is checked like any command.
- **The MCP server** crashed on `limit: -1` for `list_sessions`, and `search_events` read `-1` as "no limit". Page sizes are kept between 1 and 200.
- **The search index grew on every re-read** and could still match text that had been replaced. Rewritten events now update their search entry; the first launch rebuilds the index once (schema 6).
- **`trailwarden doctor`** reported every index as unhealthy (it expected schema 4).
- **Crashes on odd input:** a rule listed twice in `rule-preferences.json`, or an out-of-range number in Hermes, opencode or Cursor data, no longer stops the app or the scan.
- **Exports** shorten home paths in previews too and mask the branch name; export, preference and index files are private (0600) from the first byte. A busy agent database is reported instead of being read halfway.
- **Hermes** sessions that began before the last scan keep their folder and their token count.
- The first-run screen no longer says Trailwarden has no network access; it names the optional update check.
- **Token totals** from a corrupt agent database (counts near the 64-bit limit) no longer crash the app; sums stop at the largest number instead.
- **A password with `@` or `/` inside a URL** (a database URL whose password is `p@ss`, say) is now masked whole; part of it used to stay visible.
- **SQL fed to a database shell in a heredoc** (`psql`, `mysql`, `sqlite3`, `duckdb`, `mongosh`, `redis-cli` and others, before the `<<` or piped after it) is checked, so `DROP TABLE` inside it is flagged. The same goes for `eval`, `source`, `csh`, `tclsh` and `pwsh`.
- On a hidden app (⌘H) the Dock tile stays, and Settings no longer says notifications are "turned off" before anyone has been asked.

# Trailwarden 0.2.3

One window instead of six, one panel row instead of nine controls, and the interface finally speaks the language of the Mac it runs on.

## New

- **One window, tabs.** Today, Timeline, Report, Usage and Rules are tabs of the dashboard, with Settings behind a divider. ⌘1…⌘5 jump between them, ⌘, still opens Settings, ⌘R scans. The Window menu no longer lists a window per screen.
- **A shorter panel.** The row of nine controls under the menu bar panel became two buttons and a menu that unfolds inside the panel: Report, Usage, Rules, Settings, check for updates, quit.

## Fixed

- **Mixed languages.** Rule sentences came from `rules.json` in Turkish and were shown as stored, so an English window carried Turkish rules. They are resolved in the interface language when drawn; the stored text is only the fallback for a hand-written rule.
- **System menus.** The app declared no supported languages, so Window and Help stayed English on a Turkish Mac. It now lists all six, and Düzen/Görüntü/Pencere/Yardım appear where they should.
- **Notification permission.** The live guard could only ask on the first alert, and Settings could only report that notifications were off. Both ask now, Settings offers the System Settings link when the answer was no, and a grant made there is picked up without a restart.
- **The Dock tile.** Closing the last window left the app in the Dock with nothing to show for it, because the policy was computed while the closing window still counted as visible. A Dock click now brings the dashboard back, and the tile goes away with the last window.
- **The first scan shows its progress** ("Scanning… 42%") in the panel, the first-run screen and the window, and `trailwarden scan` prints a progress line on a terminal.
- **The npm package carries the signed, notarized MCP binary** from the release instead of a local build.

# Trailwarden 0.2.2

The command line tool and the MCP server now run on Intel Macs too, the downloadable binaries are signed and notarized, and the disk image opens with an Applications shortcut.

## Fixed

- **Intel Macs.** The npm package said it supported Intel but carried an Apple Silicon binary only ("Bad CPU type in executable"). The CLI and the MCP server are now universal (arm64 + x86_64) in the release tarball and on npm. The tarball is renamed `trailwarden-<version>-macos-universal.tar.gz`.
- **Signed command line binaries.** The tarball's `trailwarden` and `trailwarden-mcp` were ad-hoc signed, so a browser download was blocked by Gatekeeper. They are signed with the Developer ID and notarized.
- **Licenses in the npm package.** It now carries `LICENSE` and `Acknowledgements.txt` (the Zstandard decoder's BSD notice).
- **Disk image.** It opens with an `/Applications` link next to the app, so installing is one drag.
- **Homebrew.** The cask quits the menu bar app before an upgrade or uninstall, so `brew upgrade` no longer replaces a running app. Install with `brew tap tnalbant/trailwarden`, then `brew install --cask trailwarden` or `brew install trailwarden-cli`.
- **`TRAILWARDEN_DB`** now applies to the CLI and the MCP server as well as the app, so a trial run never writes into your real index.

# Trailwarden 0.2.1

The command line tool and the MCP server now carry their rules inside the binary, so the Homebrew, release-tarball, npm and `make install` builds work on their own.

Everything new in 0.2.0 is listed below.

## Fixed

- `trailwarden` and `trailwarden-mcp` installed without the app stopped with "unable to find bundle named Trailwarden_TrailwardenCore" the first time they checked a rule: the rules lived in a resource bundle that only the app carried. They are compiled in now (`scripts/embed-rules.py`), and a test keeps them identical to `rules.json`.
- The Homebrew formula asks for Xcode 16, which the Swift 6 package needs.

# Trailwarden 0.2.0

Trailwarden now watches your agents live and tells you within seconds when one runs something risky, shows which agent touched a file, and sums up a month of agent work on one page.

## New

- **Live guard.** FSEvents wakes Trailwarden when an agent appends to its transcript; the new lines are parsed, the rules run, and a critical finding becomes a macOS notification that opens the event when clicked. Settings → Live guard switches it off or widens it to warnings. The panel shows whether it is running. The index stays current without pressing Scan.
- **`trailwarden watch`** — the same live stream in a terminal, as text or one JSON object per finding.
- **Agent blame.** `trailwarden who <file|folder>` lists every agent that changed, read or ran a command on a path, newest first, with the command to resume the session that last changed it. The event detail pane shows the other agents on the same file, and the MCP server has a new `file_history` tool so an agent can check before it edits.
- **Report card.** A month of agent work on one page — commands, edits, files changed, who did the work, the most-changed files and the findings worth a look. It opens after the first scan. "Copy summary" puts counts and rule names on the clipboard, never a command, path or project name.
- **17 new rules (27 in all):** environment files, keychain password reads, launchd/cron persistence, shell startup files, agent settings and hooks, approval bypass flags (`--dangerously-skip-permissions`, `--yolo`), `git --no-verify`, GitHub deletions, package publishing, CI workflow edits, Gatekeeper/SIP/quarantine switched off, reverse shells, disk erase, destructive SQL, infrastructure teardown, an agent deleting transcripts or shell history, and API keys pasted into a command.
- **CI gate.** `trailwarden scan --fail-on critical|warn|info|none`.
- **`trailwarden rules apply`** re-runs the rules over the whole index from the terminal.
- **opencode.** Sessions in `~/.local/share/opencode/opencode.db` are read incrementally like Hermes: shell commands, reads, edits and token counts. Only the history tables are opened, never `credential`.
- **Optional automatic update check.** Settings → Automatic update check: off (default), weekly or monthly. When a new version is found you get one notification per version; clicking it opens the release page. It is still the same single GET for one small JSON file.
- **Cursor and GitHub Copilot.** Cursor's agent chats are read from the editor's state database (only the chat and step records; settings and sign-in data in the same file are never queried), and GitHub Copilot's agent sessions — Copilot CLI and the Copilot app — from `~/.copilot/session-state`. Terminal commands, file reads and edits, and token counts go through the same rules as every other agent. "Agent settings changed" and "Agent history deleted" now know Cursor's, Copilot's and opencode's files. Copilot Chat inside VS Code is not read yet.
- **Compressed Codex history.** Codex compresses older sessions to `.jsonl.zst`, and macOS has no zstd decoder, so those sessions were missing. The official Zstandard decompressor (BSD-3-Clause) is now built in — about 220 KB — and they are read like any other session, with the same event ids if Codex compresses a session after it was indexed.
- `--agent` accepts `gemini`, `hermes`, `opencode`, `cursor` and `copilot`.

## Fixed

- **Codex code mode.** Newer Codex builds wrap every tool call in JavaScript; the command column held that program, so no shell rule could match a Codex command. The real shell commands and patched files are read out of it now.
- **Fewer false alarms.** "Destructive delete" no longer fires on deep paths such as `rm -rf ~/.cache/x/y` or on uninstalling one app; `rm -f` without `-r` is not recursive; `sudo rm -rf /` is caught. "Write outside the project" no longer fires because a command calls `/usr/bin/grep`. `curl … | python3 -c '…'` (reading JSON) is not "download and run". `.env` reads are a warning of their own instead of a critical secret-file hit, and `.env.example` is not a secret. File content written through a heredoc or a patch no longer counts as paths the command touches.
- **Long paths were stored as `[redacted:blob]`.** The base64 mask matched any 64-character run of letters and slashes; paths are recognised and kept.
- Faster first scan of large histories: a multi-megabyte transcript line was searched for its end again on every read, and every secret pattern ran over every raw line; now the search resumes where it stopped and a pattern only runs when its fixed part (`sk-`, `AKIA`, …) is present. Same results, measured on 3.5 GB of Codex history.
- An index upgraded from the first schema could report "database disk image is malformed" on its first update.
- The first launch after updating re-reads every transcript once (schema 5), so older events get the Codex fix, the path fix and the new rules.
- Onboarding showed a Turkish word in every language for a missing folder.
- `latest.json` is built by `scripts/release.sh` and uploaded with every release, so "Check for updates" has something to read.
