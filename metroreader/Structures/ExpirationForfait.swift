//
//  ExpirationForfait.swift
//  metroreader
//

import Foundation
import UserNotifications


/// La notification qui prévient qu'un forfait arrive à son terme.
///
/// L'app ne tourne pas quand le forfait expire : la notification se programme
/// donc à l'avance, à chaque lecture de la carte, pour le matin du dernier jour
/// de validité — ou jusqu'à douze jours plus tôt, au choix. La date de fin
/// Intercode est inclusive : le titre vaut toute cette journée, d'où le « ce
/// soir » du message le dernier jour.
///
/// Elle se demande carte par carte, dans la fiche de l'historique, chacune avec
/// son délai.
enum ExpirationForfait {

    /// Le délai est en jours avant le dernier jour. Zéro : le dernier jour même.
    static let delaiMax = 12

    /// Au-delà, la date de fin n'est pas une vraie échéance : un Navigo Annuel
    /// à tacite reconduction porte une fin technique à dix ans.
    private static let horizon: TimeInterval = 400 * 86400

    /// L'heure, à Paris, où la notification sonne le dernier jour.
    private static let heure = 9

    private static let prefixe = "forfait-expiration-"

    /// Les cartes suivies, et leur délai. Toutes ne le sont que sur demande.
    private static let suiviesKey = "notifExpirationCartes"

    static var suivies: [UInt64: Int] {
        let brut = UserDefaults.standard.dictionary(forKey: suiviesKey) as? [String: Int] ?? [:]
        return Dictionary(uniqueKeysWithValues: brut.compactMap { cle, jours in
            UInt64(cle).map { ($0, min(max(jours, 0), delaiMax)) }
        })
    }

    private static func retenir(_ cartes: [UInt64: Int]) {
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: cartes.map { (String($0.key), $0.value) }),
                                  forKey: suiviesKey)
    }

    static func suivre(cardID: UInt64, delaiJours: Int, contrats: [[String: Any]]) {
        var cartes = suivies
        cartes[cardID] = delaiJours
        retenir(cartes)
        planifier(cardID: cardID, contrats: contrats)
    }

    /// Plus rien ne doit sonner pour cette carte : éteinte, ou effacée.
    static func oublier(cardID: UInt64) {
        var cartes = suivies
        cartes[cardID] = nil
        retenir(cartes)
        annuler(cardID: cardID)
    }

    /// Le réglage était unique, avec des cartes écartées : celles de l'historique
    /// qu'on suivait le restent, avec le même délai.
    static func reprendreLAncienReglage(_ historique: [ScanRecord]) {
        let defaults = UserDefaults.standard
        let anciennes = ["notifExpirationForfait", "notifExpirationDelaiJours", "notifExpirationCartesExclues"]
        guard defaults.object(forKey: anciennes[0]) != nil else { return }
        if defaults.bool(forKey: anciennes[0]) {
            let delai = defaults.integer(forKey: anciennes[1])
            let exclues = Set((defaults.string(forKey: anciennes[2]) ?? "").split(separator: ",").map(String.init))
            for carte in historique where !exclues.contains(String(carte.cardID)) {
                suivre(cardID: carte.cardID, delaiJours: delai, contrats: carte.contracts)
            }
        }
        anciennes.forEach(defaults.removeObject)
    }

    /// Le libellé d'un délai, pour le réglage comme pour le message.
    static func libelle(delaiJours jours: Int) -> String {
        switch jours {
        case 0:  return "Le jour même"
        case 1:  return "La veille"
        default: return "\(jours) jours avant"
        }
    }

    // MARK: - Ce qui expire

    struct Echeance: Equatable {
        let titre: String
        /// Le dernier jour de validité, à minuit (Paris).
        let dernierJour: Date
        /// Quand la notification doit sonner.
        let sonnerie: Date

        /// Jours entre la sonnerie et le dernier jour.
        func joursRestants(_ calendrier: Calendar = intercodeCalendar) -> Int {
            calendrier.dateComponents([.day], from: calendrier.startOfDay(for: sonnerie), to: dernierJour).day ?? 0
        }
    }

    /// Les forfaits de la carte dont la fin approche assez pour être une vraie
    /// échéance et que rien ne relaie.
    ///
    /// Un carnet ou Liberté+ n'expire pas : ils se décomptent ou se facturent.
    /// Un titre déjà éteint n'a plus rien à annoncer, et un forfait que
    /// remplace sans interruption un autre — le Mois du mois prochain, acheté
    /// d'avance — ne s'arrête pas vraiment.
    static func echeances(contrats: [[String: Any]], delaiJours: Int,
                          maintenant: Date = Date()) -> [Echeance] {
        let candidats: [(contrat: [String: Any], debut: Date?, fin: Date)] = contrats.compactMap { contrat in
            guard !isContractDisabled(contrat),
                  getKey(contrat, "CounterContractCount") == nil,
                  !estLibertePlus(contrat),
                  let bitsFin = getKey(contrat, "ContractValidityEndDate"),
                  (Int(bitsFin, radix: 2) ?? 0) > 0 else { return nil }
            let debut = getKey(contrat, "ContractValidityStartDate").map(interpretDateAsDate)
            return (contrat, debut, interpretDateAsDate(bitsFin))
        }

        return candidats.compactMap { candidat in
            let jour = candidat.fin
            guard jour.timeIntervalSince(maintenant) < horizon,
                  let sonnerie = matinDeLAlerte(dernierJour: jour, delaiJours: delaiJours, maintenant: maintenant)
            else { return nil }

            // Relayé : un autre forfait commence au plus tard le lendemain et
            // court plus loin.
            let lendemain = intercodeCalendar.date(byAdding: .day, value: 1, to: jour) ?? jour
            let relaye = candidats.contains { autre in
                autre.fin > jour && (autre.debut ?? .distantPast) <= lendemain
            }
            guard !relaye else { return nil }

            let tarif = getKey(candidat.contrat, "ContractTariff") ?? ""
            let bitsFin = getKey(candidat.contrat, "ContractValidityEndDate") ?? ""
            return Echeance(titre: interpretTariff(tarif, bitsFin), dernierJour: jour, sonnerie: sonnerie)
        }
    }

    /// Le matin du jour choisi. Un forfait court — une semaine, quand le délai
    /// en demande douze — a déjà dépassé cette date à la lecture : la
    /// notification retombe alors sur le dernier jour, plutôt que de ne jamais
    /// sonner.
    private static func matinDeLAlerte(dernierJour: Date, delaiJours: Int, maintenant: Date) -> Date? {
        func matin(_ jour: Date) -> Date? {
            intercodeCalendar.date(bySettingHour: heure, minute: 0, second: 0, of: jour)
        }
        if delaiJours > 0,
           let avant = intercodeCalendar.date(byAdding: .day, value: -delaiJours, to: dernierJour),
           let date = matin(avant), date > maintenant {
            return date
        }
        guard let date = matin(dernierJour), date > maintenant else { return nil }
        return date
    }

    // MARK: - Programmation

    /// Reprogramme les notifications de cette carte : celles d'une lecture
    /// précédente sautent, la carte a pu être rechargée depuis.
    static func planifier(cardID: UInt64, contrats: [[String: Any]]) {
        guard let delai = suivies[cardID] else { return }
        let centre = UNUserNotificationCenter.current()
        let identifiants = "\(prefixe)\(cardID)-"
        let echeances = echeances(contrats: contrats, delaiJours: delai)

        centre.getPendingNotificationRequests { enAttente in
            let anciennes = enAttente.map(\.identifier).filter { $0.hasPrefix(identifiants) }
            centre.removePendingNotificationRequests(withIdentifiers: anciennes)

            for (i, echeance) in echeances.enumerated() {
                let contenu = UNMutableNotificationContent()
                contenu.title = "Forfait bientôt expiré"
                contenu.body = "\(echeance.titre) \(Self.echeance(joursRestants: echeance.joursRestants())). Pense à le renouveler."
                contenu.sound = .default

                let date = intercodeCalendar.dateComponents([.year, .month, .day, .hour, .minute],
                                                            from: echeance.sonnerie)
                var composantes = date
                composantes.calendar = intercodeCalendar
                composantes.timeZone = intercodeCalendar.timeZone
                let declencheur = UNCalendarNotificationTrigger(dateMatching: composantes, repeats: false)
                centre.add(UNNotificationRequest(identifier: "\(identifiants)\(i)",
                                                 content: contenu, trigger: declencheur))
            }
        }
    }

    private static func echeance(joursRestants jours: Int) -> String {
        switch jours {
        case ...0: return "expire ce soir"
        case 1:    return "expire demain soir"
        default:   return "expire dans \(jours) jours"
        }
    }

    private static func annuler(cardID: UInt64) {
        let centre = UNUserNotificationCenter.current()
        let identifiants = "\(prefixe)\(cardID)-"
        centre.getPendingNotificationRequests { enAttente in
            centre.removePendingNotificationRequests(
                withIdentifiers: enAttente.map(\.identifier).filter { $0.hasPrefix(identifiants) })
        }
    }

    // MARK: - Autorisation

    /// Demande l'autorisation au système, la première fois seulement. Vrai si
    /// les notifications sont permises.
    static func demanderAutorisation() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Les notifications sont refusées dans les réglages de l'iPhone.
    static func refuseeParLeSysteme() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}
