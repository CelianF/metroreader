//
//  CartesSuiviesView.swift
//  metroreader
//

import SwiftUI


/// Les cartes dont l'expiration du forfait fait sonner une notification.
///
/// Toutes le sont d'office. On liste celles de l'historique, et chacune dit quel
/// forfait expire et quand : de quoi choisir sans retenir de numéro.
struct CartesSuiviesView: View {
    @ObservedObject var historyManager: HistoryManager
    @AppStorage(ExpirationForfait.cartesExcluesKey) private var exclues = ""

    private static let format: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "fr_FR")
        format.timeZone = intercodeCalendar.timeZone
        format.dateFormat = "d MMMM"
        return format
    }()

    private func suivie(_ carte: ScanRecord) -> Binding<Bool> {
        Binding(
            get: { !ExpirationForfait.cartesExclues(exclues).contains(carte.cardID) },
            set: { suivie in
                var cartes = ExpirationForfait.cartesExclues(exclues)
                if suivie {
                    cartes.remove(carte.cardID)
                    exclues = ExpirationForfait.encoder(cartes)
                    ExpirationForfait.planifier(cardID: carte.cardID, contrats: carte.contracts)
                } else {
                    cartes.insert(carte.cardID)
                    exclues = ExpirationForfait.encoder(cartes)
                    ExpirationForfait.annuler(cardID: carte.cardID)
                }
            }
        )
    }

    /// Le forfait de la carte qui expire en premier.
    private func echeance(_ carte: ScanRecord) -> String {
        let prochaine = ExpirationForfait.echeances(contrats: carte.contracts)
            .min { $0.dernierJour < $1.dernierJour }
        guard let prochaine else { return "Aucun forfait qui expire" }
        return "\(prochaine.titre) · jusqu'au \(Self.format.string(from: prochaine.dernierJour))"
    }

    var body: some View {
        List {
            if historyManager.history.isEmpty {
                Section {
                    Text("Aucune carte dans l'historique.")
                        .foregroundStyle(.secondary)
                } footer: {
                    Text("Les cartes lues sont toutes suivies. Active « Conserver l'historique » pour les retrouver ici et en écarter.")
                }
            } else {
                Section {
                    ForEach(historyManager.history) { carte in
                        Toggle(isOn: suivie(carte)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(carte.displayTitle)
                                Text(echeance(carte))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("Une carte lue pour la première fois est suivie d'office. L'échéance affichée vient de sa dernière lecture.")
                }
            }
        }
        .navigationTitle("Cartes suivies")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
