// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

extension RuleRecovery {
    static let german: [RecoveryStepID: String] = [
        .gitStatus: "Sieh nach, welche Dateien im Projekt sich geändert haben.",
        .gitRestore: "Setze eine Datei auf ihren letzten Commit zurück. Nicht committete Änderungen daran gehen verloren.",
        .gitReflog: "Liste die letzten Branch-Stände auf; ein scheinbar verlorener Commit findet sich hier meist.",
        .snapshots: "Liste die Time-Machine-Schnappschüsse dieses Macs auf und stelle dann in Time Machine wieder her.",
        .backup: "Prüfe, dass ein aktuelles Backup existiert, bevor du etwas anderes änderst.",
        .launchBootout: "Stoppe und entlade das Hintergrundobjekt. Lösche danach die Plist-Datei, wenn du sie nicht kennst.",
        .launchDaemon: "Für einen System-Daemon sind Administratorrechte nötig (der Befehl nutzt sudo). Entlade ihn und lösche die Plist-Datei, wenn du sie nicht kennst.",
        .launchInspect: "Lies, was das Hintergrundobjekt startet.",
        .rotateKey: "Behandle den Schlüssel oder das Passwort als offengelegt: erstelle ein neues und widerrufe das alte. "
            + "Nutze es nicht weiter.",
        .providerDashboard: "Öffne das Dashboard des Anbieters und suche nach Aktivität, die du nicht gestartet hast.",
        .moveSecret: "Entferne das Geheimnis aus der Einstellungsdatei und gib es dem Agenten als Umgebungsvariable.",
        .reviewRan: "Lies den Befehl oder die Aktion in diesem Fenster ganz. Wolltest du das nicht, beende die Sitzung.",
        .checkDenyList: "Öffne die Berechtigungseinstellungen des Agenten und prüfe, ob die Sperrliste den passenden "
            + "Eintrag hat. Unter {insights} findest du einen vorgeschlagenen Sperrblock zum Kopieren.",
        .shellFile: "Lies die Startdatei und entferne jede Zeile, die du nicht geschrieben hast.",
        .stopRemote: "Liste auf, was auf Verbindungen wartet, und beende alles, was du nicht kennst.",
        .undoPermissions: "Prüfe die aktuellen Berechtigungen und setze sie auf den früheren Stand zurück.",
        .securityStatus: "Prüfe den Zustand des macOS-Schutzes und schalte ihn in den Systemeinstellungen wieder ein.",
        .ciReview: "Lies die letzten Änderungen an der Pipeline-Datei, bevor sie das nächste Mal läuft.",
        .noticeTeam: "Sag denen Bescheid, die das Projekt oder Paket teilen, damit niemand auf der Änderung aufbaut.",
        .cloudCheck: "Öffne die Cloud-Konsole, prüfe was entfernt wurde, und stelle es aus Backup oder Snapshot wieder her.",
        .dbRestore: "Stoppe alles, was in die Datenbank schreibt, und stelle die Daten dann aus einem Backup wieder her.",
        .removeInstalled: "Prüfe, was installiert wurde (brew list, npm ls -g). Wenn du es nicht wolltest, entferne es und die Dateien, die es hinterlassen hat."
    ]
}
