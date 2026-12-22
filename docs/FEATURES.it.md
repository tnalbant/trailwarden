<!-- SPDX-License-Identifier: Apache-2.0 -->
# Cosa fa Trailwarden

La lista completa. La [README](../README.it.md) mostra quelli che incontri il primo giorno; tutto il resto è qui, con le stesse parole, e in fondo una nota su come viene letta la cronologia di ogni agente.

- **Posta in arrivo** — i rilevamenti che non hai ancora visto, i peggiori per primi. Segnali come Verificato, Previsto in questo progetto o Falso allarme; il badge nella barra dei menu conta solo i critici non verificati.
- **Permessi** — di' che un comando, una regola in un progetto, un modello o una regola ovunque va bene, per un giorno, 30 giorni o per sempre. Una corrispondenza permessa non notifica mai e resta fuori dalla posta. La scheda Regole li elenca.
- **Titoli** — le sessioni prendono il nome da ciò di cui parlano e la barra laterale le raggruppa in Oggi, Ieri, Questa settimana, Meno recenti. Se il file di origine sparisce, la sessione resta, con l'etichetta "Origine eliminata — conservata in Trailwarden".
- **Archivio (disattivato di default)** — una copia compressa delle trascrizioni di Claude Code, Codex, Gemini CLI e Copilot, così la pulizia dell'agente non le cancella. Privato (0600/0700), solo in aggiunta, in `~/Library/Application Support/Trailwarden/Archive/`.
- **Conservazione** — il registro è conservato per sempre di default; nelle Impostazioni puoi scegliere 1 anno o 90 giorni.
- **Ricerca** — ⌘K da qualsiasi scheda trova un messaggio in tutte le sessioni e mostra il passaggio con le tue parole evidenziate. Filtri: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) e «frasi tra virgolette». Copia comando copia il comando che riprende la sessione; Apri salta alla sessione.
- **Turni** — una sessione si legge come «Tu: …», le azioni che sono seguite (modifiche, comandi, avvisi) e «Agente: …». Espandi un turno per vedere le sue azioni; il flusso grezzo è a un tocco.
- **Modifiche** — ogni modifica è conservata come diff mascherato (al massimo 16 KB), con la richiesta che l'ha provocata; una sessione elenca i file che ha cambiato.
- **Fatto fuori dal progetto** — LaunchAgents, crontab, file di avvio della shell, `~/.ssh`, `~/.aws`, impostazioni degli agenti, installazioni globali ed eliminazioni fuori dal progetto, nella sessione e in Analisi. Mai una notifica.
- **La tua protezione ha funzionato?** — Trailwarden legge le liste di blocco che hai impostato (Claude Code `permissions.deny`, esclusioni di strumenti di Gemini CLI) e tiene un'istantanea mascherata di cosa era in vigore e quando. Se un agente ha eseguito qualcosa che la tua lista avrebbe dovuto fermare, "La tua protezione non ha funzionato" (R30) è critica e notifica di default; un'eccezione la silenzia, e "Puoi far bloccare questi a Claude Code" offre voci di blocco come testo da copiare, ciascuna con una casella; i comandi di uso quotidiano non vengono mai suggeriti. Le protezioni sono solo lette, mai scritte. Codex non ha una lista di blocco, quindi non ha R30.
- **Modalità di sessione** — un badge mostra se una sessione è stata eseguita Senza supervisione, in una Sandbox o in Auto (la modalità abituale non ne mostra); Analisi indica la quota di sessioni con modalità nota eseguite senza supervisione.
- **Avvisi in parole semplici** — ogni avviso dice cosa è successo («Un programma è stato installato e aperto») e appartiene a uno di sei tipi: cancellazione, password e chiavi, installare ed eseguire programmi, impostazioni e sicurezza del Mac, controllo degli agenti, modifiche online. La posta in arrivo si filtra per tipo; Copia mette l'avviso e la sua spiegazione negli appunti, pronto per chiedere a un assistente IA cosa significa.
- **E ora?** — ogni rilevamento ha passi semplici per rimediare, alcuni con un comando da copiare. Trailwarden non li esegue mai.
- **Sequenze** — un segreto letto e poi inviato a un host non locale, una raffica di eliminazioni, spostamenti ripetuti nello stesso posto: avvisi dentro una sessione, mai una notifica.
- **Sessione conclusa (disattivato di default)** — Impostazioni › Guardia live › "Avvisami quando finisce una sessione lunga": una nota quando una sessione senza supervisione di almeno 30 minuti e 50 azioni resta ferma per 10 minuti, con comandi, file modificati, avvisi e un costo stimato.
- **Un tema macOS** — Impostazioni › Aspetto › Tema: Carta (predefinito) o macOS, che segue il tuo colore d'accento e "Aumenta contrasto".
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
- **Agent blame**: `trailwarden who src/App.swift` elenca ogni agente che ha
  modificato, letto o eseguito un comando su un file, dal più recente, con il comando per
  riprendere la sessione che l'ha modificato per ultima. Funziona anche sulle cartelle.
- **Sessioni**: ogni sessione, ogni chiamata a uno strumento, raggruppate per progetto, con il
  branch e la directory di lavoro in cui girava l'agente.
- **CI gate**: `trailwarden scan --since 1d --fail-on critical` termina con codice 1 quando una
  segnalazione pari o superiore alla soglia rientra nell'intervallo.
- **Esportazione del registro**: `trailwarden export --md` produce un resoconto leggibile e mascherato
  per un intervallo di date (chiavi API, token, chiavi private e lunghi blob base64
  vengono mascherati; i percorsi della home sono abbreviati in `~`).
- **Analisi**: il lavoro degli agenti in un periodo (7, 30, 90 giorni o Tutto) in una pagina: comandi, modifiche, file modificati, chi ha fatto il lavoro, i file più modificati e le segnalazioni che vale la pena guardare; «Copia riepilogo» ti dà solo conteggi e nomi delle regole, sicuri da incollare. Poi un grafico dei token impilato per agente, una ripartizione per agente e modello e un costo «equivalente API» per sessione e per progetto. È una stima, non una fattura: con un abbonamento gli stessi token costano altro. I prezzi sono inclusi, si aggiornano a mano e il prezzo che inserisci tu (o segni come gratuito) ha sempre la precedenza. Anche la quota arriva dalle trascrizioni ed è indicata come stimata: riempimento del limite di Codex e orario di reset, ed episodi di «limite di utilizzo raggiunto» di Claude Code. Se non c'è nulla da mostrare, resta nascosta.
- **Quanto ti resta, se lo chiedi**: salva una chiave API nelle Impostazioni e «Chiedi ora», in Analisi, mostra che cosa resta su opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita o Synthetic: la parte usata di ogni finestra e quando si azzera, oppure il saldo e, dalle ultime letture, quanto durerà all'incirca. Una richiesta per clic al servizio stesso; la chiave resta nel portachiavi di macOS. OpenAI, Anthropic e Google non ci sono: mostrano un saldo solo alla chiave di amministrazione di un'organizzazione, o per niente.
- **A colpo d'occhio**: Analisi mostra tre grafici (Token per agente, Costo ai prezzi API, Regole attivate), con il totale al centro e l'importo al passaggio del mouse, i token giornalieri per agente sempre al passaggio, le liste lunghe ripiegate dietro «Mostra tutto (N)», e i riquadri critici e avvisi aprono la posta filtrata su di essi.
- **Riprendi**: il comando esatto per continuare da una sessione (`claude --resume`,
  `codex resume`, `gemini --resume`, `opencode --session`, `hermes --resume`),
  tra virgolette e pronto da copiare.
- **Server MCP**: `trailwarden-mcp` parla JSON-RPC su stdio, così altri agenti
  possono porre le stesse domande (`search_events`, `list_sessions`, `get_event`,
  `file_history`, `audit_summary`, `search_sessions`, `session_summary`). `file_history` permette a un agente di controllare chi altro
  sta lavorando su un file prima di modificarlo. `search_sessions` restituisce all'agente che chiede brevi passaggi mascherati dei tuoi messaggi. Impostazioni › Per i tuoi agenti mostra la riga per collegare il server a Claude Code, Codex o Cursor, con Copia; Trailwarden non modifica mai i loro file.
- **Pensato per l'uso quotidiano**: avvio al login (se fallisce, lo mostra), dimensione del testo Standard, Grande o Più grande e righe semplici per impostazione predefinita: attiva «Mostra dettagli tecnici» per vedere gli id delle regole, i nomi grezzi degli strumenti e gli errori grezzi. VoiceOver legge ogni riga come una frase e l'elenco di Sessioni si usa con ↑/↓, ⏎, Esc e ⌘C.

La nuova «code mode» di Codex racchiude ogni chiamata in un piccolo programma JavaScript;
Trailwarden ne estrae i comandi shell e i file modificati, così
Sessioni mostra `git push --force`, non `text(await tools.exec_command({cmd:…`.
Codex comprime le sessioni più vecchie in `.jsonl.zst`; Trailwarden legge anche quelle,
con il decodificatore Zstandard ufficiale integrato (nessuna installazione aggiuntiva), così mesi di
cronologia di Codex non mancano in Sessioni.

Gli agenti che conservano la storia in SQLite (Hermes: `~/.hermes/state.db`, opencode:
`~/.local/share/opencode/opencode.db`) vengono letti
riprendendo da dove si era fermata la lettura precedente, quindi una scansione analizza solo ciò che è nuovo. Vengono lette solo le tabelle della cronologia;
la tabella `credential` di opencode non viene mai aperta.

Cursor conserva le chat dei suoi agenti nel database di stato dell'editor
(`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`).
Trailwarden ne legge solo i record delle chat e dei passaggi (`composerData:*`,
`bubbleId:*`), mai le impostazioni dell'editor né i dati di accesso conservati accanto.
L'agente di GitHub Copilot (la CLI di Copilot e l'app Copilot) scrive un log per
sessione in `~/.copilot/session-state/<id>/events.jsonl`; quel log viene letto
come qualsiasi trascrizione. Copilot Chat dentro VS Code non è ancora letto.

È un **osservatore di sola lettura**: Trailwarden non esegue gli agenti, non li intercetta
e non modifica i loro file. Legge `~/.claude`, `~/.codex`, `~/.gemini`,
`~/.copilot` e i database indicati sopra come faresti tu, e tiene il proprio indice SQLite in
`~/Library/Application Support/Trailwarden/`.
