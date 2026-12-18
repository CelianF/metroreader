//
//  LireLaCarteIntent.swift
//  metroreader
//

#if os(iOS)
import AppIntents

/// « Lire la carte », pour Siri et Raccourcis : de quoi enchaîner une
/// automatisation — passe collé au téléphone, lecture lancée.
///
/// La session NFC ne s'ouvre qu'au premier plan : l'intention ouvre l'app et
/// passe par le même chemin que l'action rapide de l'icône, qui attend que la
/// scène soit active avant de lancer la lecture.
struct LireLaCarteIntent: AppIntent {
    static let title: LocalizedStringResource = "Lire la carte"
    static let description = IntentDescription("Ouvre NaviReader et lance la lecture d'un passe Navigo.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ActionsRapides.shared.scanDemande = true
        return .result()
    }
}

/// Le raccourci proposé d'office dans l'app Raccourcis et à Siri, sans
/// configuration.
struct RaccourcisNaviReader: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LireLaCarteIntent(),
            phrases: [
                "Lire la carte avec \(.applicationName)",
                "Lire mon passe avec \(.applicationName)",
                "Scanner une carte avec \(.applicationName)"
            ],
            shortTitle: "Lire la carte",
            systemImageName: "wave.3.forward"
        )
    }
}
#endif
