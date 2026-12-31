//
//  Remplacements.swift
//  metroreader
//

import Foundation


/// Un bus qui remplace une ligne ferrée ou un tram, tel que le référentiel
/// IDFM le déclare (« Remplacement RER B »).
///
/// La carte le valide comme un bus, et la table des lignes le nomme « B » ou
/// « Caméléon T1 » : sans cette liste, rien ne dit à l'écran quelle ligne il
/// remplace. Relevée sur « referentiel-des-lignes » au 31/12/2026, aux
/// couleurs des indices de la ligne remplacée.
struct Remplacement: Hashable {
    let mode: ModeTransport
    let ligne: String
    let fond: String
    let texte: String

    init(_ mode: ModeTransport, _ ligne: String, _ fond: String, _ texte: String) {
        self.mode = mode
        self.ligne = ligne
        self.fond = fond
        self.texte = texte
    }

    static func pour(_ publicId: String?) -> Remplacement? {
        publicId.flatMap { parLigne[$0] }
    }

    /// « RER B », « Métro 6 », « Tram T3a », « TER Normandie ».
    var ligneRemplacee: String {
        switch mode {
        case .rer:        return "RER \(ligne)"
        case .transilien: return "Transilien \(ligne)"
        case .metro:      return "Métro \(ligne)"
        case .tramway:    return "Tram \(ligne)"
        default:          return ligne
        }
    }

    /// Les trams dont la RATP assure le remplacement sous le nom de Caméléon.
    var estCameleon: Bool {
        mode == .tramway && ["T1", "T2", "T3a", "T3b", "T5", "T6", "T7", "T8"].contains(ligne)
    }

    var libelle: String { "Navette Remplacement \(ligneRemplacee)" }

    /// Ce que porte le carré de la bande, à côté du symbole du mode : le tram y
    /// perd son « T », le TER sa région. Rien pour Orlyval, qui n'a pas d'indice.
    var indice: String {
        switch mode {
        case .tramway: return String(ligne.dropFirst())
        case .ter:     return "TER"
        default:       return ligne
        }
    }

    private static let parLigne: [String: Remplacement] = [
        "C01849": .init(.rer, "A", "ff1400", "ffffff"),
        "C02442": .init(.rer, "A", "ff1400", "ffffff"),
        "C01850": .init(.rer, "B", "3c91dc", "ffffff"),
        "C02385": .init(.rer, "B", "3c91dc", "ffffff"),
        "C01851": .init(.rer, "C", "ffbe00", "000000"),
        "C01852": .init(.rer, "D", "00643c", "ffffff"),
        "C01853": .init(.rer, "E", "a0006e", "ffffff"),
        "C01842": .init(.transilien, "H", "6e491e", "ffffff"),
        "C01846": .init(.transilien, "J", "d5c900", "000000"),
        "C01844": .init(.transilien, "K", "6e6e00", "ffffff"),
        "C01847": .init(.transilien, "L", "ceadd2", "000000"),
        "C01845": .init(.transilien, "N", "00a092", "ffffff"),
        "C01841": .init(.transilien, "P", "ff5a00", "000000"),
        "C01848": .init(.transilien, "R", "f3a4ba", "000000"),
        "C01840": .init(.transilien, "U", "a50034", "ffffff"),
        "C02712": .init(.transilien, "V", "6e6e00", "ffffff"),
        "C01855": .init(.ter, "TER Bourgogne - Franche-Comté", "aaaaaa", "000000"),
        "C01856": .init(.ter, "TER Centre - Val de Loire", "aaaaaa", "000000"),
        "C02369": .init(.ter, "TER Centre - Val de Loire", "aaaaaa", "000000"),
        "C01858": .init(.ter, "TER Centre - Val de Loire", "aaaaaa", "000000"),
        "C01854": .init(.ter, "TER Grand-Est", "aaaaaa", "000000"),
        "C01862": .init(.ter, "TER Hauts-de-France", "aaaaaa", "000000"),
        "C01864": .init(.ter, "TER Hauts-de-France", "aaaaaa", "000000"),
        "C02373": .init(.ter, "TER Hauts-de-France", "aaaaaa", "000000"),
        "C01859": .init(.ter, "TER Normandie", "aaaaaa", "000000"),
        "C02371": .init(.ter, "TER Normandie", "aaaaaa", "000000"),
        "C02376": .init(.ter, "TER Normandie", "aaaaaa", "000000"),
        "C02310": .init(.metro, "1", "ffbe00", "000000"),
        "C02483": .init(.metro, "10", "dc9600", "000000"),
        "C02531": .init(.metro, "11", "6e491e", "ffffff"),
        "C02471": .init(.metro, "12", "00643c", "ffffff"),
        "C02534": .init(.metro, "13", "82c8e6", "000000"),
        "C02494": .init(.metro, "14", "640082", "ffffff"),
        "C02527": .init(.metro, "2", "0055c8", "ffffff"),
        "C02492": .init(.metro, "3", "6e6e00", "ffffff"),
        "C02573": .init(.metro, "3B", "82c8e6", "000000"),
        "C02514": .init(.metro, "4", "a0006e", "ffffff"),
        "C02532": .init(.metro, "5", "ff5a00", "000000"),
        "C02268": .init(.metro, "6", "82dc73", "000000"),
        "C02475": .init(.metro, "7", "ff82b4", "000000"),
        "C02590": .init(.metro, "7B", "82dc73", "000000"),
        "C02533": .init(.metro, "8", "d282be", "000000"),
        "C02512": .init(.metro, "9", "d2d200", "000000"),
        "C02404": .init(.tramway, "T1", "0055c8", "ffffff"),
        "C02790": .init(.tramway, "T10", "6e6e00", "ffffff"),
        "C02019": .init(.tramway, "T11", "ff5a00", "000000"),
        "C02597": .init(.tramway, "T12", "a50034", "ffffff"),
        "C02469": .init(.tramway, "T13", "6e491e", "ffffff"),
        "C02733": .init(.tramway, "T14", "00a092", "ffffff"),
        "C02405": .init(.tramway, "T2", "a0006e", "ffffff"),
        "C02406": .init(.tramway, "T3a", "ff5a00", "000000"),
        "C02407": .init(.tramway, "T3b", "00643c", "ffffff"),
        "C01683": .init(.tramway, "T4", "dc9600", "000000"),
        "C02408": .init(.tramway, "T5", "640082", "ffffff"),
        "C02409": .init(.tramway, "T6", "ff1400", "ffffff"),
        "C02410": .init(.tramway, "T7", "6e491e", "ffffff"),
        "C02411": .init(.tramway, "T8", "6e6e00", "ffffff"),
        "C02525": .init(.train, "Orlyval", "5ec5ed", "ffffff"),
    ]
}
