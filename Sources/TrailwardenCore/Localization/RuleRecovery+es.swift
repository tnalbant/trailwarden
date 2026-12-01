// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

extension RuleRecovery {
    static let spanish: [RecoveryStepID: String] = [
        .gitStatus: "Mira qué archivos del proyecto han cambiado.",
        .gitRestore: "Devuelve un archivo a su última versión confirmada. Se pierden sus cambios sin confirmar.",
        .gitReflog: "Lista las posiciones recientes de la rama; un commit que parece perdido suele aparecer aquí.",
        .snapshots: "Lista las instantáneas de Time Machine de este Mac y restaura desde una en Time Machine.",
        .backup: "Comprueba que existe una copia de seguridad reciente antes de cambiar nada más.",
        .launchBootout: "Detén y descarga el elemento en segundo plano. Después borra el archivo plist si no lo reconoces.",
        .launchDaemon: "Para un daemon del sistema se necesitan derechos de administrador (el comando usa sudo). Descárgalo y borra el archivo plist si no lo reconoces.",
        .launchInspect: "Lee qué inicia el elemento en segundo plano.",
        .rotateKey: "Considera expuesta la clave o contraseña: crea una nueva y revoca la anterior. No la reutilices.",
        .providerDashboard: "Abre el panel del proveedor y busca actividad que no iniciaste tú.",
        .moveSecret: "Quita el secreto del archivo de ajustes y pásalo al agente como variable de entorno.",
        .reviewRan: "Lee entero el comando o la acción de esta ventana. Si no lo querías, detén la sesión.",
        .checkDenyList: "Abre los ajustes de permisos del agente y comprueba que la lista de denegación tiene la entrada "
            + "correspondiente. En {insights} hay un bloque de denegación sugerido para copiar.",
        .shellFile: "Lee el archivo de inicio y elimina cualquier línea que no escribiste.",
        .stopRemote: "Lista lo que escucha conexiones y cierra lo que no reconozcas.",
        .undoPermissions: "Comprueba los permisos actuales y devuélvelos a como estaban.",
        .securityStatus: "Comprueba el estado de la protección de macOS y vuelve a activarla en Ajustes del Sistema.",
        .ciReview: "Lee los cambios recientes del archivo de la canalización antes de la próxima ejecución.",
        .noticeTeam: "Avisa a quienes comparten este proyecto o paquete para que nadie construya sobre el cambio.",
        .cloudCheck: "Abre la consola de la nube, mira qué se eliminó y restáuralo desde una copia o instantánea.",
        .dbRestore: "Detén todo lo que escriba en la base de datos y restaura los datos desde una copia de seguridad.",
        .removeInstalled: "Revisa qué se instaló (brew list, npm ls -g). Si no lo querías, quítalo junto con los archivos que dejó."
    ]
}
