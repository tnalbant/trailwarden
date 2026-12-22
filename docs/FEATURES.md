<!-- SPDX-License-Identifier: Apache-2.0 -->
# What Trailwarden does

The full list. The [README](../README.md) shows the eight you meet on the first
day; everything else lives here, in the same words, with a note at the end on how
each agent's history is read.

- **Inbox** — findings you have not looked at yet, worst first. Mark one Reviewed, Expected in this project, or False alarm; the menu bar badge counts only unreviewed critical findings.
- **Allowances** — tell Trailwarden a command, a rule in one project, a pattern or a rule everywhere is fine, for a day, 30 days or forever. Allowed matches never notify and stay out of the inbox. The Rules tab lists them.
- **Titles** — sessions are named by what they were about, and the sidebar groups them Today, Yesterday, This week, Older. A session whose source file is gone stays, marked "Source deleted — kept in Trailwarden".
- **Archive (off by default)** — a compressed copy of Claude Code, Codex, Gemini CLI and Copilot transcripts, so cleanup by the agent does not erase them. Private (0600/0700), append-only, under `~/Library/Application Support/Trailwarden/Archive/`.
- **Retention** — the record is kept forever by default; choose 1 year or 90 days in Settings.
- **Search** — ⌘K on any tab finds a message in every session and shows the passage with your words highlighted. Filters: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) and "quoted phrases". Copy command copies the command that picks the session up again; Open jumps to the session.
- **Turns** — a session reads as "You: …", the actions that followed (edits, commands, warnings), and "Agent: …". Expand a turn for its actions; the raw stream is one chip away.
- **Changes** — each edit is kept as a redacted diff (at most 16 KB), with the request that led to it, and a session lists the files it changed.
- **Done outside the project** — LaunchAgents, crontab, shell startup files, `~/.ssh`, `~/.aws`, agent settings, global installs and deletes beyond the project, in the session and in Insights. Never a notification.
- **Did your protection apply?** — Trailwarden reads the deny lists you set (Claude Code `permissions.deny`, Gemini CLI tool exclusions) and keeps a redacted snapshot of what was in effect and when. If an agent ran something your own deny list should have stopped, "Your protection did not apply" (R30) is critical and notifies by default; an allowance silences it, and "You can have Claude Code block these" offers deny entries as text to copy, each with a checkbox; everyday commands are never suggested. Protections are only read, never written. Codex has no deny list, so it has no R30.
- **Session modes** — a badge shows a session that ran Unattended, in a Sandbox or on Auto (the usual mode shows none), and Insights says what share of the sessions with a known mode ran unattended.
- **Warnings in plain words** — each warning says what happened ("A program was installed and opened") and belongs to one of six kinds: deleting, passwords and keys, installing and running programs, Mac settings and security, agent oversight, changes online. The inbox narrows to one kind; Copy puts a warning and its explanation on the clipboard, ready to ask an AI assistant what it means.
- **What now?** — every finding comes with plain steps to recover, some with a command to copy. Trailwarden never runs them.
- **Sequences** — a secret read and then sent to a non-local host, a burst of deletes, repeated moves to one place: warnings inside a session, never a notification.
- **Session finished (off by default)** — Settings › Live guard › "Tell me when a long session finishes": one note when an unattended session of at least 30 minutes and 50 actions has been quiet for 10 minutes, with its commands, files changed, warnings and an estimated cost.
- **A macOS theme** — Settings › Appearance › Theme: Paper (the default) or macOS, which follows your accent colour and "Increase contrast".
- **Live guard** — FSEvents tells Trailwarden the moment an agent appends to its
  transcript; the new lines are parsed, the rules run, and a critical finding
  becomes a macOS notification. Click it and Sessions opens on that event.
  No polling, no daemon, and nothing sent anywhere. The same stream is in the
  terminal: `trailwarden watch`.
- **38 risk rules** — destructive deletes, `curl … | sh`, secret and keychain
  reads, API keys pasted into a command, `--dangerously-skip-permissions`,
  `git commit --no-verify`, launchd/cron persistence, shell-startup and agent
  settings edits, CI workflow edits, `DROP TABLE`, `terraform destroy`, disk
  erase, reverse shells, Gatekeeper/SIP switched off, an agent deleting its
  own transcripts, software installed for the whole machine and then started,
  and an agent that carried on after its app told it to continue while nobody
  was watching. Each single-command rule is data in [`rules.json`](Sources/TrailwardenCore/Resources/rules.json)
  and has a table of commands that must and must not match.
- **Agent blame** — `trailwarden who src/App.swift` lists every agent that
  changed, read or ran a command on a file, newest first, with the command to
  resume the session that last changed it. Works on folders too.
- **Sessions** — every session, every tool call, grouped by project, with the
  branch and working directory the agent ran in.
- **CI gate** — `trailwarden scan --since 1d --fail-on critical` exits 1 when a
  finding at or above the threshold is in the window.
- **Audit export** — `trailwarden export --md` produces a human-readable, redacted
  record for a date range (API keys, tokens, private keys and long base64 blobs
  are masked; home-directory paths are shortened to `~`).
- **Insights** — one period of agent work (7, 30, 90 days or All) on one page: commands, edits, files changed, who did the work, the most-changed files and the findings worth a look; "Copy summary" gives you counts and rule names only, safe to paste. Then a token chart stacked by agent, a per-agent breakdown, split by model, with an "API equivalent" cost per session and per project. It is an estimate, not a bill: on a subscription the same tokens cost something else. Prices are built in, can be refreshed by hand, and any price you enter (or mark as free) always wins. Quota comes from the transcripts too, labelled estimated: Codex rate-limit fullness and reset time, and Claude Code "usage limit reached" episodes. It is hidden when there is nothing to show.
- **Remaining allowance, if you ask** — save an API key in Settings and "Ask now" in Insights shows what is left at opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita or Synthetic: the used share of each window with its reset, or the balance and, from the last readings, about how long it lasts. One request per click to the service itself; the key stays in the macOS Keychain. OpenAI, Anthropic and Google are not in it: they show a balance only to an organisation's admin key, or not at all.
- **At a glance** — Insights shows three charts (tokens by agent, cost at API prices, rule hits), with the total in the middle and the amount on hover, daily tokens per agent on hover, long lists folded behind "Show all (N)", and the critical and warning tiles open the Inbox filtered to them.
- **Resume** — the exact command to carry on from a session (`claude --resume`,
  `codex resume`, `gemini --resume`, `opencode --session`, `hermes --resume`),
  quoted and ready to copy.
- **MCP server** — `trailwarden-mcp` speaks JSON-RPC over stdio so other agents
  can ask the same questions (`search_events`, `list_sessions`, `get_event`,
  `file_history`, `audit_summary`, `search_sessions`, `session_summary`). `file_history` lets an agent check who else
  is working on a file before it edits it. `search_sessions` returns short, redacted passages of your messages to the agent that asks. Settings › For your agents shows the line to add the server to Claude Code, Codex or Cursor, with Copy; Trailwarden never edits their files.
- **Made for daily use** — launch at login (a failure is shown, not hidden), text size Standard, Large or Larger, and plain rows by default: turn on "Show technical details" to see rule ids, raw tool names and raw errors. Rows are read by VoiceOver as one sentence, and the Sessions list works with ↑/↓, ⏎, Esc and ⌘C.

Codex's newer "code mode" wraps every call in a small JavaScript program;
Trailwarden reads the shell commands and patched files out of it, so
Sessions shows `git push --force`, not `text(await tools.exec_command({cmd:…`.
Codex compresses older sessions to `.jsonl.zst`; Trailwarden reads those too,
with the official Zstandard decoder built in (no extra install), so months of
Codex history are not missing from Sessions.

Agents that keep history in SQLite (Hermes: `~/.hermes/state.db`, opencode:
`~/.local/share/opencode/opencode.db`) are read incrementally through a
watermark, so a scan only parses what is new. Only the history tables are read;
opencode's `credential` table is never opened.

Cursor keeps its agent chats in the editor's state database
(`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`).
Trailwarden reads only the chat and step records in it (`composerData:*`,
`bubbleId:*`) — never the editor settings or sign-in data stored next to them.
GitHub Copilot's agent (the Copilot CLI and the Copilot app) writes one log per
session under `~/.copilot/session-state/<id>/events.jsonl`; that log is read
like any transcript. Copilot Chat inside VS Code is not read yet.

It is a **read-only observer**: Trailwarden does not run agents, does not intercept
them, and does not modify their files. It reads `~/.claude`, `~/.codex`, `~/.gemini`,
`~/.copilot` and the databases above the same way you would, and keeps its own SQLite index under
`~/Library/Application Support/Trailwarden/`.
