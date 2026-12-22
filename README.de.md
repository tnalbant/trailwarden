<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

[English](README.md) · [Türkçe](README.tr.md) · **Deutsch** · [Español](README.es.md) · [Italiano](README.it.md) · [Français](README.fr.md)

**Deine Agenten können ihren Verlauf löschen. Trailwarden bewahrt ihn auf.**

**Das Prüfprotokoll für deine Coding-Agenten.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot und Hermes Agent schreiben schon jetzt alles mit, was sie auf deinem Mac tun. Trailwarden liest
diese Transkripte, sagt dir in dem Moment Bescheid, in dem ein Agent etwas Riskantes ausführt, zeigt, welcher
Agent welche Datei angefasst hat, und macht aus einem Monat Agentenarbeit eine einzige Seite, die du
lesen kannst – oder geschwärzt an andere weitergeben.

Nichts über deine Agenten verlässt den Rechner: kein Konto, kein Server, keine Telemetrie. Online geht es nur für drei Dinge, jedes davon ein reiner Lesezugriff, den du veranlasst: die Update-Prüfung, die öffentliche Preisliste und – wenn du für einen Dienst einen API-Schlüssel gesichert hast – dein verbleibendes Kontingent dort. Alle drei sind in [Datenschutz](#datenschutz) beschrieben.

```bash
brew trust tnalbant/trailwarden    # once: Homebrew asks before a third-party tap
brew tap tnalbant/trailwarden      # once
brew install --cask trailwarden    # Menüleisten-App
brew install trailwarden-cli       # CLI + MCP-Server
```

[DMG aus den Releases](https://github.com/tnalbant/trailwarden/releases/latest) · [alle Installationswege](docs/INSTALL.md) · [was es unterscheidet](#was-es-unterscheidet)

Ein Blick von 101 Sekunden darauf, was es tut:

https://github.com/user-attachments/assets/ec0de5a4-0ab7-476f-8e58-2060e3848f21

> Status: **v1.5.0** – sieht, was ein Agent von sich aus installiert und gestartet hat und wann er weitermachte, während niemand zusah; Warnungen in klaren Worten, in sechs Arten, zum Kopieren für eine Frage an einen Assistenten; Suche über jede Nachricht und ⌘K, Gesprächsrunden, Prüfung deiner Schutzmaßnahmen, Einblicke mit Diagrammen, Kontingent und Kosten, 36 Regeln.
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


## Was es kann

- **Live-Wächter** – FSEvents meldet Trailwarden in dem Moment, in dem ein Agent an sein
  Transkript anhängt; die neuen Zeilen werden geparst, die Regeln laufen, und ein kritischer Befund
  wird zu einer macOS-Benachrichtigung. Ein Klick darauf öffnet „Sitzungen“ an diesem Ereignis.
  Kein Polling, kein Daemon, und nichts wird irgendwohin gesendet. Derselbe Strom ist im
  Terminal verfügbar: `trailwarden watch`.
- **38 Risikoregeln** – zerstörerische Löschbefehle, `curl … | sh`, Zugriffe auf Geheimnisse und den Schlüsselbund,
  in einen Befehl eingefügte API-Schlüssel, `--dangerously-skip-permissions`,
  `git commit --no-verify`, launchd-/cron-Persistenz, Änderungen an Shell-Startdateien und Agent-
  Einstellungen, Änderungen an CI-Workflows, `DROP TABLE`, `terraform destroy`, Datenträger-
  löschung, Reverse Shells, abgeschaltetes Gatekeeper/SIP, ein Agent, der seine
  eigenen Transkripte löscht, Software, die für den ganzen Mac installiert und dann gestartet wird,
  und ein Agent, der weitermacht, nachdem seine App ihm „weiter“ sagte, während niemand zusah.
  Jede Regel für einzelne Befehle ist Daten in [`rules.json`](Sources/TrailwardenCore/Resources/rules.json)
  und hat eine Tabelle mit Befehlen, die treffen müssen und nicht treffen dürfen.
- **Eingang** – Funde, die du noch nicht angesehen hast, die schlimmsten zuerst. Markiere einen als Geprüft, In diesem Projekt erwartet oder Fehlalarm; das Badge in der Menüleiste zählt nur ungeprüfte kritische Funde.
- **Agent-Blame** – `trailwarden who src/App.swift` listet jeden Agenten auf, der eine Datei
  geändert, gelesen oder einen Befehl auf ihr ausgeführt hat, neueste zuerst, mit dem Befehl, um
  die Sitzung fortzusetzen, die sie zuletzt geändert hat. Funktioniert auch mit Ordnern.
- **Suche** – ⌘K findet auf jedem Tab eine Nachricht in allen Sitzungen und zeigt die Passage mit hervorgehobenen Wörtern. Filter: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) und „Phrasen in Anführungszeichen“. Befehl kopieren kopiert den Befehl, mit dem du die Sitzung fortsetzt; Öffnen springt zur Sitzung.
- **Einblicke** – Agentenarbeit eines Zeitraums (7, 30, 90 Tage oder Alle) auf einer Seite: Befehle, Änderungen, geänderte Dateien, wer die Arbeit gemacht hat, die am häufigsten geänderten Dateien und die Befunde, die einen Blick wert sind; „Zusammenfassung kopieren“ liefert nur Zahlen und Regelnamen, sicher zum Einfügen. Dazu ein nach Agent gestapeltes Token-Diagramm, eine Aufschlüsselung pro Agent nach Modell und ein Kosten-„API-Gegenwert“ pro Sitzung und Projekt. Das ist eine Schätzung, keine Rechnung: Im Abo kosten dieselben Tokens etwas anderes. Die Preise sind eingebaut, lassen sich per Hand aktualisieren, und ein Preis, den du einträgst (oder als kostenlos markierst), hat immer Vorrang. Auch das Kontingent stammt aus den Transkripten und ist als geschätzt gekennzeichnet: Füllstand und Zurücksetzzeit des Codex-Limits sowie „Nutzungslimit erreicht“-Fälle von Claude Code. Gibt es nichts zu zeigen, bleibt es ausgeblendet.
- **Hat dein Schutz gegriffen?** – Trailwarden liest die Sperrlisten, die du gesetzt hast (Claude Code `permissions.deny`, Werkzeug-Ausschlüsse von Gemini CLI), und hält eine maskierte Momentaufnahme fest, was wann galt. Hat ein Agent etwas ausgeführt, das deine eigene Sperrliste hätte stoppen sollen, ist "Dein Schutz hat nicht gegriffen" (R30) kritisch und meldet sich standardmäßig; eine Ausnahme schaltet es stumm, und „Das kannst du Claude Code sperren lassen“ bietet Sperreinträge als Text zum Kopieren an, jeder mit einem Kontrollkästchen; alltägliche Befehle werden nie vorgeschlagen. Schutzmaßnahmen werden nur gelesen, nie geschrieben. Codex hat keine Sperrliste, also auch kein R30.
- **CI-Gate** – `trailwarden scan --since 1d --fail-on critical` beendet sich mit 1, wenn ein
  Befund auf oder über der Schwelle im Zeitfenster liegt.
- **Audit-Export** – `trailwarden export --md` erzeugt ein lesbares, geschwärztes
  Protokoll für einen Zeitraum (API-Schlüssel, Tokens, private Schlüssel und lange Base64-Blöcke
  werden maskiert; Pfade im Home-Verzeichnis werden zu `~` gekürzt).

Es ist ein **Nur-Lese-Beobachter**: keine Hooks, kein Proxy, kein Eingriff, und es ändert die Dateien der Agenten nie.

Die übrigen achtzehn – Freigaben, Titel, Archiv, Aufbewahrung, Runden, Änderungen, Abfolgen, Sitzungsmodi, Fortsetzen, Barrierefreiheit, der volle MCP-Umfang – stehen in [`docs/FEATURES.de.md`](docs/FEATURES.de.md), zusammen damit, wie die Historie jedes Agenten gelesen wird.

## Was es unterscheidet

- **Open Source, ganz** — Apache-2.0, eine SPDX-Kopfzeile in jeder Datei, und die Regeln sind Daten, die du lesen und ändern kannst.
- **Ein Nur-Lese-Beobachter** — es liest die Transkripte, die die Agenten ohnehin schreiben. Keine Hooks, kein Proxy, kein Eingriff.
- **Nichts geht heimlich online, in CI erzwungen** — eine Netzwerk-API irgendwo in `Sources/` außerhalb der zwei erlaubten Dateien lässt den Build scheitern.
- **Es prüft auch deinen Schutz** — deine Sperrlisten werden festgehalten, und R30 sagt, wann eine davon einen Befehl hätte stoppen müssen.
- **Ein Protokoll zum Weitergeben** — `trailwarden export --md`: geschwärzt, lesbar, für einen Zeitraum.
- **Eine App, drei Zugänge** — Menüleisten-App, `trailwarden` CLI, `trailwarden-mcp`-Server; sechs Sprachen in der Oberfläche.

## Screenshots

Hell, in „Sitzungen“, mit den Filtern und dem Inspektor:

![Sitzungen](docs/screenshots/timeline-light.png)

Dunkel, in „Einblicke“:

![Einblicke](docs/screenshots/usage-dark.png)

Jeder Screenshot entsteht auf einer erfundenen Datenbank (`scripts/seed-demo.py`),
sodass darin kein echtes Projekt zu sehen ist.

Der erste Kurzfilm, 21 Sekunden, aus Papier:

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Installation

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

1. Kein Netzwerkcode in `Sources/` außer in zwei Dateien. Die erste ist die Update-Prüfung in
   `Sources/TrailwardenApp/Update/UpdateChecker.swift`, die läuft, wenn du darauf
   klickst, oder nach dem wöchentlichen/monatlichen Zeitplan, den du in den Einstellungen einschalten kannst (standardmäßig
   aus). Die CI erzwingt beide Hälften: Eine Netzwerk-API an anderer Stelle lässt den Build fehlschlagen,
   und wenn eine der Dateien ihre Existenzberechtigung verliert, ebenfalls. „Preise aktualisieren“
   ist ein GET für die öffentliche `prices.json` in diesem Repository, nur auf Klick.
   Die zweite Datei, `Sources/TrailwardenApp/Balance/BalanceClient.swift`, tut nichts, bis du unter
   Einstellungen › Verbleibendes Kontingent einen API-Schlüssel sicherst. „Jetzt abfragen“ schickt dann
   ein GET mit dem Schlüssel an die Adresse dieses Dienstes und nichts über deine Agenten oder deinen Mac.
   Einen Zeitplan gibt es nicht. Der Schlüssel liegt im macOS-Schlüsselbund, nur auf diesem Mac. Der Live-Wächter nutzt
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
