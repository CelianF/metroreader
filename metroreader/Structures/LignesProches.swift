//
//  LignesProches.swift
//  metroreader
//

import Foundation
import CoreLocation


/// Les lignes qu'on a pu prendre là où l'on a scanné.
///
/// Quand la carte annonce un numéro de course que le référentiel ne nomme pas
/// chez cet exploitant, la ligne existe presque toujours ailleurs dans le
/// référentiel — la 399 y figure chez un autre exploitant, sous le même nom.
/// La position relevée au scan réduit les deux mille lignes de la région à la
/// poignée qui passe à moins de 400 m, et le numéro annoncé désigne alors
/// celle qu'on a prise.
enum LignesProches {

    struct Proposition: Identifiable {
        let ligne: NavigoLineInfo
        let distance: CLLocationDistance
        /// Son nom est le numéro de course annoncé : c'est presque sûrement elle.
        let porteLeNumero: Bool

        var id: String { ligne.public_id }
    }

    /// Une ligne par identifiant IDFM : le référentiel la répète pour chaque
    /// exploitant qui la dessert.
    private static let parIdentifiant: [String: NavigoLineInfo] =
        Dictionary(NavigoLines.allLines.map { ($0.public_id, $0) }, uniquingKeysWith: { premiere, _ in premiere })

    /// Le dernier calcul : la fiche se redessine souvent, la position et la
    /// course ne changent pas entre deux rendus.
    private static var dernier: (cle: String, resultat: [Proposition])?

    /// Les lignes du même mode autour de la position, la plus probable en tête :
    /// celle qui porte le numéro annoncé, puis la plus proche. Une ligne d'un
    /// autre mode ne vaut que si le mode n'en donne aucune — le valideur sait
    /// au moins s'il est dans un bus ou dans un tram.
    static func autour(_ position: CLLocationCoordinate2D, mode: String, routeNumber: Int?,
                       within radius: CLLocationDistance = 400, limit: Int = 12) -> [Proposition] {
        let cle = "\(position.latitude)|\(position.longitude)|\(mode)|\(routeNumber ?? -1)|\(radius)"
        if let dernier, dernier.cle == cle { return dernier.resultat }

        let numero = routeNumber.map(String.init)
        let toutes = LineStops.lignesAutour(position, within: radius)
            .compactMap { id, distance -> Proposition? in
                guard let ligne = parIdentifiant[id] else { return nil }
                return Proposition(ligne: ligne, distance: distance,
                                   porteLeNumero: numero.map { Self.memeNom(ligne.name, $0) } ?? false)
            }
        let duMode = toutes.filter { $0.ligne.mode == mode }
        let resultat = (duMode.isEmpty ? toutes : duMode)
            .sorted { a, b in
                if a.porteLeNumero != b.porteLeNumero { return a.porteLeNumero }
                return a.distance < b.distance
            }
            .prefix(limit)
            .map { $0 }
        dernier = (cle, resultat)
        return resultat
    }

    /// « 399 » et la course 399, mais aussi « N122 » ou « 91-06 » pour une
    /// course qui n'en garde que les chiffres : la carte ne porte pas de lettre.
    private static func memeNom(_ nom: String, _ numero: String) -> Bool {
        if nom == numero { return true }
        let chiffres = nom.filter(\.isNumber)
        return !chiffres.isEmpty && chiffres.drop(while: { $0 == "0" }) == numero.drop(while: { $0 == "0" })
            && nom.count - chiffres.count <= 1
    }
}
