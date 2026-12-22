<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

**English** · [Türkçe](README.tr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Français](README.fr.md)

**Your agents can delete their history. Trailwarden keeps it.**

**The audit trail for your coding agents.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot and Hermes Agent already write down everything they do on your Mac. Trailwarden reads
those transcripts, tells you the moment an agent runs something risky, shows which
agent touched which file, and turns a month of agent work into one page you can
read — or hand to someone else, redacted.

Nothing about your agents leaves the machine: no account, no server, no
telemetry. It goes online for three things only, each of them a plain read you
ask for: an update check, the public price list, and — if you save an API key for
a service — what is left of your allowance there. All three are described in
[Privacy](#privacy).

```bash
brew trust tnalbant/trailwarden    # once: Homebrew asks before a third-party tap
brew tap tnalbant/trailwarden      # once
brew install --cask trailwarden    # menu bar app
brew install trailwarden-cli       # CLI + MCP server
```

[DMG from Releases](https://github.com/tnalbant/trailwarden/releases/latest) · [every install method](docs/INSTALL.md) · [what makes it different](#what-makes-it-different)

A 101-second look at what it does:

https://github.com/user-attachments/assets/ec0de5a4-0ab7-476f-8e58-2060e3848f21

> Status: **v1.5.0** — sees what an agent installed and started on its own, and when it carried on while nobody was watching; warnings in plain words, in six kinds, ready to copy and ask an assistant about; search across every message and ⌘K, turns, your protections checked, Insights with charts, quota and cost, 36 rules.
> Interface in English (US), Turkish, German, Spanish, Italian and French.

![Insights](docs/screenshots/report-light.png)

## Why

An agent that ran 400 commands overnight leaves three things behind: raw `.jsonl`
files, a long chat, and a vague feeling. Trailwarden answers the questions that
feeling is about:

| Question | Where |
|---|---|
| Did an agent just do something I would have stopped? | **Live guard** — a notification within seconds |
| Which agent changed this file, and when? | `trailwarden who <file>` · detail pane · MCP |
| What did my agents do this month? | **Insights** |
| Can CI fail when an agent did something risky? | `trailwarden scan --fail-on critical` |
| What exactly ran, and how do I pick that session up again? | **Sessions** + resume command |

## What it does

- **Live guard** — FSEvents tells Trailwarden the moment an agent appends to its
  transcript; a critical finding becomes a notification within seconds. No
  polling, no daemon. The same stream is in the terminal: `trailwarden watch`.
- **38 risk rules** — destructive deletes, `curl … | sh`, keychain reads,
  `DROP TABLE`, and the rest. Each finding says in plain words what happened. The
  rules are data in [`rules.json`](Sources/TrailwardenCore/Resources/rules.json).
- **Inbox** — findings you have not looked at yet, worst first: Reviewed, Expected
  in this project, or False alarm. The menu bar badge counts only unreviewed
  critical ones.
- **Agent blame** — `trailwarden who src/App.swift` lists every agent that
  changed, read or ran a command on a file, newest first, with the command to
  resume the session that last changed it.
- **Search** — ⌘K finds a message in every session and shows the passage with your
  words highlighted; filters `agent:` `project:` `rule:` `since:`.
- **Insights** — one period of agent work (7, 30, 90 days, All) on one page:
  commands, edits, who did the work, the most-changed files, a token chart stacked
  by agent, an "API equivalent" cost per session and the rule hits. "Copy summary"
  gives counts and rule names only, safe to paste.
- **Did your protection apply?** — reads the deny lists you set (Claude Code
  `permissions.deny`, Gemini CLI tool exclusions) and keeps a redacted snapshot of
  what was in effect. If an agent ran something your own deny list should have
  stopped, R30 is critical and notifies by default; the fix is offered as text to
  copy. Protections are only read, never written.
- **A gate and a record** — `trailwarden scan --fail-on critical` exits 1 in CI;
  `trailwarden export --md` writes a redacted, human-readable record for a date
  range; `trailwarden-mcp` lets other agents ask the same questions.

It is a **read-only observer**: no hooks, no proxy, no interception, and it never
modifies the agents' files.

The other nineteen — allowances, titles, archive, retention, turns, changes,
sequences, session modes, resume, accessibility, the full MCP surface — are in
[`docs/FEATURES.md`](docs/FEATURES.md), next to how each agent's history is read.

## What makes it different

- **Open source, all of it** — Apache-2.0, an SPDX header on every file, and the
  rules are data you can read and change.
- **A read-only observer** — it reads the transcripts the agents already write. No
  hooks, no proxy, no interception.
- **Nothing online behind your back, enforced in CI** — a network API anywhere in
  `Sources/` outside the two files that may use one fails the build.
- **It checks your protections too** — your deny lists are snapshotted, and R30
  says when one of them should have stopped a command.
- **A record you can hand over** — `trailwarden export --md`: redacted, readable,
  for a date range.
- **One app, three ways in** — menu bar app, `trailwarden` CLI, `trailwarden-mcp`
  server; six interface languages.

## Screenshots

Light, on Sessions, with the filters and the inspector:

![Sessions](docs/screenshots/timeline-light.png)

Dark, on Insights:

![Insights](docs/screenshots/usage-dark.png)

Every screenshot is taken against an invented database (`scripts/seed-demo.py`),
so no real project appears in them.

The first short, 21 seconds, in paper:

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Install

| Method | Installs |
|---|---|
| `brew install --cask trailwarden` | menu bar app |
| `brew install trailwarden-cli` | CLI + MCP server |
| DMG from [Releases](https://github.com/tnalbant/trailwarden/releases) | menu bar app |
| `npm install -g trailwarden-mcp` | MCP server |
| `git clone … && make install` | CLI + MCP server |

See [docs/INSTALL.md](docs/INSTALL.md) for each method, including how to wire
the MCP server into a client.

## Requirements

- macOS 14 (Sonoma) or later
- Swift 6 toolchain (Xcode 16+) when building from source

## Command line

```bash
trailwarden scan                           # index new transcript lines, list findings
trailwarden watch                          # live: print each finding as it happens
trailwarden who Sources/App.swift          # which agent touched this file
trailwarden scan --since 1d --fail-on warn # CI gate: exit 1 on a warning or worse
trailwarden export --md --since 7d > audit.md
trailwarden rules test "git push --force origin main"
trailwarden rules apply                    # re-run the rules over the whole index
trailwarden scan --include-reviewed       # also list findings you already reviewed
trailwarden doctor --share                 # counts for a bug report: no paths, commands or names
trailwarden doctor --formats               # which record types your agents write
trailwarden doctor
```

Exit codes: `0` clean, `1` findings at or above `--fail-on` (default `critical`),
`2` usage error.

## Try it without your own data

```bash
swift build
python3 scripts/seed-demo.py /tmp/trailwarden-demo.sqlite   # 30 invented days, real rules

# after `xcodegen generate` + an xcodebuild, point the app at the demo index:
TRAILWARDEN_DB=/tmp/trailwarden-demo.sqlite \
  "$(xcodebuild -project Trailwarden.xcodeproj -scheme Trailwarden -configuration Debug \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {print $2; exit}')/Trailwarden.app/Contents/MacOS/Trailwarden"
```

The CLI reads the same file: `trailwarden who --db /tmp/trailwarden-demo.sqlite src/router.ts`.

`TRAILWARDEN_DB` points the app, the CLI and the MCP server at another index — the
demo, or a copy taken for a bug report; `--db` still wins on the command line. The live guard and `trailwarden watch` stay off for such an index (they would
write your real transcripts into it) unless `TRAILWARDEN_LIVE=1` is set. The demo
index itself is marked by `seed-demo.py`: no scan, Rescan, live guard or `watch` reads
real transcripts into it, however it is opened.

## Development

```bash
swift build          # TrailwardenCore, trailwarden (CLI), trailwarden-mcp
swift test
xcodegen generate    # produces Trailwarden.xcodeproj for the menu-bar app
open Trailwarden.xcodeproj
```

The Xcode project is generated, not committed: `project.yml` is the source of
truth. Install XcodeGen with `brew install xcodegen`.

### Layout

```
Sources/TrailwardenCore   parsers, event model, rule engine, store, redaction
Sources/CZstd             vendored Zstandard decompressor (BSD-3-Clause, unmodified)
Sources/TrailwardenCLI    `trailwarden` command line tool
Sources/TrailwardenMCP    stdio MCP server
Sources/TrailwardenApp    SwiftUI menu-bar app (driven by project.yml)
Tests/                  synthetic fixtures only — real transcripts are never committed
```

## Privacy

Trailwarden is built for people who do not want their agent transcripts uploaded
anywhere. Two rules follow from that and are enforced in CI:

1. No networking code in `Sources/` except in two files. The first is the update
   check in `Sources/TrailwardenApp/Update/UpdateChecker.swift`, which runs when
   you click it, or on the weekly/monthly schedule you can turn on in Settings
   (off by default). CI enforces both halves: a network API anywhere else fails
   the build, and a file losing its reason to be on the list fails it too.
   "Update prices" is one GET for the public `prices.json` in this repository,
   made only when you click it.
   The second file, `Sources/TrailwardenApp/Balance/BalanceClient.swift`, does
   nothing until you save an API key in Settings › Remaining allowance. "Ask now"
   then sends one GET to that service's own address with the key, and nothing
   about your agents or your Mac. There is no schedule. The key is kept in the
   macOS Keychain, on this Mac only. The live guard uses
   FSEvents (file-change notifications from the kernel) and local notifications;
   neither touches the network.
2. No real `.jsonl` transcript in the repository; tests use hand-written
   synthetic fixtures only.

The index database and every export are written with mode `0600`. The threat
model and the reporting process live in [THREATMODEL.md](THREATMODEL.md) and
[SECURITY.md](SECURITY.md).

## License

Apache-2.0. Every source file carries an SPDX header.

### Third-party software

- [swift-argument-parser](https://github.com/apple/swift-argument-parser)
  (Apache-2.0), command line only.
- [Zstandard](https://github.com/facebook/zstd) v1.5.7, decompressor only,
  Copyright (c) Meta Platforms, Inc. and affiliates, used under the
  BSD-3-Clause license. The license text is in
  [Sources/CZstd/LICENSE](Sources/CZstd/LICENSE) and ships inside the app as
  `Acknowledgements.txt`.
