//
//  HistoriqueICloud.swift
//  metroreader
//

import CloudKit
import Foundation


/// L'historique, recopié dans la base privée iCloud de l'utilisateur.
///
/// Une fiche CloudKit par carte, nommée d'après son numéro : deux appareils qui
/// lisent la même carte écrivent la même fiche, et leurs validations se fondent
/// comme celles d'une carte relue (`HistoryManager.recevoir`). Le fichier
/// local reste la référence : iCloud n'en est qu'une copie partagée, et rien
/// ne s'efface ici parce qu'iCloud est vide ou injoignable.
///
/// Tout le contenu passe par `encryptedValues` : chiffré de bout en bout, par
/// des clés que seul le trousseau iCloud de l'utilisateur détient. Les trajets
/// d'une carte disent où l'on vit et où l'on travaille.
///
/// `CKSyncEngine` tient le reste : jetons de changement, notifications push,
/// reprises après une coupure réseau, changement de compte.
final class HistoriqueICloud: CKSyncEngineDelegate, @unchecked Sendable {

    static let containerID = "iCloud.com.celianf.metroreaderapp"
    /// Clé du réglage : allumé par défaut, dès que l'historique l'est.
    static let settingKey = "historiqueICloud"

    static var reglageActif: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    private static let zoneID = CKRecordZone.ID(zoneName: "Historique")
    private static let typeFiche = "Carte"
    private static let prefixe = "carte-"

    /// Ce que la synchro garde d'une session à l'autre : l'état du moteur, et
    /// les champs système de chaque fiche telle qu'iCloud l'a vue en dernier.
    /// Sans ces derniers, chaque envoi entrerait en conflit avec la fiche déjà
    /// là-haut.
    private struct Etat: Codable {
        var moteur: CKSyncEngine.State.Serialization?
        var champsSysteme: [String: Data] = [:]
    }

    private weak var historique: HistoryManager?
    private var etat: Etat
    private let fichierEtat: URL
    private let fileEcriture = DispatchQueue(label: "HistoriqueICloud", qos: .utility)
    private var moteur: CKSyncEngine!
    /// Vrai une fois la synchro coupée : un dernier événement du moteur ne
    /// doit plus réécrire l'état qu'on vient d'oublier.
    private var arretee = false

    /// Sur le fil principal, comme l'historique qu'elle recopie.
    @MainActor
    init(historique: HistoryManager) {
        self.historique = historique
        let dossier = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        fichierEtat = dossier.appendingPathComponent("historique-icloud.json")
        etat = (try? Data(contentsOf: fichierEtat)).flatMap { try? JSONDecoder().decode(Etat.self, from: $0) } ?? Etat()

        let premiereFois = etat.moteur == nil
        let base = CKContainer(identifier: Self.containerID).privateCloudDatabase
        moteur = CKSyncEngine(CKSyncEngine.Configuration(database: base, stateSerialization: etat.moteur, delegate: self))

        // Première mise en route, ou réactivée après un arrêt : la zone, et tout
        // ce que l'appareil connaît. Ce qui existe déjà là-haut revient en
        // conflit et se fond.
        if premiereFois { toutEnvoyer() }
    }

    // MARK: - Ce que l'historique demande

    /// Une carte a changé ici : elle repartira vers iCloud.
    func envoyer(_ cardID: UInt64) {
        guard Self.synchronisable(cardID) else { return }
        moteur.state.add(pendingRecordZoneChanges: [.saveRecord(Self.recordID(cardID))])
    }

    /// Des cartes retirées ici : elles le sont aussi des autres appareils.
    func retirer(_ cardIDs: [UInt64]) {
        let changements = cardIDs.filter(Self.synchronisable)
            .map { CKSyncEngine.PendingRecordZoneChange.deleteRecord(Self.recordID($0)) }
        guard !changements.isEmpty else { return }
        moteur.state.add(pendingRecordZoneChanges: changements)
    }

    /// Au retour au premier plan : une notification a pu manquer.
    func rafraichir() {
        Task { try? await moteur.fetchChanges() }
    }

    /// Avant l'arrière-plan : ce qui attend part tout de suite.
    func pousser() {
        Task { try? await moteur.sendChanges() }
    }

    /// La synchro coupée : l'état est oublié, pour qu'une réactivation renvoie
    /// tout. Les fiches restent dans iCloud et sur les autres appareils.
    func arreter() {
        arretee = true
        moteur.state.remove(pendingRecordZoneChanges: moteur.state.pendingRecordZoneChanges)
        etat = Etat()
        fileEcriture.async { [fichierEtat] in try? FileManager.default.removeItem(at: fichierEtat) }
    }

    // MARK: - CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await MainActor.run { traiter(event) }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        await MainActor.run { prochainLot(context) }
    }

    @MainActor
    private func traiter(_ event: CKSyncEngine.Event) {
        guard !arretee else { return }
        switch event {
        case .stateUpdate(let maj):
            etat.moteur = maj.stateSerialization
            enregistrerEtat()

        case .accountChange(let changement):
            switch changement.changeType {
            case .signIn:
                toutEnvoyer()
            case .switchAccounts:
                // Les fiches de l'ancien compte ne disent rien au nouveau.
                etat.champsSysteme = [:]
                toutEnvoyer()
            case .signOut:
                etat.champsSysteme = [:]
                enregistrerEtat()
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changements):
            for suppression in changements.deletions where suppression.zoneID == Self.zoneID {
                etat.champsSysteme = [:]
                switch suppression.reason {
                case .encryptedDataReset:
                    // Le trousseau iCloud a été réinitialisé : les fiches
                    // chiffrées sont perdues là-haut, l'appareil les renvoie.
                    toutEnvoyer()
                default:
                    // Effacées depuis les réglages iCloud : l'historique local
                    // reste, et ne repart pas de lui-même.
                    moteur.state.remove(pendingRecordZoneChanges: moteur.state.pendingRecordZoneChanges)
                }
            }
            enregistrerEtat()

        case .fetchedRecordZoneChanges(let changements):
            for modification in changements.modifications {
                recevoir(modification.record)
            }
            for suppression in changements.deletions {
                guard let cardID = Self.cardID(suppression.recordID) else { continue }
                etat.champsSysteme[suppression.recordID.recordName] = nil
                historique?.retirerDepuisICloud(cardID)
            }
            enregistrerEtat()

        case .sentRecordZoneChanges(let envois):
            for fiche in envois.savedRecords {
                retenirChampsSysteme(fiche)
            }
            for echec in envois.failedRecordSaves {
                let id = echec.record.recordID
                switch echec.error.code {
                case .serverRecordChanged:
                    // Un autre appareil est passé avant : sa version se fond
                    // dans la nôtre, qui repart avec ses champs système.
                    if let serveur = echec.error.serverRecord { recevoir(serveur) }
                    moteur.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
                case .zoneNotFound:
                    etat.champsSysteme[id.recordName] = nil
                    moteur.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                    moteur.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
                case .unknownItem:
                    etat.champsSysteme[id.recordName] = nil
                    moteur.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
                default:
                    // Réseau, quota, limite de débit : le moteur réessaie seul.
                    print("iCloud : \(id.recordName) non envoyée : \(echec.error.localizedDescription)")
                }
            }
            for id in envois.deletedRecordIDs {
                etat.champsSysteme[id.recordName] = nil
            }
            enregistrerEtat()

        default:
            break
        }
    }

    /// Les fiches qui attendent, construites depuis l'historique tel qu'il est
    /// à l'instant d'envoyer. Une carte effacée entre-temps n'a plus rien à
    /// envoyer.
    @MainActor
    private func prochainLot(_ contexte: CKSyncEngine.SendChangesContext) -> CKSyncEngine.RecordZoneChangeBatch? {
        guard !arretee else { return nil }
        let enAttente = moteur.state.pendingRecordZoneChanges.filter { contexte.options.scope.contains($0) }
        var aEnvoyer: [CKRecord] = []
        var aSupprimer: [CKRecord.ID] = []
        var oublies: [CKSyncEngine.PendingRecordZoneChange] = []
        // Une fiche porte toutes les validations de sa carte : par petits lots,
        // pour rester sous la taille d'une requête.
        var taille = 0

        for changement in enAttente {
            guard aEnvoyer.count + aSupprimer.count < 100, taille < 1_500_000 else { break }
            switch changement {
            case .saveRecord(let id):
                guard let cardID = Self.cardID(id),
                      let fiche = historique?.history.first(where: { $0.cardID == cardID }) else {
                    oublies.append(changement)
                    continue
                }
                let record = ficheCloud(id)
                Self.remplir(record, depuis: fiche)
                taille += [fiche.envData, fiche.contractsData, fiche.eventsData, fiche.specialEventsData]
                    .reduce(0) { $0 + ($1?.count ?? 0) }
                aEnvoyer.append(record)
            case .deleteRecord(let id):
                aSupprimer.append(id)
            @unknown default:
                break
            }
        }
        if !oublies.isEmpty { moteur.state.remove(pendingRecordZoneChanges: oublies) }
        guard !aEnvoyer.isEmpty || !aSupprimer.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: aEnvoyer, recordIDsToDelete: aSupprimer)
    }

    // MARK: - Fiches

    /// Une fiche venue d'iCloud : elle se fond dans l'historique, et repart si
    /// l'appareil en savait plus qu'elle.
    @MainActor
    private func recevoir(_ record: CKRecord) {
        guard record.recordType == Self.typeFiche,
              let cardID = Self.cardID(record.recordID) else { return }
        retenirChampsSysteme(record)
        guard let distante = Self.fiche(record, cardID: cardID),
              let historique else { return }
        if historique.recevoir(distante) {
            moteur.state.add(pendingRecordZoneChanges: [.saveRecord(record.recordID)])
        }
    }

    /// La fiche telle qu'iCloud l'a vue en dernier, ou une neuve.
    @MainActor
    private func ficheCloud(_ id: CKRecord.ID) -> CKRecord {
        if let data = etat.champsSysteme[id.recordName],
           let lecteur = try? NSKeyedUnarchiver(forReadingFrom: data) {
            lecteur.requiresSecureCoding = true
            if let record = CKRecord(coder: lecteur), record.recordID == id { return record }
        }
        return CKRecord(recordType: Self.typeFiche, recordID: id)
    }

    @MainActor
    private func retenirChampsSysteme(_ record: CKRecord) {
        let archiveur = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiveur)
        archiveur.finishEncoding()
        etat.champsSysteme[record.recordID.recordName] = archiveur.encodedData
    }

    private static func remplir(_ record: CKRecord, depuis fiche: ScanRecord) {
        let v = record.encryptedValues
        v["date"] = fiche.date
        v["modifie"] = fiche.modifie
        v["nickname"] = fiche.nickname
        v["imageName"] = fiche.imageName
        v["isPinned"] = fiche.isPinned
        v["icc"] = fiche.iccData
        v["env"] = fiche.envData
        v["contracts"] = fiche.contractsData
        v["events"] = fiche.eventsData
        v["specialEvents"] = fiche.specialEventsData
    }

    private static func fiche(_ record: CKRecord, cardID: UInt64) -> ScanRecord? {
        let v = record.encryptedValues
        guard let date: Date = v["date"] else { return nil }
        var fiche = ScanRecord(
            id: UUID(),
            date: date,
            nickname: v["nickname"],
            imageName: v["imageName"],
            isPinned: v["isPinned"] ?? false,
            cardID: cardID,
            iccData: v["icc"],
            envData: v["env"],
            contractsData: v["contracts"],
            eventsData: v["events"],
            specialEventsData: v["specialEvents"]
        )
        fiche.modifie = v["modifie"]
        return fiche
    }

    // MARK: - Outils

    /// La zone, et une fiche par carte connue.
    @MainActor
    private func toutEnvoyer() {
        moteur.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        let cartes = (historique?.history ?? []).map(\.cardID).filter(Self.synchronisable)
        moteur.state.add(pendingRecordZoneChanges: cartes.map { .saveRecord(Self.recordID($0)) })
        enregistrerEtat()
    }

    @MainActor
    private func enregistrerEtat() {
        guard !arretee, let data = try? JSONEncoder().encode(etat) else { return }
        fileEcriture.async { [fichierEtat] in try? data.write(to: fichierEtat, options: .atomic) }
    }

    /// La carte de démonstration reste sur l'appareil qui l'a montrée.
    private static func synchronisable(_ cardID: UInt64) -> Bool {
        cardID != CarteDeDemo.cardID
    }

    private static func recordID(_ cardID: UInt64) -> CKRecord.ID {
        CKRecord.ID(recordName: "\(prefixe)\(cardID)", zoneID: zoneID)
    }

    private static func cardID(_ id: CKRecord.ID) -> UInt64? {
        guard id.zoneID == zoneID, id.recordName.hasPrefix(prefixe) else { return nil }
        return UInt64(id.recordName.dropFirst(prefixe.count))
    }
}
