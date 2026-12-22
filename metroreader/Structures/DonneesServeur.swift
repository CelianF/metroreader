//
//  DonneesServeur.swift
//  metroreader
//

import CryptoKit
import Foundation


/// Les tables que le serveur change sans mise à jour de l'app : un prix, un
/// forfait, une correction, ou n'importe quel fichier de Data.
///
/// Ce sont les « patchs officiels ». Le partage des arrêts les reçoit d'office ;
/// sans lui, un réglage à part les accepte seuls, et n'envoie rien. Refusés,
/// rien ne se télécharge.
///
/// Reçue, une table remplace en bloc celle du bundle, qui reste le secours. Les tables ne se lisent qu'une fois,
/// une version reçue sert donc au lancement suivant.
enum DonneesServeur {
    static let settingKey = "patchsOfficiels"

    /// Tant qu'on n'y a pas touché, le réglage suit la réponse au partage : un
    /// « non, rien du tout » vaut aussi pour les patchs.
    static var actif: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? PartageArrets.actif
    }

    /// Les tables reçues, qui remplacent celles de l'app.
    static var recues: [String] {
        guard actif else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: dossier.path)) ?? [])
            .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    }

    private struct Reponse: Decodable {
        let version: Int
        /// Toutes les tables que le serveur tient, y compris celles qu'on a déjà.
        let noms: [String]
        /// Le texte de celles qui diffèrent des nôtres.
        let tables: [String: String]
    }

    private static let dossier = URL.applicationSupportDirectory
        .appendingPathComponent("donnees-serveur", isDirectory: true)

    private static func url(_ nom: String) -> URL { dossier.appendingPathComponent("\(nom).json") }

    /// La table reçue, si les patchs sont acceptés.
    static func lire(_ nom: String) -> Data? {
        actif ? try? Data(contentsOf: url(nom)) : nil
    }

    /// Les tables de l'app, seules que le serveur puisse remplacer : un nom
    /// inconnu ne s'écrit nulle part.
    private static var duBundle: [String: URL] {
        Dictionary((Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .map { ($0.deletingPathExtension().lastPathComponent, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// L'empreinte de chaque table en service : le serveur ne renvoie que ce qui
    /// en diffère, donc rien la plupart du temps.
    static func empreintes() -> [String: String] {
        duBundle.reduce(into: [:]) { empreintes, table in
            guard let data = (try? Data(contentsOf: url(table.key))) ?? (try? Data(contentsOf: table.value)) else { return }
            empreintes[table.key] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Range ce que le serveur a renvoyé. Faux quand la réponse ne se lit pas.
    static func ranger(_ data: Data) -> Bool {
        guard let reponse = try? JSONDecoder().decode(Reponse.self, from: data), reponse.version == 1 else { return false }
        let connues = duBundle
        do {
            try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
            for (nom, texte) in reponse.tables where connues[nom] != nil {
                try Data(texte.utf8).write(to: url(nom), options: .atomic)
            }
        } catch { return false }
        // Une table retirée du serveur rend la main à celle du bundle.
        for nom in connues.keys where !reponse.noms.contains(nom) {
            try? FileManager.default.removeItem(at: url(nom))
        }
        return true
    }

    static func effacer() { try? FileManager.default.removeItem(at: dossier) }
}
