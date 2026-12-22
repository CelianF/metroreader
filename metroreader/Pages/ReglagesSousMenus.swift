//
//  ReglagesSousMenus.swift
//  metroreader
//

import SwiftUI


/// Réglages › Historique.
struct HistoriqueSettingsView: View {
    @ObservedObject var historyManager: HistoryManager
    @AppStorage(HistoryManager.settingKey) private var isHistoryEnabled = false
    // Allumé d'origine, comme le lit `HistoriqueICloud.reglageActif`.
    @AppStorage(HistoriqueICloud.settingKey) private var historiqueICloud = true
    @State private var confirmation = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: $isHistoryEnabled) {
                    Label("Conserver l'historique", systemImage: "clock.arrow.circlepath")
                }

                if isHistoryEnabled {
                    Toggle(isOn: $historiqueICloud) {
                        Label("Synchroniser avec iCloud", systemImage: "icloud")
                    }
                }
            } footer: {
                Text("L'historique synchronisé passe par ton compte iCloud, chiffré de bout en bout : seuls tes appareils peuvent le lire.")
            }

            Section {
                Button(role: .destructive) { confirmation = true } label: {
                    Label("Supprimer tout l'historique", systemImage: "trash")
                }
                .destructrice(vide: historyManager.history.isEmpty)
            }
        }
        .titreDeSousMenu("Historique")
        .alert("Supprimer l'historique ?", isPresented: $confirmation) {
            Button("Annuler", role: .cancel) { }
            Button("Tout supprimer", role: .destructive) { historyManager.clearAll() }
        } message: {
            Text(isHistoryEnabled && historiqueICloud
                 ? "Cette action est irréversible. Toutes tes cartes enregistrées seront supprimées, d'iCloud et de tes autres appareils aussi."
                 : "Cette action est irréversible. Toutes tes cartes enregistrées seront supprimées.")
        }
    }
}


/// Réglages › Données arrêts & lignes : de quoi nommer ce que le référentiel
/// ignore — la position, les autres utilisateurs, et ses propres saisies.
struct ArretsEtLignesSettingsView: View {
    #if os(iOS)
    // Éteint par défaut : la valeur par défaut d'un @AppStorage n'écrit rien
    // dans UserDefaults, si bien qu'un interrupteur allumé d'origine se lisait
    // éteint côté lecture — et iOS, lui, n'avait jamais été sollicité.
    @AppStorage(LocationProvider.settingKey) private var locateOnScan = false
    @ObservedObject private var gps = LocationProvider.shared
    #endif
    @AppStorage(ModeDebug.deverrouille) private var modeDebug = false
    @ObservedObject private var journal = ManualEntries.shared
    @State private var confirmation = false

    var body: some View {
        List {
            #if os(iOS)
            Section {
                Toggle(isOn: $locateOnScan) {
                    Label("Position GPS au scan", systemImage: "location")
                }
                .onChange(of: locateOnScan) { _, active in
                    if active { gps.requestPermission() }
                }

                if locateOnScan, gps.isDeniedBySystem,
                   let reglages = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: reglages) {
                        Label("Autoriser dans les réglages de l'iPhone", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            } footer: {
                Text("Sert à proposer les arrêts proches d'un arrêt inconnu. Ta position n'est jamais enregistrée ni transmise.")
            }

            PatchsOfficielsSection()

            PartageArretsSection()
            #endif

            Section {
                NavigationLink {
                    ManualDataView()
                } label: {
                    Label("Données saisies", systemImage: "tablecells")
                }

                if modeDebug, let data = journal.export {
                    ShareLink(item: ManualEntriesFile(data: data, fileName: "donnees-saisies.json"),
                              preview: SharePreview("Données saisies")) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .eteint(quand: journal.isEmpty)
                }

                Button(role: .destructive) { confirmation = true } label: {
                    Label("Supprimer les données saisies", systemImage: "trash")
                }
                .destructrice(vide: journal.isEmpty && journal.ignoredStops.isEmpty)
            } footer: {
                Text("Les réseaux, lignes et arrêts que tu as identifiés.")
            }
        }
        .titreDeSousMenu("Arrêts & lignes")
        .alert("Supprimer les données saisies ?", isPresented: $confirmation) {
            Button("Annuler", role: .cancel) { }
            Button("Tout supprimer", role: .destructive) { journal.clearAll() }
        } message: {
            Text("Les réseaux, lignes et arrêts que tu as identifiés seront oubliés, et réafficheront leur identifiant brut. Les arrêts ignorés réapparaîtront.")
        }
    }
}


/// Réglages › Timers.
struct TimersSettingsView: View {
    @AppStorage(TimerSettings.alreadyValidated) private var alreadyValidatedTimer = true
    @AppStorage(TimerSettings.sale) private var saleTimer = true
    @AppStorage(TimerSettings.validite) private var validiteTimer = true

    var body: some View {
        List {
            Section {
                Toggle(isOn: $alreadyValidatedTimer) {
                    Label("Pass déjà validé", systemImage: "arrow.uturn.backward.circle")
                }

                Toggle(isOn: $saleTimer) {
                    Label("Titres incompatibles", systemImage: "cart")
                }

                Toggle(isOn: $validiteTimer) {
                    Label("Validité", systemImage: "checkmark.seal")
                }

                NavigationLink {
                    ValiditeSettingsView()
                } label: {
                    Label("Options de validité", systemImage: "slider.horizontal.3")
                }
                .disabled(!validiteTimer)
            }
        }
        .titreDeSousMenu("Timers")
    }
}


private extension View {
    func titreDeSousMenu(_ titre: String) -> some View {
        navigationTitle(titre)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}


extension View {
    /// Éteint une rangée quand il n'y a rien à partager ni à effacer.
    ///
    /// `.disabled` seul bloque bien le geste, mais ne grise rien dans une liste :
    /// le libellé garde son noir et l'icône sa teinte, si bien que le bouton
    /// paraît disponible et qu'on le touche pour rien. On dit donc
    /// l'indisponibilité nous-mêmes, et seulement dans ce cas — sinon le rouge
    /// du bouton destructeur y passerait aussi.
    @ViewBuilder
    func eteint(quand vide: Bool) -> some View {
        if vide {
            self.disabled(true).foregroundStyle(.tertiary)
        } else {
            self
        }
    }

    /// Une rangée qui efface : rouge d'un bout à l'autre, et éteinte quand il
    /// n'y a rien à effacer.
    ///
    /// Le rôle destructeur ne rougit que le libellé ; le pictogramme, lui,
    /// suit la teinte d'accentuation et restait bleu. `.tint(.red)` n'y change
    /// rien, il faut le dire en couleur de premier plan. Mais alors la rangée
    /// éteinte garderait son rouge — une couleur posée ici l'emporte sur le
    /// gris que `eteint` appliquerait par-dessus. Les deux états sont donc
    /// décidés au même endroit, l'un excluant l'autre.
    @ViewBuilder
    func destructrice(vide: Bool) -> some View {
        if vide {
            self.disabled(true).foregroundStyle(.tertiary)
        } else {
            self.foregroundStyle(.red)
        }
    }
}
