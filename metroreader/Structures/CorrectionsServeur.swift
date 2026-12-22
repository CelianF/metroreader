//
//  CorrectionsServeur.swift
//  metroreader
//

import Foundation


/// Les corrections livrées — arrêts, lignes, portes —, telles que le serveur les
/// tient à jour entre deux versions de l'app.
///
/// Elles remplacent en bloc celles du bundle, qui restent le secours : partage
/// refusé, rien ne se télécharge, et l'app garde les noms qu'elle embarque. Les
/// tables ne se lisent qu'une fois ; une version reçue sert au lancement suivant.
enum CorrectionsServeur {
    struct Fichier: Decodable {
        let version: Int
        let arrets: [ShippedStop]
        let lignes: [LineCorrection]
        let portes: [ShippedGate]
    }

    private static let url = URL.applicationSupportDirectory.appendingPathComponent("corrections-serveur.json")

    /// Nil tant que rien n'est reçu, ou partage éteint.
    static let fichier: Fichier? = {
        guard PartageArrets.actif, let data = try? Data(contentsOf: url) else { return nil }
        return decoder(data)
    }()

    static var existe: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Une table vide trahit un fichier abîmé : mieux vaut celles du bundle.
    private static func decoder(_ data: Data) -> Fichier? {
        guard let lu = try? JSONDecoder().decode(Fichier.self, from: data), lu.version == 1,
              !lu.arrets.isEmpty, !lu.lignes.isEmpty, !lu.portes.isEmpty else { return nil }
        return lu
    }

    /// Faux quand le fichier reçu ne se lit pas : on garde l'ancien.
    static func remplacer(par data: Data) -> Bool {
        guard decoder(data) != nil else { return false }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func effacer() { try? FileManager.default.removeItem(at: url) }
}
