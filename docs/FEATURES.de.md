<!-- SPDX-License-Identifier: Apache-2.0 -->
# Was Trailwarden kann

Die vollständige Liste. Die [README](../README.de.md) zeigt die, die dir am ersten Tag begegnen; alles andere steht hier, in denselben Worten, mit einer Notiz am Ende dazu, wie die Historie jedes Agenten gelesen wird.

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
- **38 Risikoregeln** – zerstörerische Löschbefehle, `curl … | sh`, Zugriffe auf Geheimnisse und den Schlüsselbund,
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
- **Verbleibendes Kontingent, wenn du fragst** – sichere in den Einstellungen einen API-Schlüssel, und „Jetzt abfragen“ in Einblicke zeigt, was bei opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita oder Synthetic übrig ist: den verbrauchten Anteil jedes Fensters mit seiner Rücksetzung oder das Guthaben und, aus den letzten Abfragen, wie lange es ungefähr reicht. Eine Anfrage pro Klick direkt an den Dienst; der Schlüssel bleibt im macOS-Schlüsselbund. OpenAI, Anthropic und Google fehlen: Sie zeigen ein Guthaben nur dem Admin-Schlüssel einer Organisation oder gar nicht.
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
