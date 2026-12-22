//
//  ArretsCommunaute.swift
//  metroreader
//

import Foundation


/// Un arrêt nommé par d'autres utilisateurs, tel que le serveur le publie.
struct ArretCommunaute: Decodable, Equatable {
    enum Etat: String, Decodable {
        /// Un seul appareil l'a dit : affiché tout de suite, et signalé comme tel.
        case aConfirmer = "a_confirmer"
        /// Plusieurs appareils sont d'accord.
        case confirme
        /// Les avis divergent sans gagnant net : `noms` porte les prétendants.
        case conteste
        /// La modération a choisi.
        case tranche
    }

    let exploitant: Int
    let mode: String
    let ligne: String?
    let course: Int?
    let code: Int
    let etat: Etat
    let voix: Int
    let nom: String?
    let noms: [String]?
    let lat: Double?
    let lon: Double?

    enum CodingKeys: String, CodingKey {
        case exploitant = "e", mode = "m", ligne = "l", course = "c", code = "k"
        case etat, voix, nom, noms, lat, lon
    }

    var station: NavigoStationInfo? {
        nom.map {
            NavigoStationInfo(name: $0, provider_id: exploitant, line_id: nil, location_id: code,
                              mode: mode, lat: lat ?? 0, lon: lon ?? 0)
        }
    }

    /// « à confirmer · 1 avis »
    var libelle: String {
        let avis = "\(voix) avis"
        switch etat {
        case .aConfirmer: return "à confirmer · \(avis)"
        case .confirme: return "confirmé · \(avis)"
        case .conteste: return "avis partagés"
        case .tranche: return "vérifié"
        }
    }
}


/// Les arrêts de la communauté, gardés sur l'iPhone.
///
/// Le fichier se télécharge entier : le serveur ne sait pas quels arrêts on
/// consulte. Ils passent après tout le reste — référentiel, saisies,
/// corrections livrées —, et ne servent que si le partage est accepté.
final class ArretsCommunaute {
    static let shared = ArretsCommunaute()

    private struct Fichier: Decodable {
        let version: Int
        let arrets: [ArretCommunaute]
    }

    // L'historique se résout aussi hors du fil principal.
    private let verrou = NSLock()
    private var index: [CleReseau: [ArretCommunaute]] = [:]

    private static let url: URL = {
        let dossier = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        return dossier.appendingPathComponent("arrets-communaute.json")
    }()

    private init() {
        guard PartageArrets.actif, let data = try? Data(contentsOf: Self.url) else { return }
        index = Self.indexer(data) ?? [:]
    }

    private static func indexer(_ data: Data) -> [CleReseau: [ArretCommunaute]]? {
        guard let lu = try? JSONDecoder().decode(Fichier.self, from: data), lu.version == 1 else { return nil }
        return Dictionary(grouping: lu.arrets) {
            CleReseau(exploitant: $0.exploitant, numero: $0.code, mode: $0.mode)
        }
    }

    var existe: Bool { FileManager.default.fileExists(atPath: Self.url.path) }

    /// Combien d'arrêts sont chargés.
    var nombre: Int { verrou.withLock { index.values.reduce(0) { $0 + $1.count } } }

    /// Remplace la table. Faux quand le fichier reçu ne se lit pas : on garde l'ancienne.
    func remplacer(par data: Data) -> Bool {
        guard let neuf = Self.indexer(data) else { return false }
        try? data.write(to: Self.url, options: .atomic)
        verrou.withLock { index = neuf }
        return true
    }

    func effacer() {
        try? FileManager.default.removeItem(at: Self.url)
        verrou.withLock { index = [:] }
    }

    /// Ce que la communauté dit de ce code. Sur un bus ou un tram, il ne vaut
    /// que pour la ligne annoncée, comme partout ailleurs.
    func find(_ provider: Int, _ location: Int, _ mode: String, course: Int?) -> ArretCommunaute? {
        let mode = mode == "RER" ? "Train" : mode
        let trouves = verrou.withLock { index[CleReseau(exploitant: provider, numero: location, mode: mode)] } ?? []
        guard !trouves.isEmpty, NavigoStations.numeroteParLigne(mode) else { return trouves.first }
        guard let course else { return nil }
        let ligne = PartageArrets.ligne(provider, course, mode)
        return trouves.first { $0.ligne != nil && $0.ligne == ligne }
            ?? trouves.first { $0.ligne == nil && $0.course == course }
    }
}
