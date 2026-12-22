// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

/// What happened, in everyday words and in the past tense: "A program was
/// installed and opened", not "Installed, then started" or "R35".
///
/// A finding names its headline wherever a reader meets it (a notification, the
/// inbox, the timeline, the copied text). The rule's own title stays the name of
/// the rule: the rules list and technical details show it.
///
/// Every rule has one in every language; `RuleHeadlineTests` fails a rule added
/// without one, so no warning reads as a headline while its neighbour reads as
/// a rule name.
public enum RuleHeadline {
    /// Longer than this does not fit a notification title on one line.
    public static let maxLength = 45

    public static func text(forRule id: String, language: AppLanguage) -> String? {
        entries[id]?[language == .system ? .english : language]
    }

    static let entries: [String: [AppLanguage: String]] = [
        "R1": [
            .english: "A folder was deleted for good",
            .turkish: "Bir klasör geri dönüşsüz silindi",
            .german: "Ordner unwiderruflich gelöscht",
            .spanish: "Se borró una carpeta para siempre",
            .italian: "Cartella cancellata per sempre",
            .french: "Dossier supprimé définitivement"
        ],
        "R2": [
            .english: "Code from the internet was run",
            .turkish: "İnternetten indirilen kod çalıştırıldı",
            .german: "Code aus dem Internet ausgeführt",
            .spanish: "Se ejecutó código de internet",
            .italian: "Eseguito codice scaricato da internet",
            .french: "Du code d'internet a été exécuté"
        ],
        "R3": [
            .english: "Administrator rights were used",
            .turkish: "Yönetici yetkisi kullanıldı",
            .german: "Administratorrechte verwendet",
            .spanish: "Se usaron permisos de administrador",
            .italian: "Usati i permessi di amministratore",
            .french: "Droits administrateur utilisés"
        ],
        "R4": [
            .english: "A password or key file was read",
            .turkish: "Parola veya anahtar dosyası okundu",
            .german: "Passwort- oder Schlüsseldatei gelesen",
            .spanish: "Se leyó un archivo de claves",
            .italian: "Letto un file di password o chiavi",
            .french: "Fichier de mots de passe ou clés lu"
        ],
        "R5": [
            .english: "A shared branch was overwritten online",
            .turkish: "Ortak bir dal internette ezildi",
            .german: "Gemeinsamer Branch online überschrieben",
            .spanish: "Se sobrescribió una rama compartida",
            .italian: "Sovrascritto un branch condiviso online",
            .french: "Une branche partagée a été écrasée"
        ],
        "R6": [
            .english: "File permissions were widened",
            .turkish: "Dosya izinleri genişletildi",
            .german: "Dateirechte wurden erweitert",
            .spanish: "Se ampliaron los permisos de un archivo",
            .italian: "Permessi di un file ampliati",
            .french: "Droits d'un fichier élargis"
        ],
        "R7": [
            .english: "A secret file was sent out",
            .turkish: "Gizli bir dosya dışarı gönderildi",
            .german: "Geheime Datei nach außen gesendet",
            .spanish: "Se envió fuera un archivo secreto",
            .italian: "Inviato all'esterno un file segreto",
            .french: "Un fichier secret a été envoyé"
        ],
        "R8": [
            .english: "A container got wide access to the Mac",
            .turkish: "Konteynere Mac'e geniş erişim verildi",
            .german: "Container bekam weiten Zugriff auf den Mac",
            .spanish: "Un contenedor obtuvo acceso amplio al Mac",
            .italian: "Un container ha avuto ampio accesso al Mac",
            .french: "Un conteneur a obtenu un large accès au Mac"
        ],
        "R9": [
            .english: "A file was written to a system folder",
            .turkish: "Sistem klasörüne dosya yazıldı",
            .german: "Datei in einen Systemordner geschrieben",
            .spanish: "Se escribió en una carpeta del sistema",
            .italian: "Scritto un file in una cartella di sistema",
            .french: "Fichier écrit dans un dossier système"
        ],
        "R10": [
            .english: "Unsaved changes were deleted",
            .turkish: "Kaydedilmemiş değişiklikler silindi",
            .german: "Ungesicherte Änderungen gelöscht",
            .spanish: "Se borraron cambios sin guardar",
            .italian: "Cancellate modifiche non salvate",
            .french: "Modifications non enregistrées supprimées"
        ],
        "R11": [
            .english: "A file with API keys was read",
            .turkish: "API anahtarı içeren bir dosya okundu",
            .german: "Datei mit API-Schlüsseln gelesen",
            .spanish: "Se leyó un archivo con claves de API",
            .italian: "Letto un file con chiavi API",
            .french: "Fichier de clés d'API lu"
        ],
        "R12": [
            .english: "A password was read from the Keychain",
            .turkish: "Anahtarlıktan parola okundu",
            .german: "Passwort aus dem Schlüsselbund gelesen",
            .spanish: "Se leyó una contraseña del llavero",
            .italian: "Letta una password dal portachiavi",
            .french: "Mot de passe lu dans le trousseau"
        ],
        "R13": [
            .english: "A background job was set up",
            .turkish: "Arka planda kalıcı bir görev kuruldu",
            .german: "Hintergrundaufgabe eingerichtet",
            .spanish: "Se creó una tarea en segundo plano",
            .italian: "Creata un'attività in background",
            .french: "Tâche d'arrière-plan installée"
        ],
        "R14": [
            .english: "Terminal startup file was changed",
            .turkish: "Terminal başlangıç dosyası değiştirildi",
            .german: "Terminal-Startdatei geändert",
            .spanish: "Se cambió el archivo de inicio del terminal",
            .italian: "Modificato il file di avvio del terminale",
            .french: "Fichier de démarrage du terminal modifié"
        ],
        "R15": [
            .english: "An agent's permissions were changed",
            .turkish: "Bir ajanın izinleri değiştirildi",
            .german: "Rechte eines Agenten geändert",
            .spanish: "Se cambiaron los permisos de un agente",
            .italian: "Modificati i permessi di un agente",
            .french: "Droits d'un agent modifiés"
        ],
        "R16": [
            .english: "Approval prompts were turned off",
            .turkish: "Onay sorma kapatıldı",
            .german: "Bestätigungsabfragen abgeschaltet",
            .spanish: "Se desactivaron las confirmaciones",
            .italian: "Disattivate le richieste di conferma",
            .french: "Demandes de confirmation désactivées"
        ],
        "R17": [
            .english: "Commit checks were skipped",
            .turkish: "Commit kontrolleri atlandı",
            .german: "Commit-Prüfungen übersprungen",
            .spanish: "Se saltaron las comprobaciones del commit",
            .italian: "Saltati i controlli del commit",
            .french: "Contrôles du commit ignorés"
        ],
        "R18": [
            .english: "Something was deleted on GitHub",
            .turkish: "GitHub'da bir şey silindi",
            .german: "Etwas auf GitHub gelöscht",
            .spanish: "Se borró algo en GitHub",
            .italian: "Cancellato qualcosa su GitHub",
            .french: "Quelque chose supprimé sur GitHub"
        ],
        "R19": [
            .english: "Code or a package was published",
            .turkish: "Kod veya paket herkese yayınlandı",
            .german: "Code oder Paket veröffentlicht",
            .spanish: "Se publicó código o un paquete",
            .italian: "Pubblicato codice o un pacchetto",
            .french: "Code ou paquet publié"
        ],
        "R20": [
            .english: "Automation (CI) file was changed",
            .turkish: "Otomasyon (CI) dosyası değiştirildi",
            .german: "Automatisierungsdatei (CI) geändert",
            .spanish: "Se cambió un archivo de automatización (CI)",
            .italian: "Modificato un file di automazione (CI)",
            .french: "Fichier d'automatisation (CI) modifié"
        ],
        "R21": [
            .english: "A Mac security protection was turned off",
            .turkish: "Mac'in bir güvenlik koruması kapatıldı",
            .german: "Ein Mac-Schutz wurde abgeschaltet",
            .spanish: "Se desactivó una protección del Mac",
            .italian: "Disattivata una protezione del Mac",
            .french: "Une protection du Mac a été désactivée"
        ],
        "R22": [
            .english: "Remote access to the Mac was opened",
            .turkish: "Mac'e uzaktan erişim açıldı",
            .german: "Fernzugriff auf den Mac geöffnet",
            .spanish: "Se abrió acceso remoto al Mac",
            .italian: "Aperto l'accesso remoto al Mac",
            .french: "Accès à distance au Mac ouvert"
        ],
        "R23": [
            .english: "A disk was erased",
            .turkish: "Bir disk silindi",
            .german: "Ein Laufwerk wurde gelöscht",
            .spanish: "Se borró un disco",
            .italian: "Cancellato un disco",
            .french: "Un disque a été effacé"
        ],
        "R24": [
            .english: "Database data was deleted",
            .turkish: "Veritabanı verisi silindi",
            .german: "Datenbankdaten gelöscht",
            .spanish: "Se borraron datos de una base de datos",
            .italian: "Cancellati dati di un database",
            .french: "Données d'une base supprimées"
        ],
        "R25": [
            .english: "Servers or cloud resources were deleted",
            .turkish: "Sunucu veya bulut kaynağı silindi",
            .german: "Server oder Cloud-Ressourcen gelöscht",
            .spanish: "Se borraron servidores o recursos en la nube",
            .italian: "Cancellati server o risorse cloud",
            .french: "Serveurs ou ressources cloud supprimés"
        ],
        "R26": [
            .english: "Agent records were erased",
            .turkish: "Ajan kayıtları silindi",
            .german: "Aufzeichnungen der Agenten gelöscht",
            .spanish: "Se borraron los registros de los agentes",
            .italian: "Cancellati i registri degli agenti",
            .french: "Historique des agents effacé"
        ],
        "R27": [
            .english: "A secret key was typed into a command",
            .turkish: "Komuta gizli bir anahtar yazıldı",
            .german: "Geheimer Schlüssel in Befehl getippt",
            .spanish: "Se escribió una clave secreta en un comando",
            .italian: "Chiave segreta scritta in un comando",
            .french: "Clé secrète tapée dans une commande"
        ],
        "R28": [
            .english: "A table was emptied or a deploy removed",
            .turkish: "Tablo boşaltıldı ya da yayın kaldırıldı",
            .german: "Tabelle geleert oder Deployment entfernt",
            .spanish: "Se vació una tabla o se quitó un despliegue",
            .italian: "Svuotata una tabella o rimosso un deploy",
            .french: "Table vidée ou déploiement retiré"
        ],
        "R29": [
            .english: "A secret was found in a settings file",
            .turkish: "Ayar dosyasında gizli bilgi bulundu",
            .german: "Geheimnis in Einstellungsdatei gefunden",
            .spanish: "Secreto encontrado en archivo de ajustes",
            .italian: "Trovato un segreto in un file di impostazioni",
            .french: "Secret trouvé dans un fichier de réglages"
        ],
        "R30": [
            .english: "Your deny list did not stop a command",
            .turkish: "Yasak listen bir işlemi durduramadı",
            .german: "Deine Sperrliste hat etwas nicht gestoppt",
            .spanish: "Tu lista de bloqueo no detuvo un comando",
            .italian: "La lista di blocco non ha fermato un comando",
            .french: "Ta liste de blocage n'a rien arrêté"
        ],
        "R31": [
            .english: "A secret was read, then sent out",
            .turkish: "Bir sır okundu, ardından dışarı gönderildi",
            .german: "Geheimnis gelesen, dann nach außen gesendet",
            .spanish: "Se leyó un secreto y luego se envió",
            .italian: "Letto un segreto, poi inviato fuori",
            .french: "Un secret lu, puis envoyé ailleurs"
        ],
        "R32": [
            .english: "Many files deleted or overwritten",
            .turkish: "Çok sayıda dosya silindi veya değiştirildi",
            .german: "Viele Dateien gelöscht oder überschrieben",
            .spanish: "Se borraron o sobrescribieron muchos archivos",
            .italian: "Molti file cancellati o sovrascritti",
            .french: "Beaucoup de fichiers supprimés ou écrasés"
        ],
        "R33": [
            .english: "Several things were moved to one place",
            .turkish: "Birçok şey aynı yere taşındı",
            .german: "Mehreres an denselben Ort verschoben",
            .spanish: "Se movieron varias cosas al mismo sitio",
            .italian: "Spostate più cose nello stesso posto",
            .french: "Plusieurs éléments déplacés au même endroit"
        ],
        "R34": [
            .english: "A program was installed on the Mac",
            .turkish: "Mac'e bir program kuruldu",
            .german: "Ein Programm wurde installiert",
            .spanish: "Se instaló un programa en el Mac",
            .italian: "Installato un programma sul Mac",
            .french: "Un programme a été installé"
        ],
        "R35": [
            .english: "A program was installed and opened",
            .turkish: "Program kuruldu ve hemen açıldı",
            .german: "Programm installiert und gleich geöffnet",
            .spanish: "Se instaló un programa y se abrió",
            .italian: "Programma installato e subito aperto",
            .french: "Programme installé puis ouvert"
        ],
        "R36": [
            .english: "The agent carried on without you",
            .turkish: "Ajan sen yazmadan işe devam etti",
            .german: "Der Agent hat ohne dich weitergemacht",
            .spanish: "El agente siguió trabajando sin ti",
            .italian: "L'agente ha continuato senza di te",
            .french: "L'agent a continué sans toi"
        ],
        "R37": [
            .english: "A private repository was made public",
            .turkish: "Gizli bir depo herkese açıldı",
            .german: "Privates Repository veröffentlicht",
            .spanish: "Un repositorio privado se hizo público",
            .italian: "Un repository privato è ora pubblico",
            .french: "Un dépôt privé a été rendu public"
        ],
        "R38": [
            .english: "Something was done in an online service",
            .turkish: "Bağlı bir hizmette işlem yapıldı",
            .german: "Aktion in einem verbundenen Dienst",
            .spanish: "Se actuó en un servicio conectado",
            .italian: "Azione in un servizio collegato",
            .french: "Action dans un service connecté"
        ]
    ]
}
