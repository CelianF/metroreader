//
//  ValidationHistoryView.swift
//  metroreader
//

import SwiftUI


/// Toutes les validations d'une carte, par jour puis par trajet.
///
/// La carte les donne en vrac, de la plus récente à la plus ancienne ; c'est
/// au trajet qu'on les relit. Chaque trajet forme un bloc, et le jour coiffe le
/// premier de sa journée.
///
/// Sur une carte chargée, tout résoudre d'un coup figeait l'écran : la page
/// s'ouvre sur la dernière semaine, cinquante validations au plus, et calcule
/// ses trajets hors du fil principal. Le reste se demande.
struct ValidationHistoryView: View {
    let events: [[String: Any]]
    let contracts: [[String: Any]]
    /// Dans le panneau du Duo plié couché, une validation touchée s'ouvre dans
    /// le panneau d'en face plutôt que par-dessus la page.
    var ouvrir: ((Int) -> Void)? = nil
    /// Ce qui a été calculé avant d'ouvrir la page ; rien, et elle le calcule
    /// en s'affichant.
    private let preparation: Preparation?

    // Un arrêt identifié depuis une fiche se renomme ici sans quitter l'écran.
    @ObservedObject private var entries = ManualEntries.shared

    /// Faux tant qu'on s'en tient à la dernière semaine.
    @State private var toutVoir = false
    /// Les trajets montrés, rien tant qu'ils se calculent.
    @State private var journees: [JourneeDeTrajets]?

    /// La carte s'ouvre en grand d'un toucher, sur l'étendue de la liste.
    @State private var carteEnGrand = false
    @State private var joursALOuverture = 7

    /// Vrai pendant que tout l'historique se range en trajets : ceux déjà
    /// montrés restent, et le bas de la liste dit qu'il en vient d'autres.
    @State private var chargementDeTout = false

    /// Le prix sous chaque trajet, quand on l'a demandé. Son interrupteur vit
    /// dans le mode debug : hors de lui, un ancien choix ne compte plus.
    @AppStorage(PrixSettings.afficher) private var prixDemandes = false
    @AppStorage(ModeDebug.deverrouille) private var modeDebug = false
    private var afficherPrix: Bool { prixDemandes && modeDebug }
    /// Les trajets de toute la carte, chiffrés : la part d'un forfait se compte
    /// sur le mois entier, pas sur la semaine affichée.
    @State private var chiffrage: ChiffrageDesTrajets?
    /// Relancé au retour sur la page, un prix ayant pu être saisi entre-temps.
    @State private var relectureDesPrix = 0
    @Environment(\.paysagePlie) private var paysagePlie
    @Environment(\.ecranDeplie) private var ecranDeplie

    /// Ce que la page affiche en s'ouvrant, calculé d'avance hors du fil
    /// principal : ouverte avec, elle n'a ni sablier à montrer ni second rendu
    /// à faire.
    struct Preparation {
        let journees: [JourneeDeTrajets]
        let reperes: [EventAnnotation]
        /// L'aperçu de carte, déjà photographié ; rien quand sa largeur n'était
        /// pas connue d'avance, et la page le photographie en s'affichant.
        let photo: ApercuDeCarte.Photo?
    }

    init(events: [[String: Any]], contracts: [[String: Any]], preparation: Preparation? = nil,
         ouvrir: ((Int) -> Void)? = nil) {
        self.events = events
        self.contracts = contracts
        self.ouvrir = ouvrir
        self.preparation = preparation
        _journees = State(initialValue: preparation?.journees)
    }

    /// Ce que la page montre d'emblée.
    nonisolated private static let joursAffiches = 7
    nonisolated private static let validationsAffichees = 50

    /// La moitié de l'écart ordinaire entre deux sections.
    private static let ecartEntreTrajets: CGFloat = 17.5

    /// Au-dessus de la carte, la liste laissait 35 pt, et la carte tombait à
    /// 45 pt sous la barre. À 12 pt, elle se tient à 22 pt des boutons, comme
    /// la carte d'une fiche.
    private static let margeDuHaut: CGFloat = 12
    /// Déplié, la colonne n'a pas de barre au-dessus d'elle : la carte prend
    /// la marge du détail d'en face, sans quoi elle collait au bord.
    private var margeEnHaut: CGFloat { ecranDeplie && !paysagePlie ? 40 : Self.margeDuHaut }

    private static let titreDuJour: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.timeZone = intercodeTimeZone
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    /// Combien de validations, en tête de la carte, la page montre.
    private var montrees: Int {
        toutVoir ? events.count : Self.montreesALOuverture(events)
    }

    /// Celles qu'elle montre en s'ouvrant : la dernière semaine, cinquante au plus.
    nonisolated private static func montreesALOuverture(_ events: [[String: Any]]) -> Int {
        let semaine = debutDesDerniersJours(events, jours: joursAffiches)
            .map { nombreDeValidations(events, depuis: $0) } ?? events.count
        return min(semaine, validationsAffichees)
    }

    /// Au moins une des `n` premières validations se place sur une carte :
    /// sinon, pas de carte vide.
    private func carteUtile(_ n: Int) -> Bool {
        events.prefix(n).contains { event in
            guard !entries.isStopIgnored(event) else { return false }
            return interpretLocationId(getKey(event, "EventLocationId") ?? "",
                                       getKey(event, "EventCode") ?? "",
                                       getKey(event, "EventServiceProvider") ?? "",
                                       getKey(event, "EventRouteNumber")).isLocatable
        }
    }

    private func compte(_ n: Int) -> String {
        n == 1 ? "1 validation" : "\(n) validations"
    }

    @ObservedObject private var visite = Visite.shared
    private static let ancreCarte = "visite-carte"
    private static let ancreTrajets = "visite-trajets"

    var body: some View {
        let montrees = self.montrees
        ScrollViewReader { defilement in
        List {
            if carteUtile(montrees) {
                Section {
                    // Dans la liste, la carte ne se manipule pas : la toucher
                    // l'ouvre en grand, où elle se déplace et se zoome.
                    Button {
                        joursALOuverture = toutVoir ? max(joursCouverts(events), 1) : Self.joursAffiches
                        carteEnGrand = true
                    } label: {
                        ApercuDeCarte(events: events, affiches: montrees, contrats: contracts,
                                      reperesInitiaux: preparation?.reperes,
                                      photoInitiale: preparation?.photo)
                            // Toute la carte se touche, pas seulement son bouton.
                            .contentShape(Rectangle())
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.footnote.weight(.semibold))
                                    .padding(8)
                                    .background(.regularMaterial, in: Circle())
                                    .padding(10)
                            }
                    }
                    .buttonStyle(.plain)
                    .cibleDeVisite(.apercuCarte)
                    .id(Self.ancreCarte)
                    #if os(iOS)
                    // Les trajets cachent les trois quarts de la carte, puis la
                    // carte revient en entier.
                    .background(DecaleurDeListe(cache: visite.etape == .voyages ? 0.75
                                                : visite.etape == .apercuCarte ? 0 : nil))
                    #endif
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }

            if let journees {
                // Une lecture des validations pour toute la liste : chaque ligne
                // y puise sa transition, au lieu de recopier et relire la carte.
                let validations = Validations(events, contrats: contracts)
                let prix = prixDesTrajets
                ForEach(journees) { journee in
                    ForEach(Array(journee.trajets.enumerated()), id: \.element.id) { rang, trajet in
                        Section {
                            ForEach(trajet.indices, id: \.self) { i in
                                let transition = validations.transition(de: i)
                                if let ouvrir {
                                    Button { ouvrir(i) } label: {
                                        EventPreview(eventInfo: events[i], transition: transition, afficheDate: false)
                                    }
                                    .tint(.primary)
                                } else {
                                    NavigationLink {
                                        EventView(eventInfo: events[i], transition: transition, regle: validations.regle(de: i),
                                                  contractsInfos: contracts)
                                    } label: {
                                        EventPreview(eventInfo: events[i], transition: transition, afficheDate: false)
                                    }
                                    .ligneDeVisite(journee.id == journees.first?.id ? .listeVoyages : nil, morceau: "\(i)")
                                    .id(journee.id == journees.first?.id && rang == 0 && i == trajet.indices.first ? Self.ancreTrajets : nil)
                                }
                            }
                        } header: {
                            if rang == 0 {
                                Text(Self.titreDuJour.string(from: journee.jour))
                            }
                        } footer: {
                            if let libelle = prix?[trajet.id].flatMap(Self.libelle) {
                                Text(libelle)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            } else {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Chargement des trajets…")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if chargementDeTout {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Chargement de l'historique…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if !toutVoir && montrees < events.count {
                Section {
                    Button {
                        chargementDeTout = true
                        toutVoir = true
                    } label: {
                        HStack {
                            Text("Voir tout l'historique")
                            Spacer()
                            Text("+ \(compte(events.count - montrees))")
                                .foregroundColor(.gray)
                                .font(.caption)
                        }
                    }
                }
            }
        }
        // La visite cache les trois quarts de la carte pour montrer les
        // trajets, puis remonte pour la carte.
        .onChange(of: visite.demande) { _, demande in
            guard demande == .carteEnGrand else { return }
            visite.demande = nil
            joursALOuverture = toutVoir ? max(joursCouverts(events), 1) : Self.joursAffiches
            carteEnGrand = true
        }
        }
        // Deux trajets d'un même jour se tiennent à mi-distance de l'ordinaire.
        // Entre deux jours, le titre garde son écart : 57 pt avant comme après.
        .listSectionSpacing(Self.ecartEntreTrajets)
        .contentMargins(.top, margeEnHaut, for: .scrollContent)
        .navigationTitle("Validations")
        // Au retour des Réglages, où un prix a pu être saisi.
        .onAppear {
            relectureDesPrix += 1
            Visite.shared.arrive(.reconstituer, puis: .voyages)
        }
        .task(id: afficherPrix) {
            guard afficherPrix, chiffrage == nil else { return }
            let events = events, contrats = contracts
            chiffrage = await Task.detached(priority: .userInitiated) {
                ChiffrageDesTrajets(events: events, contrats: contrats)
            }.value
        }
        .task(id: toutVoir) {
            // Ouverte avec ses trajets, la page n'a rien à calculer tant qu'on ne
            // demande pas tout l'historique.
            if !toutVoir, journees != nil { return }
            // Les trajets déjà montrés restent pendant le calcul : vidée, la liste
            // se repliait, et qui avait défilé jusqu'en bas pour tout voir se
            // retrouvait en haut.
            let calculees = await Self.calculerJournees(events, contrats: contracts, n: montrees)
            guard !Task.isCancelled else { return }
            journees = calculees
            chargementDeTout = false
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $carteEnGrand) {
            CarteEnGrand(events: events, contrats: contracts, joursInitiaux: joursALOuverture)
                // Présentée par-dessus tout, la carte sort du cadre tourné : elle
                // y revient d'elle-même, en paysage sur le Duo plié couché.
                .modifier(PaysageSurLeDuoPlie(angleImpose: paysagePlie ? OrientationDuDuo.shared.angle(deplie: false) : nil))
        }
        #endif
    }

    /// Le prix de chaque trajet, rien tant qu'on ne l'a pas demandé.
    private var prixDesTrajets: [Int: PrixTrajet]? {
        _ = relectureDesPrix
        guard afficherPrix, let chiffrage else { return nil }
        return chiffrage.prix(saisis: PrixDesForfaits.saisis(chiffrage.tarifsDesForfaits))
    }

    /// Ce qu'on écrit sous un trajet : sa part du forfait, ou son prix en
    /// Liberté+ — et, sous forfait, ce qu'il aurait coûté en Liberté+.
    private static func libelle(_ prix: PrixTrajet) -> String? {
        guard prix.libertePlus > 0 else { return nil }
        let libertePlus = enEuros(prix.libertePlus)
        if prix.payeEnLibertePlus { return "Liberté+ : \(libertePlus) estimés" }
        if let part = prix.forfait {
            return "Forfait : \(enEuros(part)) · en Liberté+ : \(libertePlus)"
        }
        return "En Liberté+ : \(libertePlus)"
    }

    /// Ce que la page affiche en s'ouvrant, calculé hors du fil principal.
    ///
    /// L'aperçu de carte se photographie ici aussi, à la taille `apercu` qu'il
    /// aura : pris en s'affichant, le cliché chargeait le processeur pendant
    /// que la page glissait, puis la photo se posait en fin de transition.
    nonisolated static func preparer(events: [[String: Any]], contrats: [[String: Any]],
                                     apercu: CGSize?, sombre: Bool, echelle: CGFloat) async -> Preparation {
        let montrees = montreesALOuverture(events)
        let journees = await calculerJournees(events, contrats: contrats, n: montrees)
        let reperes = await EventsMapView.reperes(events: events, affiches: montrees, contrats: contrats)
        var photo: ApercuDeCarte.Photo?
        if let apercu {
            photo = await ApercuDeCarte.photo(de: reperes, taille: apercu, sombre: sombre, echelle: echelle)
        }
        return Preparation(journees: journees, reperes: reperes, photo: photo)
    }

    /// Les trajets des `n` premières validations, hors du fil principal.
    nonisolated private static func calculerJournees(_ events: [[String: Any]], contrats: [[String: Any]],
                                                     n: Int) async -> [JourneeDeTrajets] {
        guard n < events.count else { return trajetsParJour(events, contrats: contrats) }
        // Ce qui précède la plus ancienne retenue, sur 3 h, entre dans le
        // calcul sans s'afficher : elle en a besoin pour savoir si elle
        // prolonge un trajet.
        var marge = n
        if n > 0, let ancienne = ResolvedEvent.instant(events[n - 1]) {
            marge = max(n, nombreDeValidations(events, depuis: ancienne.addingTimeInterval(-3 * 3600)))
        }
        return trajetsParJour(Array(events.prefix(marge)), contrats: contrats).compactMap { journee in
            let trajets = journee.trajets.compactMap { trajet -> Trajet? in
                let retenues = trajet.indices.filter { $0 < n }
                return retenues.isEmpty ? nil : Trajet(indices: retenues)
            }
            return trajets.isEmpty ? nil : JourneeDeTrajets(jour: journee.jour, trajets: trajets)
        }
    }
}


#if os(iOS)
/// Combien de validations, en tête de la carte, tiennent dans les `jours`
/// derniers jours — sur des dates déjà lues.
private func validationsSurLesDerniersJours(_ jours: Int, dates: [Date?], recente: Date?) -> Int {
    guard let recente else { return dates.count }
    let limite = debutDesDerniersJours(depuis: recente, jours: jours)
    return dates.firstIndex { ($0 ?? .distantPast) < limite } ?? dates.count
}

/// La carte des validations en plein écran, et le curseur qui l'étend.
///
/// Le curseur vit dans sa propre vue : le glisser ne redessine que lui, ni la
/// carte ni l'historique derrière. La carte reste affichée pendant le geste et
/// ne se recharge qu'au lâcher.
private struct CarteEnGrand: View {
    let events: [[String: Any]]
    let contrats: [[String: Any]]

    @Environment(\.dismiss) private var dismiss

    /// Les dates des validations, lues une fois pour toutes.
    private let dates: [Date?]
    private let recente: Date?
    private let couverts: Int

    @State private var joursRetenus: Int
    @Environment(\.paysagePlie) private var paysagePlie

    init(events: [[String: Any]], contrats: [[String: Any]], joursInitiaux: Int) {
        self.events = events
        self.contrats = contrats
        let dates = events.map { ResolvedEvent.instant($0) }
        self.dates = dates
        recente = dates.compactMap { $0 }.max()
        couverts = max(joursCouverts(dates.compactMap { $0 }), 1)
        let depart = min(max(joursInitiaux, 1), couverts)
        _joursRetenus = State(initialValue: depart)
    }

    var body: some View {
        Group {
            if paysagePlie {
                enPaysage
            } else {
                enPortrait
            }
        }
        .cibleDeVisite(.carteEnGrand)
        .onAppear { Visite.shared.arrive(.apercuCarte, puis: .carteEnGrand) }
    }

    /// Le Duo plié couché : ni pile de navigation ni zones sûres, calculées
    /// avant la rotation et retombées du mauvais côté — elles décalaient
    /// « Fermer » et le curseur. La carte prend tout le cadre, les boutons s'y
    /// posent.
    private var enPaysage: some View {
        EventsMapView(events: events,
                      affiches: validationsSurLesDerniersJours(joursRetenus, dates: dates, recente: recente),
                      contrats: contrats, hauteur: nil)
            .ignoresSafeArea()
            .overlay(alignment: cameraEnBas ? .topLeading : .topTrailing) {
                Button("Fermer") { dismiss() }
                    .font(.headline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .modifier(VerreDuCurseur())
                    .padding(16)
            }
            .overlay(alignment: .topTrailing) {
                if couverts > 1 {
                    GeometryReader { cadre in
                        CurseurDesJours(dates: dates, recente: recente, couverts: couverts,
                                        joursRetenus: $joursRetenus, vertical: true,
                                        hauteurDisponible: cadre.size.height - Self.margeHaute - margeBasse)
                            .padding(.top, Self.margeHaute)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
    }

    /// Le coin de la caméra, une fois l'écran tourné : en bas à droite quand
    /// le cadre tourne vers la gauche, en haut à gauche sinon. Le curseur
    /// s'arrête au-dessus d'elle, « Fermer » prend l'autre coin du haut.
    private var cameraEnBas: Bool {
        OrientationDuDuo.shared.angle(deplie: false).degrees < 0
    }

    private static let margeHaute: CGFloat = 16
    private var margeBasse: CGFloat { cameraEnBas ? 120 : 16 }


    private var enPortrait: some View {
        NavigationStack {
            EventsMapView(events: events,
                          affiches: validationsSurLesDerniersJours(joursRetenus, dates: dates, recente: recente),
                          contrats: contrats, hauteur: nil)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom) {
                    if couverts > 1 {
                        CurseurDesJours(dates: dates, recente: recente, couverts: couverts,
                                        joursRetenus: $joursRetenus)
                    }
                }
                .navigationTitle("Carte des validations")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fermer") { dismiss() }
                    }
                }
        }
    }
}

/// Le curseur, du dernier jour à toute la carte.
///
/// Il glisse d'un geste continu, sans crans : un cran par jour, sur des mois
/// de validations, faisait vibrer le téléphone en rafale. Il garde sa valeur
/// pour lui pendant le geste, et ne rend l'étendue, arrondie au jour, qu'au
/// lâcher.
private struct CurseurDesJours: View {
    let dates: [Date?]
    let recente: Date?
    let couverts: Int
    @Binding var joursRetenus: Int
    /// Debout sur le bord de la carte, en paysage : le dernier jour en bas,
    /// toute la carte en haut.
    var vertical = false

    @State private var jours: Double

    /// La longueur du curseur debout : toute la hauteur qu'on lui donne,
    /// moins ses deux textes et sa bulle.
    private var longueurDebout: CGFloat {
        max((hauteurDisponible ?? 340) - 100, 120)
    }

    /// Debout, la hauteur qu'il peut occuper, textes et bulle compris.
    var hauteurDisponible: CGFloat? = nil

    init(dates: [Date?], recente: Date?, couverts: Int, joursRetenus: Binding<Int>, vertical: Bool = false,
         hauteurDisponible: CGFloat? = nil) {
        self.dates = dates
        self.recente = recente
        self.couverts = couverts
        self.vertical = vertical
        self.hauteurDisponible = hauteurDisponible
        _joursRetenus = joursRetenus
        _jours = State(initialValue: Double(joursRetenus.wrappedValue))
    }

    var body: some View {
        let valeur = Int(jours.rounded())
        let etendue = valeur >= couverts ? "Toute la carte"
            : valeur == 1 ? "Le dernier jour"
            : "Les \(valeur) derniers jours"
        let n = validationsSurLesDerniersJours(valeur, dates: dates, recente: recente)
        if vertical {
            VStack(spacing: 10) {
                Text(n == 1 ? "1 validation" : "\(n) validations")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                // Tourné d'un quart vers la gauche : le minimum en bas.
                Slider(value: $jours, in: 1...Double(couverts)) { geste in
                    if !geste { joursRetenus = Int(jours.rounded()) }
                }
                .frame(width: longueurDebout)
                .rotationEffect(.degrees(-90))
                .frame(width: 44, height: longueurDebout)
                Text(etendue)
                    .multilineTextAlignment(.center)
            }
            .font(.caption)
            .frame(width: 96)
            .padding(.vertical)
            .modifier(VerreDuCurseur())
            .padding(.trailing)
        } else {
            horizontal(etendue: etendue, n: n)
        }
    }

    private func horizontal(etendue: String, n: Int) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(etendue)
                Spacer()
                Text(n == 1 ? "1 validation" : "\(n) validations")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.subheadline)
            Slider(value: $jours, in: 1...Double(couverts)) { geste in
                if !geste { joursRetenus = Int(jours.rounded()) }
            }
        }
        .padding()
        .modifier(VerreDuCurseur())
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

/// Le fond du curseur : du verre liquide, qui laisse voir la carte dessous.
/// Avant iOS 26, le matériau translucide d'avant.
private struct VerreDuCurseur: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}
#endif



#if os(iOS)
/// Fait défiler la liste qui le contient pour cacher sous le haut de l'écran
/// une part de la vue qu'il habille. La liste ne sait se caler sur une ligne
/// qu'en haut, au centre ou en bas : c'est donc sa vue de défilement qui se
/// règle, au point près.
private struct DecaleurDeListe: UIViewRepresentable {
    /// La part de la vue à cacher ; rien, on ne touche à rien.
    let cache: CGFloat?

    final class Coordinator { var applique: CGFloat? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {
        guard cache != context.coordinator.applique else { return }
        // Le premier réglage se fait d'emblée, sans animation : la page arrive
        // déjà défilée, et le trou se pose au bon endroit dès son entrée. Les
        // suivants glissent, en même temps que le trou.
        let premier = context.coordinator.applique == nil
        context.coordinator.applique = cache
        guard let cache else { return }
        DispatchQueue.main.async {
            var parent = v.superview
            while let p = parent, !(p is UIScrollView) { parent = p.superview }
            guard let liste = parent as? UIScrollView else { return }
            let cadre = v.convert(v.bounds, to: liste)
            let haut = -liste.adjustedContentInset.top
            let y = max(haut, cadre.minY + cadre.height * cache - liste.adjustedContentInset.top)
            // Un défilement animé : le trou file droit là où la carte
            // s'arrêtera, sans la suivre en chemin.
            if !premier, cache == 0 {
                let ecran = v.convert(v.bounds, to: nil)
                CadresDeVisite.shared.viser(.apercuCarte, ecran.offsetBy(dx: 0, dy: liste.contentOffset.y - y))
            }
            liste.setContentOffset(CGPoint(x: liste.contentOffset.x, y: y), animated: !premier)
        }
    }
}
#endif
