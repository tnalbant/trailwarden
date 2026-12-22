<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

[English](README.md) · [Türkçe](README.tr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · **Italiano** · [Français](README.fr.md)

**I tuoi agenti possono cancellare la loro cronologia. Trailwarden la conserva.**

**Il registro di controllo per i tuoi agenti di programmazione.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot e Hermes Agent scrivono già tutto quello che fanno sul tuo Mac. Trailwarden legge
quelle trascrizioni, ti avvisa nel momento in cui un agente esegue qualcosa di rischioso, mostra quale
agente ha toccato quale file e trasforma un mese di lavoro degli agenti in una pagina che puoi
leggere, oppure passare a qualcun altro, con i dati sensibili mascherati.

Niente di ciò che riguarda i tuoi agenti lascia il computer: nessun account, nessun server, nessuna telemetria. Va online solo per tre cose, tutte semplici letture che chiedi tu: il controllo degli aggiornamenti, il listino prezzi pubblico e, se salvi una chiave API di un servizio, ciò che ti resta della quota lì. Tutte e tre sono descritte in [Privacy](#privacy).

```bash
brew trust tnalbant/trailwarden    # once: Homebrew asks before a third-party tap
brew tap tnalbant/trailwarden      # once
brew install --cask trailwarden    # app nella barra dei menu
brew install trailwarden-cli       # CLI + server MCP
```

[DMG dalle Releases](https://github.com/tnalbant/trailwarden/releases/latest) · [tutti i metodi di installazione](docs/INSTALL.md) · [cosa lo distingue](#cosa-lo-distingue)

Uno sguardo di 101 secondi su cosa fa:

https://github.com/user-attachments/assets/ec0de5a4-0ab7-476f-8e58-2060e3848f21

> Stato: **v1.5.0** — vede cosa un agente ha installato e avviato da solo, e quando è andato avanti mentre nessuno guardava; avvisi in parole semplici, in sei tipi, da copiare per chiedere a un assistente; ricerca in ogni messaggio e ⌘K, turni, le tue protezioni verificate, Analisi con grafici, quota e costo, 36 regole.
> Interfaccia in inglese (US), turco, tedesco, spagnolo, italiano e francese.

![Analisi](docs/screenshots/report-light.png)

## Perché

Un agente che ha eseguito 400 comandi durante la notte lascia dietro di sé tre cose: file `.jsonl`
grezzi, una lunga chat e una vaga sensazione. Trailwarden risponde alle domande che
quella sensazione porta con sé:

| Domanda | Dove |
|---|---|
| Un agente ha appena fatto qualcosa che avrei fermato? | **Guardia live**: una notifica nel giro di pochi secondi |
| Quale agente ha modificato questo file, e quando? | `trailwarden who <file>` · pannello dei dettagli · MCP |
| Cosa hanno fatto i miei agenti questo mese? | **Analisi** |
| La CI può fallire quando un agente ha fatto qualcosa di rischioso? | `trailwarden scan --fail-on critical` |
| Cosa è stato eseguito esattamente, e come riprendo quella sessione? | **Sessioni** + comando per riprendere |


## Cosa fa

- **Guardia live**: FSEvents segnala a Trailwarden il momento in cui un agente aggiunge righe alla propria
  trascrizione; le nuove righe vengono analizzate, le regole girano e una segnalazione
  critica diventa una notifica di macOS. Cliccandola, Sessioni si apre su quell'evento.
  Niente polling, niente daemon e niente viene inviato altrove. Lo stesso flusso è disponibile nel
  terminale: `trailwarden watch`.
- **38 regole di rischio**: eliminazioni distruttive, `curl … | sh`, letture di segreti e del
  portachiavi, chiavi API incollate in un comando, `--dangerously-skip-permissions`,
  `git commit --no-verify`, persistenza tramite launchd/cron, modifiche ai file di avvio della shell e alle
  impostazioni degli agenti, modifiche ai workflow di CI, `DROP TABLE`, `terraform destroy`, cancellazione
  del disco, reverse shell, Gatekeeper/SIP disattivati, un agente che elimina le proprie
  trascrizioni, software installato per tutto il Mac e poi avviato, e un agente che è andato
  avanti dopo che la sua app gli ha detto di continuare mentre nessuno guardava.
  Ogni regola su un singolo comando è un dato in [`rules.json`](Sources/TrailwardenCore/Resources/rules.json)
  e ha una tabella di comandi che devono e che non devono corrispondere.
- **Posta in arrivo** — i rilevamenti che non hai ancora visto, i peggiori per primi. Segnali come Verificato, Previsto in questo progetto o Falso allarme; il badge nella barra dei menu conta solo i critici non verificati.
- **Agent blame**: `trailwarden who src/App.swift` elenca ogni agente che ha
  modificato, letto o eseguito un comando su un file, dal più recente, con il comando per
  riprendere la sessione che l'ha modificato per ultima. Funziona anche sulle cartelle.
- **Ricerca** — ⌘K da qualsiasi scheda trova un messaggio in tutte le sessioni e mostra il passaggio con le tue parole evidenziate. Filtri: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) e «frasi tra virgolette». Copia comando copia il comando che riprende la sessione; Apri salta alla sessione.
- **Analisi**: il lavoro degli agenti in un periodo (7, 30, 90 giorni o Tutto) in una pagina: comandi, modifiche, file modificati, chi ha fatto il lavoro, i file più modificati e le segnalazioni che vale la pena guardare; «Copia riepilogo» ti dà solo conteggi e nomi delle regole, sicuri da incollare. Poi un grafico dei token impilato per agente, una ripartizione per agente e modello e un costo «equivalente API» per sessione e per progetto. È una stima, non una fattura: con un abbonamento gli stessi token costano altro. I prezzi sono inclusi, si aggiornano a mano e il prezzo che inserisci tu (o segni come gratuito) ha sempre la precedenza. Anche la quota arriva dalle trascrizioni ed è indicata come stimata: riempimento del limite di Codex e orario di reset, ed episodi di «limite di utilizzo raggiunto» di Claude Code. Se non c'è nulla da mostrare, resta nascosta.
- **La tua protezione ha funzionato?** — Trailwarden legge le liste di blocco che hai impostato (Claude Code `permissions.deny`, esclusioni di strumenti di Gemini CLI) e tiene un'istantanea mascherata di cosa era in vigore e quando. Se un agente ha eseguito qualcosa che la tua lista avrebbe dovuto fermare, "La tua protezione non ha funzionato" (R30) è critica e notifica di default; un'eccezione la silenzia, e "Puoi far bloccare questi a Claude Code" offre voci di blocco come testo da copiare, ciascuna con una casella; i comandi di uso quotidiano non vengono mai suggeriti. Le protezioni sono solo lette, mai scritte. Codex non ha una lista di blocco, quindi non ha R30.
- **CI gate**: `trailwarden scan --since 1d --fail-on critical` termina con codice 1 quando una
  segnalazione pari o superiore alla soglia rientra nell'intervallo.
- **Esportazione del registro**: `trailwarden export --md` produce un resoconto leggibile e mascherato
  per un intervallo di date (chiavi API, token, chiavi private e lunghi blob base64
  vengono mascherati; i percorsi della home sono abbreviati in `~`).

È un **osservatore in sola lettura**: nessun hook, nessun proxy, nessuna intercettazione, e non modifica mai i file degli agenti.

Gli altri diciotto — permessi, titoli, archivio, conservazione, turni, modifiche, sequenze, modalità di sessione, ripresa, accessibilità, l'intera superficie MCP — sono in [`docs/FEATURES.it.md`](docs/FEATURES.it.md), insieme a come viene letta la cronologia di ogni agente.

## Cosa lo distingue

- **Open source, tutto** — Apache-2.0, intestazione SPDX in ogni file, e le regole sono dati che puoi leggere e cambiare.
- **Un osservatore in sola lettura** — legge le trascrizioni che gli agenti scrivono già. Nessun hook, nessun proxy, nessuna intercettazione.
- **Niente va online di nascosto, imposto in CI** — un'API di rete ovunque in `Sources/` fuori dai due file autorizzati fa fallire la build.
- **Controlla anche la tua protezione** — le tue liste di blocco vengono fotografate e R30 dice quando una di esse avrebbe dovuto fermare un comando.
- **Un registro da consegnare** — `trailwarden export --md`: mascherato, leggibile, per un intervallo di date.
- **Un'app, tre accessi** — app nella barra dei menu, CLI `trailwarden`, server `trailwarden-mcp`; sei lingue dell'interfaccia.

## Screenshot

Chiaro, in Sessioni, con i filtri e l'ispettore:

![Sessioni](docs/screenshots/timeline-light.png)

Scuro, in Analisi:

![Analisi](docs/screenshots/usage-dark.png)

Ogni screenshot è fatto su un database inventato (`scripts/seed-demo.py`),
quindi non compare nessun progetto reale.

Il primo cortometraggio, 21 secondi, di carta:

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Installazione

| Metodo | Installa |
|---|---|
| `brew install --cask trailwarden` | app nella barra dei menu |
| `brew install trailwarden-cli` | CLI + server MCP |
| DMG da [Releases](https://github.com/tnalbant/trailwarden/releases) | app nella barra dei menu |
| `npm install -g trailwarden-mcp` | server MCP |
| `git clone … && make install` | CLI + server MCP |

Vedi [docs/INSTALL.md](docs/INSTALL.md) (in inglese) per ogni metodo, incluso come collegare
il server MCP a un client.

## Requisiti

- macOS 14 (Sonoma) o successivo
- Toolchain Swift 6 (Xcode 16+) per compilare dai sorgenti

## Riga di comando

```bash
trailwarden scan                           # index new transcript lines, list findings
trailwarden watch                          # live: print each finding as it happens
trailwarden who Sources/App.swift          # which agent touched this file
trailwarden scan --since 1d --fail-on warn # CI gate: exit 1 on a warning or worse
trailwarden export --md --since 7d > audit.md
trailwarden rules test "git push --force origin main"
trailwarden rules apply                    # re-run the rules over the whole index
trailwarden scan --include-reviewed       # elenca anche i rilevamenti già verificati
trailwarden doctor --share                 # numeri per una segnalazione di bug: niente percorsi, comandi o nomi
trailwarden doctor --formats               # quali tipi di record scrivono i tuoi agenti
trailwarden doctor
```

Codici di uscita: `0` tutto a posto, `1` segnalazioni pari o superiori a `--fail-on` (predefinito `critical`),
`2` errore d'uso.

## Provalo senza i tuoi dati

```bash
swift build
python3 scripts/seed-demo.py /tmp/trailwarden-demo.sqlite   # 30 invented days, real rules

# after `xcodegen generate` + an xcodebuild, point the app at the demo index:
TRAILWARDEN_DB=/tmp/trailwarden-demo.sqlite \
  "$(xcodebuild -project Trailwarden.xcodeproj -scheme Trailwarden -configuration Debug \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {print $2; exit}')/Trailwarden.app/Contents/MacOS/Trailwarden"
```

La CLI legge lo stesso file: `trailwarden who --db /tmp/trailwarden-demo.sqlite src/router.ts`.

`TRAILWARDEN_DB` fa puntare l'app, la CLI e il server MCP a un altro indice: quello demo,
oppure una copia fatta per una segnalazione di bug; da riga di comando prevale `--db`. La guardia live resta disattivata con un indice del genere (ci scriverebbe dentro le
tue trascrizioni reali) a meno che non sia impostato `TRAILWARDEN_LIVE=1`.

## Sviluppo

```bash
swift build          # TrailwardenCore, trailwarden (CLI), trailwarden-mcp
swift test
xcodegen generate    # produces Trailwarden.xcodeproj for the menu-bar app
open Trailwarden.xcodeproj
```

Il progetto Xcode viene generato, non versionato: la fonte di verità è `project.yml`.
Installa XcodeGen con `brew install xcodegen`.

### Struttura

```
Sources/TrailwardenCore   parsers, event model, rule engine, store, redaction
Sources/CZstd             vendored Zstandard decompressor (BSD-3-Clause, unmodified)
Sources/TrailwardenCLI    `trailwarden` command line tool
Sources/TrailwardenMCP    stdio MCP server
Sources/TrailwardenApp    SwiftUI menu-bar app (driven by project.yml)
Tests/                  synthetic fixtures only — real transcripts are never committed
```

## Privacy

Trailwarden è pensato per chi non vuole che le trascrizioni dei propri agenti vengano caricate
da nessuna parte. Ne derivano due regole, applicate dalla CI:

1. Nessun codice di rete in `Sources/` tranne in due file. Il primo è la verifica degli aggiornamenti in
   `Sources/TrailwardenApp/Update/UpdateChecker.swift`, che gira quando premi il pulsante
   oppure con la cadenza settimanale/mensile che puoi attivare nelle Impostazioni (disattivata per
   impostazione predefinita). La CI controlla entrambe le metà: un'API di rete in qualsiasi altro punto fa fallire la build,
   e lo stesso vale se uno di quei file perde la sua ragione di esistere. «Aggiorna prezzi» è una GET
   del `prices.json` pubblico di questo repository, solo su clic.
   Il secondo file, `Sources/TrailwardenApp/Balance/BalanceClient.swift`, non fa nulla finché non salvi
   una chiave API in Impostazioni › Quota e saldo residui. «Chiedi ora» invia allora una GET con la chiave
   all'indirizzo di quel servizio, e niente sui tuoi agenti o sul tuo Mac. Non c'è alcuna pianificazione.
   La chiave resta nel portachiavi di macOS, solo su questo Mac. La guardia live usa
   FSEvents (notifiche di modifica dei file da parte del kernel) e notifiche locali;
   nessuna delle due tocca la rete.
2. Nessuna vera trascrizione `.jsonl` nel repository; i test usano solo fixture
   sintetiche scritte a mano.

Il database dell'indice e ogni esportazione vengono scritti con permessi `0600`. Il modello
di minaccia e la procedura di segnalazione si trovano in [THREATMODEL.md](THREATMODEL.md) e
[SECURITY.md](SECURITY.md).

## Licenza

Apache-2.0. Ogni file sorgente porta un'intestazione SPDX.

### Software di terze parti

- [swift-argument-parser](https://github.com/apple/swift-argument-parser)
  (Apache-2.0), solo per la riga di comando.
- [Zstandard](https://github.com/facebook/zstd) v1.5.7, solo il decompressore,
  Copyright (c) Meta Platforms, Inc. and affiliates, usato con licenza
  BSD-3-Clause. Il testo della licenza è in
  [Sources/CZstd/LICENSE](Sources/CZstd/LICENSE) e viene distribuito dentro l'app come
  `Acknowledgements.txt`.
