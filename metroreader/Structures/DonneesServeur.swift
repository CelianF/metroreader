//
//  DonneesServeur.swift
//  metroreader
//

import CryptoKit
import Foundation


/// Les tables que le serveur change sans mise à jour de l'app : un prix, un
/// forfait, une correction, ou n'importe quel fichier de Data.
///
/// Ce sont les « patchs officiels », reçus par tous, partage des arrêts ou non :
/// on n'y envoie rien de soi. Un réglage les refuse, et rien ne se télécharge.
///
/// Reçue, une table remplace en bloc celle du bundle, qui reste le secours. Les tables ne se lisent qu'une fois,
/// une version reçue sert donc au lancement suivant.
enum DonneesServeur {
    static let settingKey = "patchsOfficiels"

    /// Allumé d'origine : `bool(forKey:)` lirait « non » tant qu'on n'y a pas touché.
    static var actif: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    /// Le dernier patch reçu, tel que le serveur le numérote.
    struct Patch: Codable {
        let numero: Int
        /// « 2026-12-22 »
        let date: String

        /// « Patch 3 · 22 décembre 2026 »
        var libelle: String {
            guard let jour = try? Date(date, strategy: .iso8601.year().month().day()) else { return "Patch \(numero)" }
            // Lue à minuit UTC : affichée à la même heure, elle ne recule pas d'un jour.
            var format = Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "fr_FR"))
            format.timeZone = .gmt
            return "Patch \(numero) · \(jour.formatted(format))"
        }
    }

    static let patchKey = "patchOfficielRecu"

    static var patch: Patch? {
        guard actif, let data = UserDefaults.standard.data(forKey: patchKey) else { return nil }
        return try? JSONDecoder().decode(Patch.self, from: data)
    }

    /// Des tables ont changé depuis le lancement : elles serviront au prochain.
    nonisolated(unsafe) private(set) static var enAttente = false

    private struct Reponse: Decodable {
        let patch: Patch?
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
                enAttente = true
            }
        } catch { return false }
        // Une table retirée du serveur rend la main à celle du bundle.
        for nom in connues.keys where !reponse.noms.contains(nom) {
            if (try? FileManager.default.removeItem(at: url(nom))) != nil { enAttente = true }
        }
        // En dernier : c'est lui qui fait se redessiner les Réglages.
        UserDefaults.standard.set(try? JSONEncoder().encode(reponse.patch), forKey: patchKey)
        return true
    }

    static func effacer() {
        try? FileManager.default.removeItem(at: dossier)
        UserDefaults.standard.removeObject(forKey: patchKey)
    }
}
