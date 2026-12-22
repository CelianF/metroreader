//
//  AvisCommunaute.swift
//  metroreader
//

import SwiftUI


/// Sous un arrêt nommé par la communauté : d'où vient ce nom, et de quoi le
/// confirmer, le corriger ou le signaler. Un avis de plus fait monter la
/// confiance ; un avis contraire ouvre le débat.
struct AvisCommunaute: View {
    let arret: ArretCommunaute
    let confirmer: () -> Void
    let corriger: () -> Void

    @State private var signale = false

    var body: some View {
        VStack(spacing: 12) {
            Label("Communauté, \(arret.libelle)", systemImage: "person.2.fill")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let noms = arret.noms, arret.nom == nil {
                Text(noms.joined(separator: " ou "))
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                if arret.nom != nil {
                    Button(action: confirmer) {
                        Text("C'est le bon")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button(action: corriger) {
                    Text(arret.nom == nil ? "Choisir" : "Corriger")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            if arret.nom != nil {
                Button(signale ? "Signalé, merci" : "Signaler ce nom") {
                    Task { signale = await PartageArrets.shared.signaler(arret) }
                }
                .font(.caption)
                .buttonStyle(.borderless)
                .disabled(signale)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.10)))
        .padding(.top, 6)
    }
}


/// Les tables que le serveur corrige, reçues avec ou sans le partage.
struct PatchsOfficielsSection: View {
    // Allumé d'origine, comme le lit `DonneesServeur.actif`.
    @AppStorage(DonneesServeur.settingKey) private var actif = true
    // Lu pour se redessiner à la réception d'un patch.
    @AppStorage(DonneesServeur.patchKey) private var recu: Data?

    var body: some View {
        Section {
            Toggle(isOn: $actif) {
                Label("Patchs officiels", systemImage: "checkmark.arrow.trianglehead.counterclockwise")
            }
            .onChange(of: actif) { appliquer() }

            if actif {
                LabeledContent("Version") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(recu == nil ? "Aucun patch reçu" : DonneesServeur.patch?.libelle ?? "Aucun patch reçu")
                        if recu != nil, DonneesServeur.enAttente {
                            Text("S'applique au prochain lancement")
                                .font(.caption)
                        }
                    }
                }
            }
        } footer: {
            Text("Reçoit les corrections, prix et forfaits publiés par les développeurs, sans attendre une mise à jour de l'app. Rien de toi ne part. Un patch s'applique au lancement suivant.")
        }
    }

    private func appliquer() {
        Task {
            await PartageArrets.shared.oublierLesPatchsRefuses()
            await PartageArrets.shared.synchroniser()
        }
    }
}


/// La section des Réglages.
struct PartageArretsSection: View {
    @AppStorage(PartageArrets.settingKey) private var actif = false
    @AppStorage(PartageArrets.banniKey) private var banni = false
    @AppStorage(PartageArrets.nombreKey) private var nombre = 0
    /// Prévenu quand la liste de la communauté arrive ou s'efface.
    @ObservedObject private var journal = ManualEntries.shared
    @State private var confirmation = false
    @State private var retraitEnCours = false
    @State private var echec = false

    var body: some View {
        Section {
            Toggle(isOn: $actif) {
                Label("Partage communautaire", systemImage: "person.2")
            }
            .onChange(of: actif) { _, allume in
                // Le choix est fait : l'écran de mise à jour n'a plus à le demander.
                UserDefaults.standard.set(true, forKey: PartageArrets.demandeKey)
                // Rallumer redemande au serveur, qui a pu lever un blocage.
                if allume { banni = false }
                Task {
                    if allume { await PartageArrets.shared.synchroniser() }
                    else { await PartageArrets.shared.eteindre() }
                }
            }

            if actif {
                LabeledContent("Arrêts reçus", value: ArretsCommunaute.shared.nombre.formatted())
            }

            if banni {
                Label("Tes envois ont été bloqués par la modération.", systemImage: "hand.raised")
                    .foregroundStyle(.orange)
            }

            if nombre > 0 {
                Button(role: .destructive) { confirmation = true } label: {
                    Label("Retirer mes arrêts partagés (\(nombre))", systemImage: "trash")
                        .foregroundStyle(.red)
                }
                .disabled(retraitEnCours)
            }
        } footer: {
            Text("""
            Envoie les arrêts que tu nommes et reçoit ceux des autres. Partent le nom, la ligne, le code et l'exploitant de l'arrêt, comment tu l'as choisi, et si le GPS le confirmait. Jamais ta carte, tes horaires ni ta position.

            C'est anonyme, et la base est chiffrée. Le serveur ne garde aucun lien lisible entre tes arrêts. En cas de spam, une clé gardée hors du serveur permet de retirer tous les envois d'un même appareil.

            La liste ne se consulte pas sur le web : seule l'app la reçoit, chez ceux qui partagent aussi. Noms sous licence ODbL.
            """)
        }
        .confirmationDialog("Retirer tes arrêts du serveur ?", isPresented: $confirmation, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) {
                retraitEnCours = true
                Task {
                    // Partage encore allumé, tout repartirait à la prochaine ouverture.
                    actif = false
                    echec = !(await PartageArrets.shared.retirerTout())
                    retraitEnCours = false
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le partage s'éteint aussi. Tes saisies restent sur ton iPhone.")
        }
        .alert("Retrait en attente", isPresented: $echec) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Le serveur n'a pas répondu. L'app réessaiera à sa prochaine ouverture.")
        }
    }
}
