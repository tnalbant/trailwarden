// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

extension RuleRecovery {
    static let french: [RecoveryStepID: String] = [
        .gitStatus: "Regardez quels fichiers du projet ont changé.",
        .gitRestore: "Remettez un fichier dans sa dernière version validée. Ses modifications non validées sont perdues.",
        .gitReflog: "Listez les positions récentes de la branche ; un commit qui semble perdu s'y retrouve souvent.",
        .snapshots: "Listez les instantanés Time Machine de ce Mac, puis restaurez depuis l'un d'eux dans Time Machine.",
        .backup: "Vérifiez qu'une sauvegarde récente existe avant de changer autre chose.",
        .launchBootout: "Arrêtez et déchargez l'élément d'arrière-plan. Supprimez ensuite le fichier plist si vous ne le "
            + "reconnaissez pas.",
        .launchDaemon: "Pour un daemon système, il faut des droits d'administrateur (la commande utilise sudo). Déchargez-le puis supprimez le fichier plist si vous ne le reconnaissez pas.",
        .launchInspect: "Lisez ce que l'élément d'arrière-plan démarre.",
        .rotateKey: "Considérez la clé ou le mot de passe comme exposé : créez-en un nouveau et révoquez l'ancien. "
            + "Ne le réutilisez pas.",
        .providerDashboard: "Ouvrez le tableau de bord du fournisseur et cherchez une activité que vous n'avez pas lancée.",
        .moveSecret: "Retirez le secret du fichier de réglages et donnez-le à l'agent comme variable d'environnement.",
        .reviewRan: "Lisez en entier la commande ou l'action de cette fenêtre. Si vous ne la vouliez pas, arrêtez la session.",
        .checkDenyList: "Ouvrez les réglages d'autorisation de l'agent et vérifiez que la liste d'interdiction contient "
            + "l'entrée correspondante. {insights} propose un bloc d'interdiction à copier.",
        .shellFile: "Lisez le fichier de démarrage et supprimez toute ligne que vous n'avez pas écrite.",
        .stopRemote: "Listez ce qui écoute des connexions et quittez ce que vous ne reconnaissez pas.",
        .undoPermissions: "Vérifiez les autorisations actuelles, puis remettez-les comme avant.",
        .securityStatus: "Vérifiez l'état de la protection macOS et réactivez-la dans Réglages Système.",
        .ciReview: "Lisez les changements récents du fichier de pipeline avant la prochaine exécution.",
        .noticeTeam: "Prévenez ceux qui partagent ce projet ou ce paquet pour que personne ne construise dessus.",
        .cloudCheck: "Ouvrez la console cloud, regardez ce qui a été supprimé et restaurez-le depuis une sauvegarde.",
        .dbRestore: "Arrêtez tout ce qui écrit dans la base, puis restaurez les données depuis une sauvegarde.",
        .removeInstalled: "Vérifiez ce qui a été installé (brew list, npm ls -g). Si vous ne le vouliez pas, supprimez-le ainsi que les fichiers qu'il a laissés."
    ]
}
