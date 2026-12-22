//
//  SignalerProblemeView.swift
//  metroreader
//

#if os(iOS)
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers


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


/// Le fichier joint, prêt à partir.
struct PieceJointe: Encodable {
    let type: String
    let contenu: Data
    let nom: String

    static let tailleMax = 4 * 1024 * 1024
    static let types: [UTType] = [.metropass, .json, .plainText, .pdf, .image]

    enum CodingKeys: String, CodingKey { case type, contenu }

    enum Echec: LocalizedError {
        case illisible, tropGros, type

        var errorDescription: String? {
            switch self {
            case .illisible: return "Ce fichier ne se lit pas."
            case .tropGros:  return "Ce fichier dépasse 4 Mo."
            case .type:      return "Ce type de fichier ne peut pas être joint."
            }
        }
    }

    private init(type: String, contenu: Data, nom: String) {
        self.type = type
        self.contenu = contenu
        self.nom = nom
    }

    /// Réencodée et réduite : la photo y perd aussi le lieu où elle a été prise.
    init(image data: Data, nom: String) throws {
        guard let image = UIImage(data: data) else { throw Echec.illisible }
        let echelle = min(1, 2400 / max(image.size.width, image.size.height))
        let taille = CGSize(width: image.size.width * echelle, height: image.size.height * echelle)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: taille, format: format)
            .jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: taille)) }
        guard jpeg.count <= Self.tailleMax else { throw Echec.tropGros }
        self.init(type: "jpg", contenu: jpeg, nom: nom)
    }

    init(fichier url: URL) throws {
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        // Avant de le charger : une vidéo de plusieurs gigas ne tient pas en mémoire.
        let taille = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        if UTType(filenameExtension: ext)?.conforms(to: .image) == true {
            guard taille <= 50 * 1024 * 1024 else { throw Echec.tropGros }
            guard let data = try? Data(contentsOf: url) else { throw Echec.illisible }
            try self.init(image: data, nom: url.lastPathComponent)
            return
        }
        guard ["metropass", "json", "txt", "pdf"].contains(ext) else { throw Echec.type }
        guard taille <= Self.tailleMax else { throw Echec.tropGros }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { throw Echec.illisible }
        self.init(type: ext, contenu: data, nom: url.lastPathComponent)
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


/// Réglages › Signaler un problème : quelques champs, un fichier si on veut, et
/// ça part sur le Discord de l'app.
struct SignalerProblemeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sorte = SorteDeProbleme.arret
    @State private var texte = ""
    @State private var contact = ""
    @State private var piece: PieceJointe?
    @State private var photo: PhotosPickerItem?
    @State private var choixDeFichier = false
    @State private var choixDePhoto = false
    @State private var envoiEnCours = false
    @State private var envoye = false
    @State private var erreur: String?
    @State private var environnement: Environnement?

    private static let texteMax = 1500

    private var pret: Bool {
        !envoiEnCours && texte.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
    }

    var body: some View {
        Form {
            Section {
                Picker(selection: $sorte) {
                    ForEach(SorteDeProbleme.allCases) { sorte in
                        Label(sorte.libelle, systemImage: sorte.icone).tag(sorte)
                    }
                } label: {
                    Text("Problème")
                }
                .pickerStyle(.navigationLink)

                TextField(sorte.aide, text: $texte, axis: .vertical)
                    .lineLimit(4...12)
                    .onChange(of: texte) { _, neuf in
                        if neuf.count > Self.texteMax { texte = String(neuf.prefix(Self.texteMax)) }
                    }
            }

            Section {
                if let piece {
                    HStack {
                        Label(piece.nom, systemImage: "paperclip")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(piece.contenu.count.formatted(.byteCount(style: .file)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Retirer le fichier", role: .destructive) { self.piece = nil }
                } else {
                    Button { choixDePhoto = true } label: {
                        Label("Joindre une capture", systemImage: "photo")
                    }
                    Button { choixDeFichier = true } label: {
                        Label("Joindre un fichier", systemImage: "paperclip")
                    }
                }
            } footer: {
                if piece?.type == "metropass" {
                    Label("Ce fichier contient le numéro de ta carte, tes contrats et tes derniers trajets.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                } else {
                    Text("Facultatif, 4 Mo au plus.")
                }
            }

            Section {
                TextField("Ton pseudo Discord", text: $contact)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: contact) { _, neuf in
                        if neuf.count > 60 { contact = String(neuf.prefix(60)) }
                    }
            } footer: {
                Text("Facultatif, pour qu'on puisse te répondre.")
            }

            Section {
                DisclosureGroup("Infos jointes") {
                    ForEach(environnement?.lignes ?? [], id: \.nom) { ligne in
                        LabeledContent(ligne.nom, value: ligne.valeur)
                    }
                }
            } footer: {
                Text("Le tout arrive sur le Discord des développeurs. Le serveur le relaie sans rien en garder.")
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
                do {
                    guard let data = try await choisie.loadTransferable(type: Data.self) else { throw PieceJointe.Echec.illisible }
                    piece = try PieceJointe(image: data, nom: "Capture")
                } catch { erreur = (error as? PieceJointe.Echec ?? .illisible).errorDescription }
            }
        }
        .fileImporter(isPresented: $choixDeFichier, allowedContentTypes: PieceJointe.types) { resultat in
            guard case .success(let url) = resultat else { return }
            do { piece = try PieceJointe(fichier: url) } catch { erreur = error.localizedDescription }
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

    private func envoyer() async {
        guard pret, let environnement else { return }
        envoiEnCours = true
        defer { envoiEnCours = false }
        let probleme = PartageArrets.Probleme(
            sorte: sorte.rawValue, texte: texte, contact: contact,
            environnement: Dictionary(environnement.lignes.map { ($0.nom, $0.valeur) }, uniquingKeysWith: { a, _ in a }),
            fichier: piece)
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
#endif
