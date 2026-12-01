<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

[English](README.md) · [Türkçe](README.tr.md) · **Deutsch** · [Español](README.es.md) · [Italiano](README.it.md) · [Français](README.fr.md)

**Deine Agenten löschen ihren Verlauf. Trailwarden bewahrt ihn auf.**

https://github.com/user-attachments/assets/ec0de5a4-0ab7-476f-8e58-2060e3848f21

**Das Prüfprotokoll für deine Coding-Agenten.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot und Hermes Agent schreiben schon jetzt alles mit, was sie auf deinem Mac tun. Trailwarden liest
diese Transkripte, sagt dir in dem Moment Bescheid, in dem ein Agent etwas Riskantes ausführt, zeigt, welcher
Agent welche Datei angefasst hat, und macht aus einem Monat Agentenarbeit eine einzige Seite, die du
lesen kannst – oder geschwärzt an andere weitergeben.

Nichts über deine Agenten verlässt den Rechner: kein Konto, kein Server, keine
Telemetrie. Die App geht nur für zwei Dinge ins Netz, beide aus einer Datei. Die
Update-Prüfung ist ein GET auf eine kleine JSON-Datei im neuesten GitHub-Release,
ausgelöst per Klick oder, wenn du es in den Einstellungen einschaltest, höchstens
wöchentlich oder monatlich (standardmäßig aus). „Preise aktualisieren“ ist ein GET
auf die öffentliche `prices.json` in diesem Repository, für die Kostenschätzung,
und nur per Klick. Die CI schlägt fehl, sobald irgendwo sonst in `Sources/` eine
Netzwerk-API auftaucht.

> Status: **v1.0.0** – sieht, was ein Agent von sich aus installiert und gestartet hat und wann er weitermachte, während niemand zusah; Warnungen in klaren Worten, in sechs Arten, zum Kopieren für eine Frage an einen Assistenten; Suche über jede Nachricht und ⌘K, Gesprächsrunden, Prüfung deiner Schutzmaßnahmen, Einblicke mit Diagrammen, Kontingent und Kosten, 36 Regeln.
> Oberfläche auf Englisch (US), Türkisch, Deutsch, Spanisch, Italienisch und Französisch.

![Einblicke](docs/screenshots/report-light.png)

## Warum

Ein Agent, der über Nacht 400 Befehle ausgeführt hat, hinterlässt drei Dinge: rohe `.jsonl`-Dateien,
einen langen Chat und ein ungutes Gefühl. Trailwarden beantwortet die Fragen, um die es bei
diesem Gefühl geht:

| Frage | Wo |
|---|---|
| Hat ein Agent gerade etwas getan, das ich gestoppt hätte? | **Live-Wächter** – eine Benachrichtigung innerhalb von Sekunden |
| Welcher Agent hat diese Datei wann geändert? | `trailwarden who <file>` · Detailbereich · MCP |
| Was haben meine Agenten diesen Monat getan? | **Einblicke** |
| Kann die CI fehlschlagen, wenn ein Agent etwas Riskantes getan hat? | `trailwarden scan --fail-on critical` |
| Was genau lief, und wie setze ich diese Sitzung fort? | **Sitzungen** + Befehl zum Fortsetzen |

## Screenshots

Hell, in „Sitzungen“, mit den Filtern und dem Inspektor:

![Sitzungen](docs/screenshots/timeline-light.png)

Dunkel, in „Einblicke“:

![Einblicke](docs/screenshots/usage-dark.png)

Jeder Screenshot entsteht auf einer erfundenen Datenbank (`scripts/seed-demo.py`),
sodass darin kein echtes Projekt zu sehen ist.

Der erste Kurzfilm, 21 Sekunden, aus Papier:

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Was es kann

- **Eingang** – Funde, die du noch nicht angesehen hast, die schlimmsten zuerst. Markiere einen als Geprüft, In diesem Projekt erwartet oder Fehlalarm; das Badge in der Menüleiste zählt nur ungeprüfte kritische Funde.
- **Freigaben** – sag Trailwarden, dass ein Befehl, eine Regel in einem Projekt, ein Muster oder eine Regel überall in Ordnung ist: für einen Tag, 30 Tage oder dauerhaft. Freigegebene Treffer melden sich nie und bleiben aus dem Eingang. Der Tab Regeln listet sie.
- **Titel** – Sitzungen heißen nach ihrem Thema, die Seitenleiste gruppiert sie nach Heute, Gestern, Diese Woche, Älter. Eine Sitzung, deren Quelldatei fehlt, bleibt erhalten, markiert mit "Quelle gelöscht – in Trailwarden aufbewahrt".
- **Archiv (standardmäßig aus)** – eine komprimierte Kopie der Transkripte von Claude Code, Codex, Gemini CLI und Copilot, damit das Aufräumen des Agenten sie nicht löscht. Privat (0600/0700), nur anfügend, unter `~/Library/Application Support/Trailwarden/Archive/`.
- **Aufbewahrung** – das Protokoll bleibt standardmäßig für immer; in den Einstellungen wählst du 1 Jahr oder 90 Tage.
- **Suche** – ⌘K findet auf jedem Tab eine Nachricht in allen Sitzungen und zeigt die Passage mit hervorgehobenen Wörtern. Filter: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) und „Phrasen in Anführungszeichen“. Befehl kopieren kopiert den Befehl, mit dem du die Sitzung fortsetzt; Öffnen springt zur Sitzung.
- **Runden** – eine Sitzung liest sich als „Du: …“, die darauf folgenden Aktionen (Änderungen, Befehle, Warnungen) und „Agent: …“. Klappe eine Runde auf, um ihre Aktionen zu sehen; der rohe Strom ist einen Klick entfernt.
- **Änderungen** – jede Bearbeitung wird als geschwärzter Diff gespeichert (höchstens 16 KB), mit der Anfrage, die dazu geführt hat; eine Sitzung listet die geänderten Dateien.
- **Außerhalb des Projekts erledigt** – LaunchAgents, crontab, Shell-Startdateien, `~/.ssh`, `~/.aws`, Agent-Einstellungen, globale Installationen und Löschungen außerhalb des Projekts, in der Sitzung und in den Einblicken. Nie eine Benachrichtigung.
- **Hat dein Schutz gegriffen?** – Trailwarden liest die Sperrlisten, die du gesetzt hast (Claude Code `permissions.deny`, Werkzeug-Ausschlüsse von Gemini CLI), und hält eine maskierte Momentaufnahme fest, was wann galt. Hat ein Agent etwas ausgeführt, das deine eigene Sperrliste hätte stoppen sollen, ist "Dein Schutz hat nicht gegriffen" (R30) kritisch und meldet sich standardmäßig; eine Ausnahme schaltet es stumm, und „Das kannst du Claude Code sperren lassen“ bietet Sperreinträge als Text zum Kopieren an, jeder mit einem Kontrollkästchen; alltägliche Befehle werden nie vorgeschlagen. Schutzmaßnahmen werden nur gelesen, nie geschrieben. Codex hat keine Sperrliste, also auch kein R30.
- **Sitzungsmodi** – ein Abzeichen zeigt, ob eine Sitzung Unbeaufsichtigt, in einer Sandbox oder Automatisch lief (der übliche Modus zeigt keines); Einblicke nennt, welcher Anteil der Sitzungen mit bekanntem Modus unbeaufsichtigt lief.
- **Warnungen in klaren Worten** – jede Warnung sagt, was passiert ist („Ein Programm wurde installiert und geöffnet“), und gehört zu einer von sechs Arten: Löschen, Passwörter und Schlüssel, Programme installieren und starten, Mac-Einstellungen und Sicherheit, Aufsicht über Agenten, Änderungen im Netz. Der Eingang lässt sich auf eine Art eingrenzen; Kopieren legt eine Warnung mit ihrer Erklärung in die Zwischenablage, bereit für die Frage an einen KI-Assistenten, was sie bedeutet.
- **Und jetzt?** – zu jedem Befund gibt es schlichte Schritte zur Wiederherstellung, manche mit einem Befehl zum Kopieren. Trailwarden führt sie nie aus.
- **Abfolgen** – ein Geheimnis wird gelesen und an einen nicht lokalen Host geschickt, viele Löschungen in kurzer Zeit, wiederholte Verschiebungen an einen Ort: Warnungen innerhalb einer Sitzung, nie eine Benachrichtigung.
- **Sitzung beendet (standardmäßig aus)** – Einstellungen › Live-Wächter › "Melden, wenn eine lange Sitzung endet": eine Meldung, wenn eine unbeaufsichtigte Sitzung von mindestens 30 Minuten und 50 Aktionen 10 Minuten lang still ist, mit Befehlen, geänderten Dateien, Warnungen und geschätzten Kosten.
- **Ein macOS-Design** – Einstellungen › Darstellung › Design: Papier (Standard) oder macOS, das deiner Akzentfarbe und "Kontrast erhöhen" folgt.
- **Live-Wächter** – FSEvents meldet Trailwarden in dem Moment, in dem ein Agent an sein
  Transkript anhängt; die neuen Zeilen werden geparst, die Regeln laufen, und ein kritischer Befund
  wird zu einer macOS-Benachrichtigung. Ein Klick darauf öffnet „Sitzungen“ an diesem Ereignis.
  Kein Polling, kein Daemon, und nichts wird irgendwohin gesendet. Derselbe Strom ist im
  Terminal verfügbar: `trailwarden watch`.
- **36 Risikoregeln** – zerstörerische Löschbefehle, `curl … | sh`, Zugriffe auf Geheimnisse und den Schlüsselbund,
  in einen Befehl eingefügte API-Schlüssel, `--dangerously-skip-permissions`,
  `git commit --no-verify`, launchd-/cron-Persistenz, Änderungen an Shell-Startdateien und Agent-
  Einstellungen, Änderungen an CI-Workflows, `DROP TABLE`, `terraform destroy`, Datenträger-
  löschung, Reverse Shells, abgeschaltetes Gatekeeper/SIP, ein Agent, der seine
  eigenen Transkripte löscht, Software, die für den ganzen Mac installiert und dann gestartet wird,
  und ein Agent, der weitermacht, nachdem seine App ihm „weiter“ sagte, während niemand zusah.
  Jede Regel für einzelne Befehle ist Daten in [`rules.json`](Sources/TrailwardenCore/Resources/rules.json)
  und hat eine Tabelle mit Befehlen, die treffen müssen und nicht treffen dürfen.
- **Agent-Blame** – `trailwarden who src/App.swift` listet jeden Agenten auf, der eine Datei
  geändert, gelesen oder einen Befehl auf ihr ausgeführt hat, neueste zuerst, mit dem Befehl, um
  die Sitzung fortzusetzen, die sie zuletzt geändert hat. Funktioniert auch mit Ordnern.
- **Sitzungen** – jede Sitzung, jeder Tool-Aufruf, nach Projekt gruppiert, mit dem
  Branch und dem Arbeitsverzeichnis, in dem der Agent lief.
- **CI-Gate** – `trailwarden scan --since 1d --fail-on critical` beendet sich mit 1, wenn ein
  Befund auf oder über der Schwelle im Zeitfenster liegt.
- **Audit-Export** – `trailwarden export --md` erzeugt ein lesbares, geschwärztes
  Protokoll für einen Zeitraum (API-Schlüssel, Tokens, private Schlüssel und lange Base64-Blöcke
  werden maskiert; Pfade im Home-Verzeichnis werden zu `~` gekürzt).
- **Einblicke** – Agentenarbeit eines Zeitraums (7, 30, 90 Tage oder Alle) auf einer Seite: Befehle, Änderungen, geänderte Dateien, wer die Arbeit gemacht hat, die am häufigsten geänderten Dateien und die Befunde, die einen Blick wert sind; „Zusammenfassung kopieren“ liefert nur Zahlen und Regelnamen, sicher zum Einfügen. Dazu ein nach Agent gestapeltes Token-Diagramm, eine Aufschlüsselung pro Agent nach Modell und ein Kosten-„API-Gegenwert“ pro Sitzung und Projekt. Das ist eine Schätzung, keine Rechnung: Im Abo kosten dieselben Tokens etwas anderes. Die Preise sind eingebaut, lassen sich per Hand aktualisieren, und ein Preis, den du einträgst (oder als kostenlos markierst), hat immer Vorrang. Auch das Kontingent stammt aus den Transkripten und ist als geschätzt gekennzeichnet: Füllstand und Zurücksetzzeit des Codex-Limits sowie „Nutzungslimit erreicht“-Fälle von Claude Code. Gibt es nichts zu zeigen, bleibt es ausgeblendet.
- **Auf einen Blick** – Einblicke zeigt drei Diagramme (Tokens pro Agent, Kosten zu API-Preisen, Regeltreffer) mit der Summe in der Mitte und dem Betrag beim Darüberfahren, dazu die täglichen Tokens pro Agent beim Darüberfahren; lange Listen sind hinter „Alle anzeigen (N)“ eingeklappt, und die Kacheln für kritisch und Warnung öffnen den Eingang, danach gefiltert.
- **Fortsetzen** – der genaue Befehl, um eine Sitzung weiterzuführen (`claude --resume`,
  `codex resume`, `gemini --resume`, `opencode --session`, `hermes --resume`),
  in Anführungszeichen gesetzt und fertig zum Kopieren.
- **MCP-Server** – `trailwarden-mcp` spricht JSON-RPC über stdio, damit andere Agenten
  dieselben Fragen stellen können (`search_events`, `list_sessions`, `get_event`,
  `file_history`, `audit_summary`, `search_sessions`, `session_summary`). Mit `file_history` kann ein Agent prüfen, wer sonst
  an einer Datei arbeitet, bevor er sie bearbeitet. `search_sessions` gibt dem fragenden Agenten kurze, geschwärzte Passagen deiner Nachrichten zurück. Einstellungen › Für deine Agenten zeigt die Zeile, mit der du den Server zu Claude Code, Codex oder Cursor hinzufügst, mit Kopieren; Trailwarden ändert deren Dateien nie.
- **Für den Alltag** – Start bei der Anmeldung (ein Fehlschlag wird angezeigt, nicht verschwiegen), Textgröße Standard, Groß oder Größer und standardmäßig schlichte Zeilen: Mit „Technische Details anzeigen“ erscheinen Regel-IDs, rohe Tool-Namen und rohe Fehlertexte. VoiceOver liest jede Zeile als einen Satz, und die Liste in „Sitzungen“ lässt sich mit ↑/↓, ⏎, Esc und ⌘C bedienen.

Der neuere „Code Mode“ von Codex verpackt jeden Aufruf in ein kleines JavaScript-Programm;
Trailwarden liest die Shell-Befehle und gepatchten Dateien daraus, sodass
„Sitzungen“ `git push --force` zeigt und nicht `text(await tools.exec_command({cmd:…`.
Codex komprimiert ältere Sitzungen zu `.jsonl.zst`; Trailwarden liest auch diese,
mit dem offiziellen Zstandard-Decoder, der eingebaut ist (keine zusätzliche Installation), sodass Monate
an Codex-Verlauf in „Sitzungen“ nicht fehlen.

Agenten, die ihren Verlauf in SQLite speichern (Hermes: `~/.hermes/state.db`, opencode:
`~/.local/share/opencode/opencode.db`), werden ab der zuletzt
gelesenen Stelle weitergelesen, sodass ein Scan nur parst, was neu ist. Gelesen werden nur die Verlaufstabellen;
die Tabelle `credential` von opencode wird nie geöffnet.

Cursor legt seine Agent-Chats in der Zustandsdatenbank des Editors ab
(`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`).
Trailwarden liest darin nur die Chat- und Schritt-Datensätze (`composerData:*`,
`bubbleId:*`) – nie die Editor-Einstellungen oder Anmeldedaten, die daneben liegen.
Der Agent von GitHub Copilot (die Copilot CLI und die Copilot-App) schreibt pro
Sitzung ein Log unter `~/.copilot/session-state/<id>/events.jsonl`; dieses Log wird
wie jedes Transkript gelesen. Copilot Chat in VS Code wird noch nicht gelesen.

Trailwarden ist ein **rein lesender Beobachter**: Es startet keine Agenten, fängt sie nicht
ab und verändert ihre Dateien nicht. Es liest `~/.claude`, `~/.codex`, `~/.gemini`,
`~/.copilot` und die oben genannten Datenbanken so, wie du es auch tun würdest, und führt seinen eigenen SQLite-Index unter
`~/Library/Application Support/Trailwarden/`.

## Installation

```bash
brew trust tnalbant/trailwarden   # once: recent Homebrew asks before using a third-party tap
brew tap tnalbant/trailwarden     # once
```

| Methode | Installiert |
|---|---|
| `brew install --cask trailwarden` | Menüleisten-App |
| `brew install trailwarden-cli` | CLI + MCP-Server |
| DMG von [Releases](https://github.com/tnalbant/trailwarden/releases) | Menüleisten-App |
| `npm install -g trailwarden-mcp` | MCP-Server |
| `git clone … && make install` | CLI + MCP-Server |

Siehe [docs/INSTALL.md](docs/INSTALL.md) (Englisch) für jede Methode, auch dafür, wie du
den MCP-Server in einen Client einbindest.

## Voraussetzungen

- macOS 14 (Sonoma) oder neuer
- Swift-6-Toolchain (Xcode 16+) beim Bauen aus dem Quellcode

## Kommandozeile

```bash
trailwarden scan                           # index new transcript lines, list findings
trailwarden watch                          # live: print each finding as it happens
trailwarden who Sources/App.swift          # which agent touched this file
trailwarden scan --since 1d --fail-on warn # CI gate: exit 1 on a warning or worse
trailwarden export --md --since 7d > audit.md
trailwarden rules test "git push --force origin main"
trailwarden rules apply                    # re-run the rules over the whole index
trailwarden scan --include-reviewed       # auch bereits geprüfte Funde auflisten
trailwarden doctor --share                 # Zahlen für einen Fehlerbericht: keine Pfade, Befehle oder Namen
trailwarden doctor --formats               # welche Satztypen deine Agenten schreiben
trailwarden doctor
```

Exit-Codes: `0` sauber, `1` Befunde auf oder über `--fail-on` (Standard `critical`),
`2` Aufruffehler.

## Ausprobieren ohne eigene Daten

```bash
swift build
python3 scripts/seed-demo.py /tmp/trailwarden-demo.sqlite   # 30 invented days, real rules

# after `xcodegen generate` + an xcodebuild, point the app at the demo index:
TRAILWARDEN_DB=/tmp/trailwarden-demo.sqlite \
  "$(xcodebuild -project Trailwarden.xcodeproj -scheme Trailwarden -configuration Debug \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {print $2; exit}')/Trailwarden.app/Contents/MacOS/Trailwarden"
```

Die CLI liest dieselbe Datei: `trailwarden who --db /tmp/trailwarden-demo.sqlite src/router.ts`.

`TRAILWARDEN_DB` richtet die App, die CLI und den MCP-Server auf einen anderen Index –
die Demo oder eine für einen Fehlerbericht angefertigte Kopie; auf der Kommandozeile hat `--db` Vorrang. Der Live-Wächter bleibt bei einem solchen Index aus (er würde deine
echten Transkripte hineinschreiben), es sei denn, `TRAILWARDEN_LIVE=1` ist gesetzt.

## Entwicklung

```bash
swift build          # TrailwardenCore, trailwarden (CLI), trailwarden-mcp
swift test
xcodegen generate    # produces Trailwarden.xcodeproj for the menu-bar app
open Trailwarden.xcodeproj
```

Das Xcode-Projekt wird generiert und nicht eingecheckt: `project.yml` ist die
maßgebliche Quelle. Installiere XcodeGen mit `brew install xcodegen`.

### Aufbau

```
Sources/TrailwardenCore   parsers, event model, rule engine, store, redaction
Sources/CZstd             vendored Zstandard decompressor (BSD-3-Clause, unmodified)
Sources/TrailwardenCLI    `trailwarden` command line tool
Sources/TrailwardenMCP    stdio MCP server
Sources/TrailwardenApp    SwiftUI menu-bar app (driven by project.yml)
Tests/                  synthetic fixtures only — real transcripts are never committed
```

## Datenschutz

Trailwarden ist für Leute gebaut, die nicht wollen, dass ihre Agent-Transkripte irgendwohin
hochgeladen werden. Daraus folgen zwei Regeln, die in der CI durchgesetzt werden:

1. Kein Netzwerkcode in `Sources/` außer der Update-Prüfung in
   `Sources/TrailwardenApp/Update/UpdateChecker.swift`, die läuft, wenn du darauf
   klickst, oder nach dem wöchentlichen/monatlichen Zeitplan, den du in den Einstellungen einschalten kannst (standardmäßig
   aus). Die CI erzwingt beide Hälften: Eine Netzwerk-API an anderer Stelle lässt den Build fehlschlagen,
   und wenn diese Datei ihre Existenzberechtigung verliert, ebenfalls. Der Live-Wächter nutzt
   FSEvents (Dateiänderungs-Benachrichtigungen vom Kernel) und lokale Benachrichtigungen;
   keines von beiden berührt das Netzwerk.
2. Kein echtes `.jsonl`-Transkript im Repository; Tests verwenden ausschließlich von Hand geschriebene
   synthetische Fixtures.

Die Index-Datenbank und jeder Export werden mit dem Modus `0600` geschrieben. Das Bedrohungsmodell
und der Meldeprozess stehen in [THREATMODEL.md](THREATMODEL.md) und
[SECURITY.md](SECURITY.md).

## Lizenz

Apache-2.0. Jede Quelldatei trägt einen SPDX-Header.

### Software von Drittanbietern

- [swift-argument-parser](https://github.com/apple/swift-argument-parser)
  (Apache-2.0), nur für die Kommandozeile.
- [Zstandard](https://github.com/facebook/zstd) v1.5.7, nur der Dekompressor,
  Copyright (c) Meta Platforms, Inc. and affiliates, verwendet unter der
  BSD-3-Clause-Lizenz. Der Lizenztext steht in
  [Sources/CZstd/LICENSE](Sources/CZstd/LICENSE) und liegt in der App als
  `Acknowledgements.txt` bei.
