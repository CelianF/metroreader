//
//  RappelExpiration.swift
//  metroreader
//

import SwiftUI


/// Dans la fiche d'une carte de l'historique : prévenir, ou non, quand le
/// forfait de cette carte-ci arrive à son terme.
struct RappelExpiration: View {
    let cardID: UInt64
    let contracts: [[String: Any]]

    @State private var suivie: Bool
    @State private var delai: Int
    @State private var refusees = false

    init(cardID: UInt64, contracts: [[String: Any]]) {
        self.cardID = cardID
        self.contracts = contracts
        let delai = ExpirationForfait.suivies[cardID]
        _suivie = State(initialValue: delai != nil)
        _delai = State(initialValue: delai ?? 0)
    }

    private static let format: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "fr_FR")
        format.timeZone = intercodeCalendar.timeZone
        format.dateFormat = "d MMMM"
        return format
    }()

    /// Le forfait de la carte qui expire en premier.
    private var echeance: String {
        let prochaine = ExpirationForfait.echeances(contrats: contracts, delaiJours: delai)
            .min { $0.dernierJour < $1.dernierJour }
        guard let prochaine else { return "Aucun forfait de cette carte n'expire bientôt." }
        return "\(prochaine.titre), jusqu'au \(Self.format.string(from: prochaine.dernierJour))."
    }

    var body: some View {
        Section {
            Toggle(isOn: $suivie) {
                Label("Prévenir à l'expiration", systemImage: "bell")
            }
            .onChange(of: suivie) { _, active in
                Task { await basculer(active) }
            }
            .task {
                if suivie { refusees = await ExpirationForfait.refuseeParLeSysteme() }
            }

            if suivie {
                Stepper(value: $delai, in: 0...ExpirationForfait.delaiMax) {
                    HStack {
                        Text("Prévenir")
                        Spacer()
                        Text(ExpirationForfait.libelle(delaiJours: delai))
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: delai) { _, jours in
                    ExpirationForfait.suivre(cardID: cardID, delaiJours: jours, contrats: contracts)
                }
            }

            #if os(iOS)
            if suivie, refusees, let reglages = URL(string: UIApplication.openSettingsURLString) {
                Link(destination: reglages) {
                    Label("Autoriser dans les réglages de l'iPhone", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            #endif
        } footer: {
            Text(suivie ? "\(echeance) La notification sonne à 9 h, d'après la dernière lecture : relis la carte après un renouvellement."
                        : echeance)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func basculer(_ active: Bool) async {
        guard active else {
            ExpirationForfait.oublier(cardID: cardID)
            refusees = false
            return
        }
        refusees = !(await ExpirationForfait.demanderAutorisation())
        // Éteint pendant que le système demandait.
        guard suivie else { return }
        ExpirationForfait.suivre(cardID: cardID, delaiJours: delai, contrats: contracts)
    }
}
