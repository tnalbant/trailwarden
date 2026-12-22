// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Words for the rules added after 0.9 (R34 onward).
extension RuleLocalization {
    static let laterEntries: [String: [AppLanguage: RuleText]] = [
        "R34": [
            .english: RuleText(
                title: "Software installed for the whole machine",
                message: "An app or tool is installed for the whole computer (Homebrew, global npm, pipx and the like)",
                consequence: "Adds a lasting program to the computer, outside the project"),
            .turkish: RuleText(
                title: "Sisteme yazılım kurma",
                message: "Bilgisayarın geneline bir uygulama veya araç kuruluyor (Homebrew, genel npm, pipx ve benzerleri)",
                consequence: "Bilgisayara proje dışında kalıcı bir program ekler"),
            .german: RuleText(
                title: "Software für den ganzen Rechner installiert",
                message: "Eine App oder ein Werkzeug wird für den ganzen Computer installiert (Homebrew, globales npm, pipx und Ähnliches)",
                consequence: "Fügt dem Computer ein dauerhaftes Programm hinzu"),
            .spanish: RuleText(
                title: "Software instalado para todo el equipo",
                message: "Se instala una app o herramienta para todo el ordenador (Homebrew, npm global, pipx y similares)",
                consequence: "Añade un programa permanente al ordenador"),
            .italian: RuleText(
                title: "Software installato per tutto il computer",
                message: "Un'app o uno strumento viene installato per tutto il computer (Homebrew, npm globale, pipx e simili)",
                consequence: "Aggiunge un programma permanente al computer"),
            .french: RuleText(
                title: "Logiciel installé pour toute la machine",
                message: "Une app ou un outil est installé pour tout l'ordinateur (Homebrew, npm global, pipx et autres)",
                consequence: "Ajoute à l'ordinateur un programme durable, hors du projet")
        ],
        "R37": [
            .english: RuleText(
                title: "A repository made public",
                message: "The visibility of a GitHub repository is set to public",
                consequence: "Shows a private repository and its whole history to everyone"),
            .turkish: RuleText(
                title: "Depoyu herkese açma",
                message: "Bir GitHub deposunun görünürlüğü herkese açık yapılıyor",
                consequence: "Gizli bir depoyu bütün geçmişiyle herkese gösterir"),
            .german: RuleText(
                title: "Repository öffentlich gemacht",
                message: "Die Sichtbarkeit eines GitHub-Repositorys wird auf öffentlich gestellt",
                consequence: "Zeigt ein privates Repository samt Verlauf allen"),
            .spanish: RuleText(
                title: "Repositorio hecho público",
                message: "La visibilidad de un repositorio de GitHub se cambia a pública",
                consequence: "Muestra a todos un repositorio privado con todo su historial"),
            .italian: RuleText(
                title: "Repository reso pubblico",
                message: "La visibilità di un repository GitHub viene impostata su pubblica",
                consequence: "Mostra a tutti un repository privato e la sua cronologia"),
            .french: RuleText(
                title: "Dépôt rendu public",
                message: "La visibilité d'un dépôt GitHub passe à publique",
                consequence: "Montre à tous un dépôt privé avec tout son historique")
        ],
        "R38": [
            .english: RuleText(
                title: "Action in a connected service",
                message: "Through a connected tool (MCP) something was sent, deleted, published or paid",
                consequence: "Acts in a connected service where others may see it"),
            .turkish: RuleText(
                title: "Bağlı hizmette işlem",
                message: "Bağlı bir araç (MCP) üzerinden bir şey gönderildi, silindi, yayınlandı veya ödeme işlemi yapıldı",
                consequence: "Bağlı hizmette başkalarının görebileceği bir iş yapar"),
            .german: RuleText(
                title: "Aktion in einem verbundenen Dienst",
                message: "Über ein verbundenes Werkzeug (MCP) wurde etwas gesendet, gelöscht, veröffentlicht oder bezahlt",
                consequence: "Handelt in einem Dienst, in dem andere es sehen können"),
            .spanish: RuleText(
                title: "Acción en un servicio conectado",
                message: "A través de una herramienta conectada (MCP) se envió, eliminó, publicó o pagó algo",
                consequence: "Actúa en un servicio donde otros pueden verlo"),
            .italian: RuleText(
                title: "Azione in un servizio collegato",
                message: "Tramite uno strumento collegato (MCP) qualcosa è stato inviato, eliminato, pubblicato o pagato",
                consequence: "Agisce in un servizio dove altri possono vederlo"),
            .french: RuleText(
                title: "Action dans un service connecté",
                message: "Par un outil connecté (MCP), quelque chose a été envoyé, supprimé, publié ou payé",
                consequence: "Agit dans un service où d'autres peuvent le voir")
        ]
    ]
}
