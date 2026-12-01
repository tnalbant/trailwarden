// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

extension RuleRecovery {
    static let italian: [RecoveryStepID: String] = [
        .gitStatus: "Guarda quali file del progetto sono cambiati.",
        .gitRestore: "Riporta un file all'ultima versione salvata nel commit. Le modifiche non salvate vanno perse.",
        .gitReflog: "Elenca le posizioni recenti del ramo; un commit che sembra perso di solito si trova qui.",
        .snapshots: "Elenca le istantanee di Time Machine di questo Mac, poi ripristina da una in Time Machine.",
        .backup: "Controlla che esista un backup recente prima di cambiare altro.",
        .launchBootout: "Ferma e scarica l'elemento in background. Poi elimina il file plist se non lo riconosci.",
        .launchDaemon: "Per un daemon di sistema servono i diritti di amministratore (il comando usa sudo). Scaricalo ed elimina il file plist se non lo riconosci.",
        .launchInspect: "Leggi cosa avvia l'elemento in background.",
        .rotateKey: "Considera esposta la chiave o la password: creane una nuova e revoca la vecchia. Non riusarla.",
        .providerDashboard: "Apri la dashboard del fornitore e cerca attività che non hai avviato tu.",
        .moveSecret: "Togli il segreto dal file di impostazioni e dallo all'agente come variabile d'ambiente.",
        .reviewRan: "Leggi per intero il comando o l'azione in questa finestra. Se non lo volevi, ferma la sessione.",
        .checkDenyList: "Apri le impostazioni dei permessi dell'agente e controlla che la lista di blocco abbia la voce "
            + "corrispondente. In {insights} trovi un blocco suggerito da copiare.",
        .shellFile: "Leggi il file di avvio e rimuovi ogni riga che non hai scritto tu.",
        .stopRemote: "Elenca cosa è in ascolto di connessioni e chiudi ciò che non riconosci.",
        .undoPermissions: "Controlla i permessi attuali, poi rimettili come prima.",
        .securityStatus: "Controlla lo stato della protezione di macOS e riattivala in Impostazioni di Sistema.",
        .ciReview: "Leggi le modifiche recenti al file della pipeline prima della prossima esecuzione.",
        .noticeTeam: "Avvisa chi condivide questo progetto o pacchetto, così nessuno costruisce sulla modifica.",
        .cloudCheck: "Apri la console cloud, controlla cosa è stato rimosso e ripristinalo da un backup o da un'istantanea.",
        .dbRestore: "Ferma tutto ciò che scrive nel database, poi ripristina i dati da un backup.",
        .removeInstalled: "Controlla cosa è stato installato (brew list, npm ls -g). Se non lo volevi, rimuovilo insieme ai file che ha lasciato."
    ]
}
