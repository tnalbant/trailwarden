// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

extension RuleRecovery {
    static let english: [RecoveryStepID: String] = [
        .gitStatus: "See which files in the project changed.",
        .gitRestore: "Put one file back to its last committed version. This discards your uncommitted changes to it.",
        .gitReflog: "List recent branch positions; a commit that looks lost can usually be found here.",
        .snapshots: "List the Time Machine snapshots on this Mac, then restore from one in Time Machine.",
        .backup: "Check that a recent backup exists before you change anything else.",
        .launchBootout: "Stop and unload the background item. Then delete the plist file if you do not recognise it.",
        .launchDaemon: "For a system daemon this needs administrator rights (the command uses sudo). Unload it, then delete the plist file if you do not recognise it.",
        .launchInspect: "Read what the background item starts.",
        .rotateKey: "Treat the key or password as exposed: create a new one and revoke the old one. Do not reuse it.",
        .providerDashboard: "Open the provider's dashboard and look for activity you did not start.",
        .moveSecret: "Remove the secret from the settings file and give it to the agent as an environment variable.",
        .reviewRan: "Read the command or action in this window in full. If you did not mean it, stop the session.",
        .checkDenyList: "Open the agent's permission settings and check that the deny list has the matching entry. "
            + "{insights} shows a suggested deny block to copy.",
        .shellFile: "Read the startup file and remove any line you did not write.",
        .stopRemote: "List what is listening for connections, and quit anything you do not recognise.",
        .undoPermissions: "Check the current permissions, then set them back to what they were.",
        .securityStatus: "Check the state of the macOS protection, and turn it back on in System Settings.",
        .ciReview: "Read the recent changes to the pipeline file before the next run.",
        .noticeTeam: "Tell the people who share this project or package, so nobody builds on the change.",
        .cloudCheck: "Open the cloud console and check what was removed; restore it from a backup or snapshot.",
        .dbRestore: "Stop anything writing to the database, then restore the data from a backup.",
        .removeInstalled: "Check what was installed (brew list, npm ls -g). If you did not want it, remove it and the files it left behind."
    ]
}
