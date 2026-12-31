//
//  BandeRemplacement.swift
//  metroreader
//

import SwiftUI


/// La bande des bus de remplacement, comme sur les affiches en gare : « BUS »,
/// le symbole du mode et l'indice de la ligne, sur la couleur de celle-ci.
struct BandeRemplacement: View {
    let remplacement: Remplacement
    /// Une seule taille, celle des listes, même à côté de grandes pastilles.
    private let taille: CGFloat = 25

    private var fond: Color { Color(hex: remplacement.fond) }
    private var encre: Color { Color(hex: remplacement.texte) }

    var body: some View {
        HStack(spacing: taille / 6) {
            Text("BUS")
                .font(.system(size: taille * 0.72, weight: .heavy))
            if remplacement.mode == .train {
                // Orlyval n'a ni numéro ni symbole à lui : son nom suffit.
                Text(remplacement.ligne.uppercased())
                    .font(.system(size: taille * 0.55, weight: .bold))
            } else {
                // Le caméléon prend la place du symbole tram.
                if let symbole = remplacement.estCameleon ? "mode_cameleon" : remplacement.mode.pictogramme {
                    Image(symbole)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: taille * 0.72, height: taille * 0.72)
                }
                carre
            }
        }
        .foregroundStyle(encre)
        .padding(.horizontal, taille / 6)
        .frame(height: taille)
        .background(fond, in: RoundedRectangle(cornerRadius: taille / 4))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(remplacement.libelle)
    }

    /// L'indice en réserve : un carré (un rond pour le métro) de la couleur du
    /// texte, la lettre de celle de la bande.
    private var carre: some View {
        let cote = taille * 0.72
        return Text(remplacement.indice)
            .font(.system(size: cote * (remplacement.indice.count > 1 ? 0.55 : 0.78), weight: .heavy))
            .foregroundStyle(fond)
            .padding(.horizontal, remplacement.indice.count > 1 ? cote * 0.1 : 0)
            .frame(minWidth: cote, minHeight: cote)
            .background(encre, in: RoundedRectangle(cornerRadius: remplacement.mode == .metro ? cote / 2 : cote / 4))
    }
}

#Preview {
    VStack(alignment: .leading) {
        ForEach(["C02385", "C01851", "C02268", "C02406", "C01846", "C02371", "C02525"], id: \.self) { id in
            if let remplacement = Remplacement.pour(id) {
                BandeRemplacement(remplacement: remplacement)
            }
        }
    }
}
