//
//  SignalerProblemeView.swift
//  metroreader
//

#if os(iOS)
import PhotosUI
import SwiftUI


/// Les problèmes qu'on rencontre le plus. Le serveur connaît la même liste.
enum SorteDeProbleme: String, CaseIterable, Identifiable {
    case arret, ligne, correspondance, titre, validite, lecture, visuel, donnee, bug, idee, autre

    var id: Self { self }

    var libelle: String {
        switch self {
        case .arret:          return "Mauvais arrêt"
        case .ligne:          return "Mauvaise ligne"
        case .correspondance: return "Correspondance ou trajet"
        case .titre:          return "Forfait ou prix"
        case .validite:       return "Validité ou timer"
        case .lecture:        return "Lecture de la carte"
        case .visuel:         return "Visuel de la carte"
        case .donnee:         return "Donnée manquante"
        case .bug:            return "Bug ou plantage"
        case .idee:           return "Idée"
        case .autre:          return "Autre"
        }
    }

    var icone: String {
        switch self {
        case .arret:          return "mappin.slash"
        case .ligne:          return "bus"
        case .correspondance: return "arrow.triangle.swap"
        case .titre:          return "ticket"
        case .validite:       return "timer"
        case .lecture:        return "wave.3.forward"
        case .visuel:         return "creditcard"
        case .donnee:         return "questionmark.folder"
        case .bug:            return "ladybug"
        case .idee:           return "lightbulb"
        case .autre:          return "ellipsis.bubble"
        }
    }

    /// Ce qu'il faut dire pour que le problème se retrouve.
    var aide: String {
        switch self {
        case .arret:          return "La ligne, l'arrêt affiché, et le bon"
        case .ligne:          return "La ligne affichée, la bonne, et l'exploitant"
        case .correspondance: return "Ton trajet, ce que l'app en dit, et ce qui cloche"
        case .titre:          return "Le forfait, ce qui est affiché, et ce qui devrait l'être"
        case .validite:       return "Ce que dit le timer, et ce qu'il devrait dire"
        case .lecture:        return "Le type de carte, et ce qui se passe quand tu scannes"
        case .visuel:         return "Le visuel affiché, et celui de ta carte"
        case .donnee:         return "Ce qui manque : ligne, arrêt, exploitant…"
        case .bug:            return "Ce que tu faisais, et ce qui s'est passé"
        case .idee:           return "Ce que tu aimerais voir dans l'app"
        case .autre:          return "Dis-nous tout"
        }
    }
}


/// Une capture ou un pass, prêt à partir.
struct PieceJointe: Encodable {
    let type: String
    let contenu: Data

    /// Pour toutes les pièces d'un signalement.
    static let tailleMax = 4 * 1024 * 1024
    /// Dix pièces par message sur Discord, dont la capture.
    static let passMax = 9

    init?(pass: ScanRecord) {
        guard let data = pass.exportDataAsJSON else { return nil }
        type = "metropass"
        contenu = data
    }

    /// Réencodée et réduite : la photo y perd aussi le lieu où elle a été prise.
    init?(image data: Data) {
        guard let image = UIImage(data: data) else { return nil }
        let echelle = min(1, 2400 / max(image.size.width, image.size.height))
        let taille = CGSize(width: image.size.width * echelle, height: image.size.height * echelle)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        type = "jpg"
        contenu = UIGraphicsImageRenderer(size: taille, format: format)
            .jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: taille)) }
    }
}


/// Ce qui aide à reproduire un problème. Le formulaire le montre en entier :
/// rien ne part qu'on n'ait pu lire.
struct Environnement {
    let lignes: [(nom: String, valeur: String)]

    @MainActor
    init() {
        let info = Bundle.main.infoDictionary
        var systeme = utsname()
        uname(&systeme)
        // Dans un simulateur, uname donne le Mac.
        let modele = withUnsafeBytes(of: &systeme.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let ecran = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.bounds.size
        let reglages = UserDefaults.standard
        let ouiNon = { (oui: Bool) in oui ? "oui" : "non" }
        lignes = [
            ("Appareil", modele),
            ("Système", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"),
            ("App", "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"),
            ("Langue", Locale.preferredLanguages.first ?? "?"),
            ("Écran", ecran.map { "\(Int($0.width)) × \(Int($0.height))" } ?? "?"),
            ("Thème", UITraitCollection.current.userInterfaceStyle == .dark ? "sombre" : "clair"),
            ("Taille du texte", UIApplication.shared.preferredContentSizeCategory.rawValue
                .replacingOccurrences(of: "UICTContentSizeCategory", with: "")),
            ("Partage", ouiNon(PartageArrets.actif)),
            ("Patchs officiels", ouiNon(DonneesServeur.actif)),
            ("Tables du serveur", DonneesServeur.recues.isEmpty ? "aucune"
                : String(DonneesServeur.recues.joined(separator: ", ").prefix(60))),
            ("Historique", ouiNon(reglages.bool(forKey: HistoryManager.settingKey))),
            ("Position au scan", ouiNon(reglages.bool(forKey: LocationProvider.settingKey))),
            ("Mode debug", ouiNon(reglages.bool(forKey: ModeDebug.deverrouille))),
        ]
    }
}


/// Réglages › Signaler un problème : quelques champs, une capture ou des pass
/// si on veut, et ça part sur le Discord de l'app.
struct SignalerProblemeView: View {
    @ObservedObject var historyManager: HistoryManager

    @Environment(\.dismiss) private var dismiss
    @State private var sorte = SorteDeProbleme.arret
    @State private var texte = ""
    @State private var contact = ""
    @State private var capture: PieceJointe?
    @State private var photo: PhotosPickerItem?
    @State private var passChoisis: Set<UInt64> = []
    @State private var choixDePhoto = false
    @State private var choixDePass = false
    @State private var envoiEnCours = false
    @State private var envoye = false
    @State private var erreur: String?
    @State private var environnement: Environnement?
    @ScaledMetric(relativeTo: .title2) private var coteIcone: CGFloat = 52

    private static let texteMax = 1500

    private var pret: Bool {
        !envoiEnCours && texte.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
    }

    var body: some View {
        Form {
            Section {
                Menu {
                    Picker("Problème", selection: $sorte) {
                        ForEach(SorteDeProbleme.allCases) { sorte in
                            Label(sorte.libelle, systemImage: sorte.icone).tag(sorte)
                        }
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: sorte.icone)
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: coteIcone, height: coteIcone)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                        Text(sorte.libelle)
                            .font(.title2.bold())
                            .foregroundStyle(Color.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Problème : \(sorte.libelle)")
            }

            Section {
                HStack {
                    Button { choixDePhoto = true } label: {
                        Label(capture == nil ? "Joindre une capture" : "Capture jointe", systemImage: "photo")
                    }
                    Spacer()
                    if capture != nil { retirer("Retirer la capture") { capture = nil } }
                }

                HStack {
                    Button { choixDePass = true } label: {
                        Label(libelleDesPass, systemImage: "creditcard")
                    }
                    Spacer()
                    if !passChoisis.isEmpty { retirer("Retirer les pass") { passChoisis = [] } }
                }
            } footer: {
                if !passChoisis.isEmpty {
                    Label("Un pass joint contient son numéro, son nom, ses contrats et tous ses trajets de l'historique.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            // Deux boutons sur une ligne : sans style, la ligne les presserait tous.
            .buttonStyle(.borderless)

            Section {
                TextField(sorte.aide, text: $texte, axis: .vertical)
                    .lineLimit(5...12)
                    .onChange(of: texte) { _, neuf in
                        if neuf.count > Self.texteMax { texte = String(neuf.prefix(Self.texteMax)) }
                    }
            }

            Section {
                TextField("Ton pseudo Discord (facultatif)", text: $contact)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: contact) { _, neuf in
                        if neuf.count > 60 { contact = String(neuf.prefix(60)) }
                    }
            }

            Section {
                Button { Task { await envoyer() } } label: {
                    HStack {
                        Text("Envoyer")
                        Spacer()
                        if envoiEnCours { ProgressView() }
                    }
                }
                .disabled(!pret)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Arrive sur le Discord des développeurs. Le serveur n'en garde rien. Infos jointes :")
                    Text((environnement?.lignes ?? []).map { "\($0.nom) : \($0.valeur)" }.joined(separator: "\n"))
                }
            }
        }
        .navigationTitle("Signaler un problème")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear { environnement = Environnement() }
        .photosPicker(isPresented: $choixDePhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, choisie in
            guard let choisie else { return }
            photo = nil
            Task {
                if let data = try? await choisie.loadTransferable(type: Data.self), let piece = PieceJointe(image: data) {
                    capture = piece
                } else {
                    erreur = "Cette image ne se lit pas."
                }
            }
        }
        .sheet(isPresented: $choixDePass) {
            ChoixDesPass(historyManager: historyManager, choisis: $passChoisis)
        }
        .alert("Envoi impossible", isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(erreur ?? "")
        }
        .alert("Merci !", isPresented: $envoye) {
            Button("OK") { dismiss() }
        } message: {
            Text("Ton signalement est bien arrivé.")
        }
    }

    private var libelleDesPass: String {
        switch passChoisis.count {
        case 0:  return "Joindre un pass"
        case 1:  return "1 pass joint"
        default: return "\(passChoisis.count) pass joints"
        }
    }

    private func retirer(_ titre: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .accessibilityLabel(titre)
    }

    private func envoyer() async {
        guard pret, let environnement else { return }
        let pieces = historyManager.history.filter { passChoisis.contains($0.cardID) }.compactMap(PieceJointe.init(pass:))
            + [capture].compactMap { $0 }
        guard pieces.reduce(0, { $0 + $1.contenu.count }) <= PieceJointe.tailleMax else {
            erreur = "La capture et les pass dépassent 4 Mo. Retires-en."
            return
        }
        envoiEnCours = true
        defer { envoiEnCours = false }
        let probleme = PartageArrets.Probleme(
            sorte: sorte.rawValue, texte: texte, contact: contact,
            environnement: Dictionary(environnement.lignes.map { ($0.nom, $0.valeur) }, uniquingKeysWith: { a, _ in a }),
            fichiers: pieces)
        do {
            try await PartageArrets.shared.signaler(probleme)
            envoye = true
        } catch PartageArrets.Echec.refus(429, _) {
            erreur = "Tu as déjà envoyé plusieurs signalements. Réessaie plus tard."
        } catch PartageArrets.Echec.refus(_, "banni") {
            erreur = "Tes envois ont été bloqués par la modération."
        } catch {
            erreur = "Le serveur n'a pas répondu. Ton texte est toujours là, réessaie dans un moment."
        }
    }
}


/// L'historique, pour y cocher les pass à joindre.
private struct ChoixDesPass: View {
    @ObservedObject var historyManager: HistoryManager
    @Binding var choisis: Set<UInt64>
    @Environment(\.dismiss) private var dismiss

    private var fiches: [ScanRecord] {
        (historyManager.pinnedRecords + historyManager.unpinnedRecords).filter { $0.cardID != CarteDeDemo.cardID }
    }

    var body: some View {
        NavigationStack {
            List(fiches) { fiche in
                let choisie = choisis.contains(fiche.cardID)
                Button {
                    if choisie { choisis.remove(fiche.cardID) } else { choisis.insert(fiche.cardID) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: choisie ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(choisie ? Color.accentColor : .secondary)
                        NavigoImage(imageName: fiche.image)
                            .frame(height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fiche.displayTitle)
                                .font(.headline)
                            Text(fiche.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                .disabled(!choisie && choisis.count >= PieceJointe.passMax)
                .accessibilityAddTraits(choisie ? .isSelected : [])
            }
            .overlay {
                if fiches.isEmpty {
                    ContentUnavailableView("Aucun pass", systemImage: "clock.arrow.circlepath",
                                           description: Text("Seuls les pass de l'historique peuvent être joints. Active-le dans les Réglages, puis scanne ta carte."))
                }
            }
            .navigationTitle("Joindre un pass")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }
}
#endif
