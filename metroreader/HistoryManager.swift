//
//  HistoryManager.swift
//  metroreader
//
//  Created by Antoine Souben-Fink on 30/12/2025.
//  Edited by Célian Faucille on 10/01/2026.

import Combine
import Foundation


class HistoryManager: ObservableObject {
    @Published var history: [ScanRecord] = []

    /// Clé du réglage qui autorise l'enregistrement des scans
    static let settingKey = "isHistoryEnabled"

    private let fileURL: URL

    /// Faux quand le fichier existant n'a pu être ni relu ni mis de côté :
    /// l'écraser détruirait ce qu'il est seul à contenir.
    private var ecrasable: Bool

    /// La copie iCloud, tant que l'historique et sa synchro sont allumés.
    private var icloud: HistoriqueICloud?
    private let synchronisable: Bool
    private var observation: AnyCancellable?

    /// Le fichier n'est un paramètre que pour les essais : l'app n'en a qu'un,
    /// et lui seul se synchronise.
    @MainActor
    init(fileURL: URL = Persistance.documents.appendingPathComponent("history.json")) {
        self.fileURL = fileURL
        let lu: Persistance.Lecture<ScanRecord> = Persistance.lire(fileURL)
        ecrasable = lu.ecrasable
        history = lu.valeurs
        synchronisable = fileURL == Persistance.documents.appendingPathComponent("history.json")
            && ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
        if synchronisable { ExpirationForfait.reprendreLAncienReglage(history) }
        reglerICloud()
        // Les deux interrupteurs vivent dans UserDefaults, et plus d'un écran
        // allume l'historique : on suit le réglage plutôt que les écrans.
        observation = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.reglerICloud() } }
    }

    /// Allume ou coupe la synchro selon les réglages.
    @MainActor
    func reglerICloud() {
        let voulue = synchronisable
            && UserDefaults.standard.bool(forKey: Self.settingKey)
            && HistoriqueICloud.reglageActif
        if voulue, icloud == nil {
            icloud = HistoriqueICloud(historique: self)
        } else if !voulue, let actuelle = icloud {
            actuelle.arreter()
            icloud = nil
        }
    }

    /// Au retour au premier plan, et avant l'arrière-plan.
    func rafraichirICloud() { icloud?.rafraichir() }
    func pousserICloud() { icloud?.pousser() }

    func saveScan(cardID: UInt64, icc: String, env: [String: Any], contracts: [[String: Any]], events: [[String: Any]], specialEvents: [[String: Any]]) {
        guard UserDefaults.standard.bool(forKey: Self.settingKey) else { return }

        // 1. Vérifier si la carte existe déjà (si cardID est présent)
        if let index = history.firstIndex(where: { $0.cardID == cardID }) {

            // --- LOGIQUE DE FUSION ---
            var existingRecord = history[index]

            // Mise à jour des infos de base
            existingRecord.date = Date()
            existingRecord.iccData = icc
            existingRecord.envData = try? JSONSerialization.data(withJSONObject: env)
            existingRecord.contractsData = try? JSONSerialization.data(withJSONObject: contracts)
            existingRecord.eventsData = try? JSONSerialization.data(withJSONObject: Self.fusionner(events, dans: existingRecord.events))
            existingRecord.specialEventsData = try? JSONSerialization.data(withJSONObject: Self.fusionner(specialEvents, dans: existingRecord.specialEvents))

            // Remplacer l'ancien record et le remonter en haut de liste
            history.remove(at: index)
            history.insert(existingRecord, at: 0)

        } else {
            // --- NOUVEAU RECORD ---
            let newRecord = ScanRecord(
                id: UUID(),
                date: Date(),
                nickname: nil,
                imageName: nil,
                cardID: cardID,
                iccData: icc,
                envData: try? JSONSerialization.data(withJSONObject: env),
                contractsData: try? JSONSerialization.data(withJSONObject: contracts),
                eventsData: try? JSONSerialization.data(withJSONObject: events),
                specialEventsData: try? JSONSerialization.data(withJSONObject: specialEvents)
            )
            history.insert(newRecord, at: 0)
        }

        persistToDisk()
        icloud?.envoyer(cardID)
    }

    // MARK: - Ce qui vient d'iCloud

    /// Fond une fiche reçue d'un autre appareil dans celle d'ici, comme une
    /// carte relue : la lecture la plus récente donne contrat et environnement,
    /// les validations s'additionnent, et le nom, l'image ou l'épingle
    /// changés en dernier l'emportent. Rend vrai quand la fiche d'ici en sait
    /// plus que la distante : il faut la renvoyer.
    ///
    /// On compte les validations plutôt que de comparer les blobs : la même
    /// liste, réencodée, ne sort pas forcément ses clés dans le même ordre, et
    /// deux appareils se la seraient renvoyée sans fin.
    @MainActor
    func recevoir(_ distante: ScanRecord) -> Bool {
        guard let index = history.firstIndex(where: { $0.cardID == distante.cardID }) else {
            // Rangée à sa date : la carte n'a pas été lue ici à l'instant.
            let position = history.firstIndex { !$0.isPinned && $0.date < distante.date } ?? history.endIndex
            history.insert(distante, at: position)
            persistToDisk()
            ExpirationForfait.planifier(cardID: distante.cardID, contrats: distante.contracts)
            return false
        }

        let locale = history[index]
        var fondue = locale
        var plusIci = false

        let distantePlusRecente = Self.apres(distante.date, locale.date)
        if distantePlusRecente {
            fondue.date = distante.date
            fondue.iccData = distante.iccData
            fondue.envData = distante.envData
            fondue.contractsData = distante.contractsData
        } else if Self.apres(locale.date, distante.date) {
            plusIci = true
        }

        let (recente, ancienne) = distantePlusRecente ? (distante, locale) : (locale, distante)
        let validations = Self.fusionner(recente.events, dans: ancienne.events)
        if validations.count > locale.events.count {
            fondue.eventsData = try? JSONSerialization.data(withJSONObject: validations)
        }
        let speciales = Self.fusionner(recente.specialEvents, dans: ancienne.specialEvents)
        if speciales.count > locale.specialEvents.count {
            fondue.specialEventsData = try? JSONSerialization.data(withJSONObject: speciales)
        }
        if validations.count > distante.events.count || speciales.count > distante.specialEvents.count {
            plusIci = true
        }

        let ici = locale.modifie ?? .distantPast
        let la = distante.modifie ?? .distantPast
        if Self.apres(la, ici) {
            fondue.nickname = distante.nickname
            fondue.imageName = distante.imageName
            fondue.isPinned = distante.isPinned
            fondue.modifie = distante.modifie
        } else if Self.apres(ici, la) {
            plusIci = true
        } else {
            // Fiches d'avant la synchro, renommées sans date : un nom ou une
            // image donnés l'emportent sur leur absence.
            for cle in [\ScanRecord.nickname, \ScanRecord.imageName] {
                let dIci = !(locale[keyPath: cle] ?? "").isEmpty
                let dLa = !(distante[keyPath: cle] ?? "").isEmpty
                if dLa && !dIci { fondue[keyPath: cle] = distante[keyPath: cle] }
                if dIci && !dLa { plusIci = true }
            }
        }

        history[index] = fondue
        persistToDisk()
        if distantePlusRecente {
            ExpirationForfait.planifier(cardID: fondue.cardID, contrats: fondue.contracts)
        }
        return plusIci
    }

    /// CloudKit garde les dates à la milliseconde : une fiche revenue d'iCloud
    /// paraîtrait plus vieille que sa copie d'ici, et repartirait sans fin.
    private static func apres(_ a: Date, _ b: Date) -> Bool {
        a.timeIntervalSince(b) > 0.001
    }

    /// Une carte effacée sur un autre appareil.
    @MainActor
    func retirerDepuisICloud(_ cardID: UInt64) {
        guard history.contains(where: { $0.cardID == cardID }) else { return }
        history.removeAll { $0.cardID == cardID }
        persistToDisk()
        ExpirationForfait.oublier(cardID: cardID)
    }

    /// Les validations d'un nouveau scan, fondues dans celles qu'on avait. La
    /// carte n'en garde que trois : ce qu'elle a oublié ne vit plus qu'ici. Une
    /// validation relue remplace sa copie, la lecture récente étant au moins
    /// aussi complète.
    private static func fusionner(_ nouveaux: [[String: Any]], dans anciens: [[String: Any]]) -> [[String: Any]] {
        nouveaux + anciens.filter { ancien in !nouveaux.contains { memeValidation($0, ancien) } }
    }

    /// Deux copies d'une même validation : même jour, même minute, même code et
    /// même valideur. Sans le valideur, deux validations de même code passées
    /// dans la même minute à deux bornes n'en faisaient qu'une.
    private static func memeValidation(_ a: [String: Any], _ b: [String: Any]) -> Bool {
        ["EventDateStamp", "EventTimeStamp", "EventCode", "EventDevice"].allSatisfy { getKey(a, $0) == getKey(b, $0) }
    }

    /// Range la carte de test en tête de l'historique, que l'historique soit
    /// allumé ou non : la présentation s'en sert pour montrer les voyages. Une
    /// copie plus ancienne est remplacée, ses dates recalées sur aujourd'hui.
    func ajouterCarteDeDemo() {
        let f = CarteDeDemo.fichier()
        history.removeAll { $0.cardID == CarteDeDemo.cardID }
        history.insert(ScanRecord(
            id: UUID(),
            date: Date(),
            nickname: CarteDeDemo.nom,
            imageName: CarteDeDemo.image,
            cardID: CarteDeDemo.cardID,
            iccData: "",
            envData: try? JSONSerialization.data(withJSONObject: f["envHolder"] ?? [:]),
            contractsData: try? JSONSerialization.data(withJSONObject: f["contracts"] ?? []),
            eventsData: try? JSONSerialization.data(withJSONObject: f["events"] ?? []),
            specialEventsData: try? JSONSerialization.data(withJSONObject: f["specialEvents"] ?? [])
        ), at: 0)
        persistToDisk()
    }

    func setNickname(for cardID: UInt64, to name: String) {
        if let index = history.firstIndex(where: { $0.cardID == cardID }) {
            history[index].nickname = name.trimmingCharacters(in: .whitespacesAndNewlines)
            history[index].modifie = Date()
            persistToDisk()
            icloud?.envoyer(cardID)
        }
    }

    func setImageName(for cardID: UInt64, to imageName: String) {
        if let index = history.firstIndex(where: { $0.cardID == cardID }) {
            history[index].imageName = imageName
            history[index].modifie = Date()
            persistToDisk()
            icloud?.envoyer(cardID)
        }
    }

    private func persistToDisk() {
        guard ecrasable else { return }
        Persistance.ecrire(history, vers: fileURL)
    }

    /// Retire les fiches désignées, en une seule écriture.
    func supprimer(_ ids: Set<UUID>) {
        let cartes = history.filter { ids.contains($0.id) }.map(\.cardID)
        icloud?.retirer(cartes)
        // Le rappel se règle dans la fiche : elle partie, il ne s'éteindrait plus.
        cartes.forEach(ExpirationForfait.oublier)
        history.removeAll { ids.contains($0.id) }
        persistToDisk()
    }

    /// Efface aussi les cartes d'iCloud, donc des autres appareils.
    func clearAll() {
        icloud?.retirer(history.map(\.cardID))
        history.map(\.cardID).forEach(ExpirationForfait.oublier)
        history = []
        Persistance.effacer(fileURL)
        // Le fichier parti, plus rien à protéger.
        ecrasable = true
    }

    func togglePin(for record: ScanRecord) {
        guard let index = history.firstIndex(where: { $0.id == record.id }) else { return }
        history[index].isPinned.toggle()
        history[index].modifie = Date()
        persistToDisk()
        icloud?.envoyer(history[index].cardID)
    }

    var pinnedRecords: [ScanRecord] {
        history.filter { $0.isPinned }.sorted { $0.date > $1.date }
    }

    var unpinnedRecords: [ScanRecord] {
        history.filter { !$0.isPinned }.sorted { $0.date > $1.date }
    }
}
