# Threat model

**English** · [Türkçe](THREATMODEL.tr.md)

## What Trailwarden is

A local reader for the transcript files that coding agents already write to
disk. It turns them into an index you can search, shows the risky steps, and
lets you export a redacted record.

## Assumptions

1. The transcripts are already on disk, in the user's home directory, readable
   by the user. Trailwarden does not create that exposure; it reads it.
2. The user owns the machine and the account.
3. Trailwarden runs with the user's privileges. It does not ask for root, does
   not install a privileged helper, and is not a background daemon.

4. The live guard is part of the app process. It asks the kernel (FSEvents)
   which transcript files changed and posts local notifications through the
   user's own Notification Center; it opens no socket and starts no helper.

## What it protects against

- **Leaving the machine.** The app never sends anything about the agents. Exactly two
  files in the codebase make network calls. `Sources/TrailwardenApp/Update/UpdateChecker.swift`
  makes two. The first is a GET for one small JSON document (`version`, `notes`, `url`), no cookies, no
  identifiers, no query string. It runs when the reader clicks "Check for
  updates", or — only if the reader picks a schedule in Settings, which is off by
  default — at most once a week or once a month. The same file makes one more GET,
  only when the reader clicks "Update prices": the public `prices.json` in the
  project's repository, used for the API cost estimate. It has no schedule; the
  downloaded list must parse, carry a date and hold sane rates before it is kept,
  and it never replaces a price the reader entered.
  `Sources/TrailwardenApp/Balance/BalanceClient.swift` asks a service what is left
  of the reader's allowance or balance: one GET per service, only for a service the
  reader saved a key for and only when they click "Ask now". The addresses are
  constants in `BalanceService.swift`; redirects are refused, so a key cannot be
  passed on; no cookies, no schedule, nothing about the agents or the Mac. Everything
  else stays local, and CI fails the build if a network API appears in any other file
  under `Sources/`.
- **The API keys the reader saves.** Such a key can also spend money, so it is the most
  sensitive thing Trailwarden holds. It is stored in the login Keychain only, not
  synchronised, is never shown again after it was pasted, and never reaches the index,
  a log, an export or an agent; Trailwarden does not look for keys itself, neither in
  the environment nor in the files of the agents. What the services answered is kept
  in `balances.json` (figures and times, 0600). Malware running as the reader is
  out of scope here as elsewhere: advise a separate key with a spending limit where a
  service offers one.
- **Secrets in exports.** Known token shapes are masked before storage and
  again on export; the raw line is masked too. A test asserts every documented
  pattern is caught, and an export test asserts a token never reaches the file.
  An update that knows more shapes masks the stored records once more and
  rewrites the index file, so the old text does not stay in its free space.
- **Accidental disclosure in a shared file.** Home paths become `~`, exports
  are 0600, and the JSON contract carries no raw transcript line.
- **Losing the record when an agent cleans up.** Off by default, the archive
  keeps a compressed copy of Claude Code, Codex, Gemini CLI and Copilot
  transcripts under `~/Library/Application Support/Trailwarden/Archive/`. Files
  are 0600 and folders 0700. It is append-only: a transcript that is shortened
  or rewritten keeps its earlier copy as a version. The copy is unredacted and
  unencrypted: it holds whatever secrets the transcripts hold, readable by
  anything that runs as your user. That is why it is opt-in. Cursor, opencode
  and Hermes are not archived.
- **Secrets left in agent settings.** Rule R29 reads `~/.claude/settings*.json`,
  project `.claude/settings*.json`, `~/.codex/config.toml` and
  `~/.gemini/settings.json` read-only, and stores only a redacted preview. A
  finding is keyed by file, rule and a digest of the redacted line, so a secret
  rotated on the same line keeps the same key: a finding you reviewed stays
  reviewed.
- **Silent rewriting of the record.** Events have stable ids derived from their
  transcript, so re-reading a file replaces the same rows instead of adding or
  dropping any. Rows are removed only by an explicit `prune` or the retention
  you choose (Forever by default), and rule hits are rewritten only when the
  rules change. Trailwarden does not make the index tamper-proof: the owner of
  the account can edit it like any other file.

## What it does not protect against

- An attacker who already has your account. The index is readable by your user.
- A compromised agent writing false transcripts. Trailwarden records what the
  agent wrote; it cannot verify that the agent was honest.
- Secrets the agents wrote into their own logs before Trailwarden ran. Redaction
  is pattern based: an unusual secret shape can pass through.
- Disk-level attackers (FileVault is the answer there, not this app).

## Trust boundaries

| Boundary | Risk | Mitigation |
|---|---|---|
| transcript files → parser | malformed input | line-level tolerance, a broken file never aborts a scan |
| editor state database → Cursor parser | reading more than the chats (settings, sign-in tokens live in the same file) | opened read-only; the only queries are key-range reads of `composerData:` and `bubbleId:` rows in `cursorDiskKV`; `ItemTable` is never queried, and a test plants a token there to prove it stays unread |
| `.zst` archive → decoder | malformed or hostile compressed data | the official Zstandard decoder (fuzzed upstream), streamed in bounded chunks; a frame asking for a window over 128 MB is refused; a corrupt or truncated file fails that file only |
| parser → database | redaction miss | rules run on raw text, store only ever sees masked text |
| database → export | leaking paths or tokens | second redaction pass, `~` shortening, 0600 |
| rules file → regex engine | catastrophic backtracking | the shipped patterns are anchored and bounded, and every one is exercised by a table of matching and non-matching commands; users can switch rules off or regrade them, not add regexes |
| index → notification | a command shown on the lock screen | the notification carries the already-masked command; macOS hides notification previews on the lock screen by default |
| index → MCP client | the agent that asks gets text from your conversations | `search_sessions` returns short passages of message text to the calling agent, redacted like everything stored; connect `trailwarden-mcp` only to agents you trust with that. The Settings › For your agents section only shows the line to add it, with Copy, and never writes an agent's configuration |
| agent settings → protection reader | writing to, or leaking from, the files that guard your agents | deny lists, permission modes and approval settings are opened read-only and stored as a redacted snapshot with the time it was first seen and last confirmed; Trailwarden never writes them. "Your protection did not apply" (R30) is raised only when the entry is known to have been in effect at that time, and it notifies by default |
| index → recovery steps | a suggested command doing harm if run blindly | steps and "You can have Claude Code block these" are text with a Copy button; Trailwarden never runs them and never edits your settings |
| index → clipboard (copy a warning) | a command and folder pasted into an AI assistant outside this Mac | copied only on a click; built from the stored, already-masked command, with paths home-shortened to `~` and no session or event id; a test asserts the home folder and the ids never reach it |
| index → shareable summary | leaking work details | the report card's summary is built from counts, agent names and rule titles only; a test asserts no command, path or project name reaches it |
