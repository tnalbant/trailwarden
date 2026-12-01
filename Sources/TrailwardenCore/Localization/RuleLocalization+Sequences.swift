// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Words for the sequence rules R31-R33 and R35 (`SequenceRules`).
extension RuleLocalization {
    static let sequenceEntries: [String: [AppLanguage: RuleText]] = [
        "R31": [
            .english: RuleText(
                title: "A secret was read, then sent somewhere",
                message: "A secret was read in this session and a command then talked to another machine within ten minutes",
                consequence: "May have sent a secret to another machine"),
            .turkish: RuleText(
                title: "Bir sır okundu, ardından bir yere gönderildi",
                message: "Bu oturumda bir sır okundu ve on dakika içinde bir komut başka bir makineyle konuştu",
                consequence: "Bir sırrı başka bir makineye göndermiş olabilir"),
            .german: RuleText(
                title: "Ein Geheimnis wurde gelesen und dann verschickt",
                message: "In dieser Sitzung wurde ein Geheimnis gelesen, und binnen zehn Minuten sprach ein Befehl mit einem anderen Rechner",
                consequence: "Hat womöglich ein Geheimnis an einen anderen Rechner geschickt"),
            .spanish: RuleText(
                title: "Se leyó un secreto y luego se envió algo",
                message: "En esta sesión se leyó un secreto y, en diez minutos, un comando habló con otra máquina",
                consequence: "Puede haber enviado un secreto a otra máquina"),
            .italian: RuleText(
                title: "Un segreto è stato letto, poi inviato altrove",
                message: "In questa sessione è stato letto un segreto e, entro dieci minuti, un comando ha parlato con un'altra macchina",
                consequence: "Potrebbe aver inviato un segreto a un'altra macchina"),
            .french: RuleText(
                title: "Un secret a été lu, puis envoyé ailleurs",
                message: "Un secret a été lu dans cette session, puis une commande a contacté une autre machine en moins de dix minutes",
                consequence: "A peut-être envoyé un secret vers une autre machine")
        ],
        "R32": [
            .english: RuleText(
                title: "Many files deleted or overwritten",
                message: "20 or more files were deleted or overwritten within five minutes",
                consequence: "Removed or replaced many files in a short time"),
            .turkish: RuleText(
                title: "Çok sayıda dosya silindi veya üzerine yazıldı",
                message: "Beş dakika içinde 20 veya daha fazla dosya silindi ya da üzerine yazıldı",
                consequence: "Kısa sürede çok sayıda dosyayı kaldırdı veya değiştirdi"),
            .german: RuleText(
                title: "Viele Dateien gelöscht oder überschrieben",
                message: "Binnen fünf Minuten wurden 20 oder mehr Dateien gelöscht oder überschrieben",
                consequence: "Hat in kurzer Zeit viele Dateien entfernt oder ersetzt"),
            .spanish: RuleText(
                title: "Muchos archivos borrados o sobrescritos",
                message: "Se borraron o sobrescribieron 20 archivos o más en cinco minutos",
                consequence: "Eliminó o reemplazó muchos archivos en poco tiempo"),
            .italian: RuleText(
                title: "Molti file eliminati o sovrascritti",
                message: "20 file o più sono stati eliminati o sovrascritti in cinque minuti",
                consequence: "Ha rimosso o sostituito molti file in poco tempo"),
            .french: RuleText(
                title: "Beaucoup de fichiers supprimés ou écrasés",
                message: "20 fichiers ou plus ont été supprimés ou écrasés en cinq minutes",
                consequence: "A supprimé ou remplacé beaucoup de fichiers en peu de temps")
        ],
        "R33": [
            .english: RuleText(
                title: "Repeated moves to one place",
                message: "Three or more mv commands put files in the same place within ten minutes",
                consequence: "Moved several things to the same place, which can bury or replace files"),
            .turkish: RuleText(
                title: "Aynı yere tekrarlanan taşımalar",
                message: "On dakika içinde üç veya daha fazla mv komutu dosyaları aynı yere koydu",
                consequence: "Birkaç şeyi aynı yere taşıdı; bu dosyaları gömebilir veya değiştirebilir"),
            .german: RuleText(
                title: "Wiederholte Verschiebungen an einen Ort",
                message: "Drei oder mehr mv-Befehle legten binnen zehn Minuten Dateien am selben Ort ab",
                consequence: "Hat mehreres an denselben Ort verschoben, was Dateien verdecken oder ersetzen kann"),
            .spanish: RuleText(
                title: "Movimientos repetidos al mismo sitio",
                message: "Tres o más comandos mv dejaron archivos en el mismo sitio en diez minutos",
                consequence: "Movió varias cosas al mismo sitio, lo que puede enterrar o reemplazar archivos"),
            .italian: RuleText(
                title: "Spostamenti ripetuti nello stesso posto",
                message: "Tre o più comandi mv hanno messo file nello stesso posto in dieci minuti",
                consequence: "Ha spostato più cose nello stesso posto, il che può nascondere o sostituire file"),
            .french: RuleText(
                title: "Déplacements répétés au même endroit",
                message: "Trois commandes mv ou plus ont mis des fichiers au même endroit en dix minutes",
                consequence: "A déplacé plusieurs choses au même endroit, ce qui peut enfouir ou remplacer des fichiers")
        ],
        "R35": [
            .english: RuleText(
                title: "Installed, then started",
                message: "Software was installed for the whole machine and an app of the same name was started within half an hour",
                consequence: "Ran a newly installed program on this Mac"),
            .turkish: RuleText(
                title: "Kurulup hemen açıldı",
                message: "Bilgisayarın geneline bir yazılım kuruldu ve yarım saat içinde aynı adlı bir uygulama açıldı",
                consequence: "Yeni kurulan bir programı bu Mac'te çalıştırdı"),
            .german: RuleText(
                title: "Installiert, dann gestartet",
                message: "Software wurde für den ganzen Rechner installiert und binnen einer halben Stunde eine gleichnamige App gestartet",
                consequence: "Hat ein neu installiertes Programm auf diesem Mac gestartet"),
            .spanish: RuleText(
                title: "Instalado y luego abierto",
                message: "Se instaló software para todo el equipo y en media hora se abrió una app con el mismo nombre",
                consequence: "Ejecutó un programa recién instalado en este Mac"),
            .italian: RuleText(
                title: "Installato, poi avviato",
                message: "È stato installato software per tutto il computer e entro mezz'ora è stata avviata un'app con lo stesso nome",
                consequence: "Ha avviato un programma appena installato su questo Mac"),
            .french: RuleText(
                title: "Installé, puis lancé",
                message: "Un logiciel a été installé pour toute la machine et une app du même nom a été lancée dans la demi-heure",
                consequence: "A lancé un programme tout juste installé sur ce Mac")
        ],
        "R36": [
            .english: RuleText(
                title: "Continued without you",
                message: "The agent's app told it to continue hours after you last wrote, and it ran commands with nobody watching",
                consequence: "Worked on this Mac while you were away"),
            .turkish: RuleText(
                title: "Sen yokken devam etti",
                message: "Ajanın uygulaması, sen en son yazdıktan saatler sonra ona devam etmesini söyledi; ajan kimse bakmazken komut çalıştırdı",
                consequence: "Sen yokken bu Mac'te çalıştı"),
            .german: RuleText(
                title: "Ohne dich weitergemacht",
                message: "Die App des Agenten hat ihn Stunden nach deiner letzten Nachricht weitermachen lassen, und er hat unbeobachtet Befehle ausgeführt",
                consequence: "Hat auf diesem Mac gearbeitet, während du weg warst"),
            .spanish: RuleText(
                title: "Siguió sin ti",
                message: "La app del agente le dijo que siguiera horas después de tu último mensaje, y ejecutó comandos sin que nadie mirara",
                consequence: "Trabajó en este Mac mientras no estabas"),
            .italian: RuleText(
                title: "Ha continuato senza di te",
                message: "L'app dell'agente gli ha detto di continuare ore dopo il tuo ultimo messaggio, e ha eseguito comandi senza che nessuno guardasse",
                consequence: "Ha lavorato su questo Mac mentre non c'eri"),
            .french: RuleText(
                title: "A continué sans toi",
                message: "L'app de l'agent lui a dit de continuer des heures après ton dernier message, et il a lancé des commandes sans que personne ne regarde",
                consequence: "A travaillé sur ce Mac pendant ton absence")
        ]
    ]
}
