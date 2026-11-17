//
//  ChampsBruts.swift
//  metroreader
//

import SwiftUI

/// Un champ tel que la carte l'écrit : son nom EN1545 et ses bits.
struct ChampBrut {
    let nom: String
    let bits: String
    /// Ce que la valeur veut dire, quand le champ se découpe en parties lisibles
    var sens: String? = nil
}

/// Le code d'événement n'est lisible qu'en deux : le mode (quartet haut) et la
/// transition (quartet bas). « 49 » devient « mode 3 · Métro » et « transition
/// 1 · Entrée », comme la carte les assemble.
private func champsDuCodeEvenement(_ bits: String) -> [ChampBrut] {
    guard bits.count == 8,
          let mode = Int(bits.prefix(4), radix: 2),
          let transition = Int(bits.suffix(4), radix: 2) else {
        return [ChampBrut(nom: "EventCode", bits: bits)]
    }
    return [
        ChampBrut(nom: "EventCode · mode", bits: String(bits.prefix(4)),
                  sens: ModeTransport.parCode[mode].rawValue),
        ChampBrut(nom: "EventCode · transition", bits: String(bits.suffix(4)),
                  sens: transitionsParCode[transition]),
    ]
}

/// Tous les champs d'une structure lue sur la carte : d'abord ceux que sa
/// définition EN1545 décrit, dans l'ordre où elle les range, puis ce que la
/// lecture y a ajouté — les compteurs d'un contrat, son emplacement, l'entrée de
/// la liste qui le désigne. Les clés `exclues` ne s'y lisent pas : la copie du
/// titre payé qu'une validation garde est un contrat, pas un de ses champs.
func champsBruts(_ info: [String: Any], structure: EN1545Element, exclues: Set<String> = []) -> [ChampBrut] {
    var champs: [ChampBrut] = []
    var decrits = Set<String>()

    func parcourir(_ niveau: [String: Any], _ element: EN1545Element, _ chemin: String) {
        for sous in element.subfields ?? [] {
            if sous.field_type == FieldType.Final {
                guard let bits = niveau[sous.name] as? String else { continue }
                if sous.name == "EventCode" {
                    champs += champsDuCodeEvenement(bits)
                } else {
                    champs.append(ChampBrut(nom: sous.name, bits: bits))
                }
                decrits.insert(chemin + sous.name)
            } else if let imbrique = niveau[sous.name] as? [String: Any] {
                parcourir(imbrique, sous, chemin + sous.name + "/")
            }
        }
    }

    func reste(_ niveau: [String: Any], _ chemin: String) {
        for cle in niveau.keys.sorted() where !exclues.contains(cle) {
            if let bits = niveau[cle] as? String {
                if !decrits.contains(chemin + cle) { champs.append(ChampBrut(nom: cle, bits: bits)) }
            } else if let imbrique = niveau[cle] as? [String: Any] {
                reste(imbrique, chemin + cle + "/")
            }
        }
    }

    parcourir(info, structure, "")
    reste(info, "")
    return champs
}

/// « Tous les champs », en bas d'une fiche quand les données brutes sont
/// affichées : chaque champ, sa valeur dans la base choisie et sa longueur. La
/// fiche n'en traduit qu'une partie ; les autres sont ceux qu'on cherche à
/// comprendre.
struct SectionChampsBruts: View {
    let champs: [ChampBrut]
    let base: BaseBrute

    var body: some View {
        Section {
            ForEach(Array(champs.enumerated()), id: \.offset) { _, champ in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(champ.nom)
                        .font(.caption.monospaced())
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(valeur(champ))
                            .font(.caption.monospaced())
                            .multilineTextAlignment(.trailing)
                        if let sens = champ.sens {
                            Text(sens)
                                .font(.caption2)
                        }
                        Text("\(champ.bits.count) bits")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Tous les champs")
        }
    }

    private func valeur(_ champ: ChampBrut) -> String {
        (base == .hexadecimal ? hexadecimal(champ.bits) : decimal(champ.bits)) ?? "—"
    }
}
