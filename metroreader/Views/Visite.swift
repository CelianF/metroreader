//
//  Visite.swift
//  metroreader
//

import SwiftUI
#if os(iOS)
import UIKit
#endif


/// La présentation du premier lancement, jouée sur l'app elle-même.
///
/// Un voile assombrit l'écran et n'en laisse voir qu'un morceau : le bouton à
/// toucher, ou la partie dont on parle. Seul ce morceau répond au doigt quand
/// c'est lui qu'on attend ; le reste du temps, c'est la bulle qui fait avancer.
/// Le voile vit dans une fenêtre à lui, posée au-dessus de celle de l'app :
/// il passe ainsi par-dessus les pages poussées et la carte en plein écran,
/// que l'app présente chacune à sa façon.
@MainActor
final class Visite: ObservableObject {
    static let shared = Visite()

    /// Vrai une fois la présentation vue jusqu'au bout ou passée.
    static let termineeKey = "onboardingTermine"

    enum Etape: Int, CaseIterable {
        case bienvenue, historique, localisation, partage, scan
        case contrat, evenements, speciaux, personnaliser
        case ongletHistorique, carteDemo, calculateur, pageCalculateur
        case reconstituer, voyages, apercuCarte, carteEnGrand
    }

    /// Ce que l'app montre et que le voile sait éclairer. Chaque vue le dit
    /// d'elle-même en remontant son cadre ; plusieurs morceaux d'une même cible
    /// — les lignes d'une section — s'unissent en un seul trou.
    enum Cible: Hashable {
        case boutonScan, contrats, evenements, speciaux, carteImage
        case ongletHistorique, ligneDemo, reconstituer, listeVoyages
        case calculateur, pageCalculateur, apercuCarte, carteEnGrand
    }

    @Published private(set) var etape: Etape?
    /// Masqué le temps d'une feuille ou d'une alerte de l'app, que le voile
    /// recouvrirait.
    @Published var masquee = false

    /// L'onglet que la visite demande d'ouvrir à l'app.
    @Published var ongletDemande: Int?

    /// Ce que la présentation a fait lire au scan : la carte de l'utilisateur,
    /// ou celle de test quand il n'avait pas la sienne.
    @Published var carteMontree: UInt64?
    /// La carte lue n'a pas d'événement spécial à montrer.
    var sansSpeciaux = false

    /// Ce que la bulle demande à la fiche de la carte d'ouvrir.
    enum Demande { case renommer, image, ouvrirDemo, calculateur, voyages, carteEnGrand }
    @Published var demande: Demande?

    /// La page du partage jouée seule, après une mise à jour, pour qui a déjà
    /// vu la présentation.
    private(set) var partageSeul = false

    var active: Bool { etape != nil }

    /// Les premières étapes tiennent l'écran : les onglets n'ont rien à y faire.
    var cacheLesOnglets: Bool {
        [.bienvenue, .historique, .localisation, .partage, .scan].contains(etape)
    }

    /// Les pages pleines du début, qui cachent l'app entière.
    static let pagesPleines: [Etape] = [.bienvenue, .historique, .localisation, .partage]

    func commencer() {
        // Vue une fois, et une seule : même interrompue, elle ne reviendra pas
        // au lancement suivant. Les Réglages la rejouent en mode debug.
        UserDefaults.standard.set(true, forKey: Self.termineeKey)
        // Elle pose aussi la question du partage : inutile de la reposer ensuite.
        UserDefaults.standard.set(true, forKey: PartageArrets.demandeKey)
        partageSeul = false
        carteMontree = nil
        masquee = false
        withAnimation(.easeInOut(duration: 0.3)) { etape = .bienvenue }
    }

    /// Après une mise à jour : la seule question du partage, puis l'app. Elle
    /// revient au lancement suivant tant qu'on n'y a pas répondu.
    func proposerLePartage() {
        partageSeul = true
        masquee = false
        withAnimation(.easeInOut(duration: 0.3)) { etape = .partage }
    }

    func aller(_ suivante: Etape) {
        withAnimation(.easeInOut(duration: 0.35)) { etape = suivante }
    }

    /// L'étape qui suit, en sautant celles que la carte lue n'a pas de quoi
    /// montrer.
    func suivante() {
        if partageSeul { return terminer() }
        guard let etape, let i = Etape.allCases.firstIndex(of: etape) else { return }
        let reste = Etape.allCases.dropFirst(i + 1)
        guard let prochaine = reste.first(where: { !aSauter($0) }) else { return terminer() }
        aller(prochaine)
    }

    private func aSauter(_ e: Etape) -> Bool {
        switch e {
        // La carte de test n'a pas besoin d'un nom : elle en a déjà un.
        case .personnaliser: return carteMontree == CarteDeDemo.cardID
        case .speciaux: return sansSpeciaux
        default: return false
        }
    }

    func terminer() {
        withAnimation(.easeInOut(duration: 0.3)) { etape = nil }
        UserDefaults.standard.set(true, forKey: Self.termineeKey)
    }

    /// Appelé par une vue quand l'étape attend précisément ce geste : l'onglet
    /// touché, la page ouverte. Ailleurs, rien.
    func arrive(_ attendue: Etape, puis suivante: Etape) {
        guard etape == attendue else { return }
        aller(suivante)
    }

    /// L'arrondi du trou : celui de l'objet éclairé.
    func rayon(_ cible: Cible, cadre: CGRect) -> CGFloat {
        switch cible {
        case .boutonScan, .ongletHistorique: return cadre.height / 2
        case .carteImage: return 12
        case .carteEnGrand: return 0
        // Les cellules des listes groupées.
        default: return 26
        }
    }

    func cadre(_ cible: Cible) -> CGRect? { CadresDeVisite.shared.cadre(cible) }
}


/// Les cadres de tout ce qui se signale à la visite.
///
/// À part de `Visite` : la fiche, l'historique et les voyages observent la
/// visite, et un cadre publié là les redessinait toutes, à chaque image d'une
/// page qui glisse. Seul le voile observe celui-ci. Les cadres sont tenus à
/// jour même hors de la visite : une vue déjà posée quand elle commence ne
/// bouge plus, et ne redonnerait jamais le sien.
@MainActor
final class CadresDeVisite: ObservableObject {
    static let shared = CadresDeVisite()

    private var cadres: [Visite.Cible: [String: CGRect]] = [:]
    @Published private(set) var revision = 0

    #if os(iOS)
    /// Les vues UIKit sous chaque morceau : elles mènent à la liste qui les
    /// porte, et à son défilement.
    private var vues: [Visite.Cible: [String: VueFaible]] = [:]
    struct VueFaible { weak var vue: UIView? }

    /// Pendant un défilement lancé par la visite, l'endroit où la cible va
    /// s'arrêter. Le trou y va tout droit, en même temps que la liste, au lieu
    /// de suivre la cible qui passe.
    private var visee: (cible: Visite.Cible, cadre: CGRect, jusqua: Date)?
    #endif

    func cadre(_ cible: Visite.Cible) -> CGRect? {
        #if os(iOS)
        if let visee, visee.cible == cible, Date() < visee.jusqua { return visee.cadre }
        #endif
        guard let morceaux = cadres[cible]?.values, let premier = morceaux.first else { return nil }
        return morceaux.dropFirst().reduce(premier) { $0.union($1) }
    }

    #if os(iOS)
    /// Annonce au trou où la cible s'arrêtera, pour un défilement mené ailleurs.
    func viser(_ cible: Visite.Cible, _ cadre: CGRect, pendant duree: TimeInterval = 0.5) {
        visee = (cible, cadre, Date().addingTimeInterval(duree))
        revision &+= 1
        // À l'échéance, le trou reprend le cadre réel : sans ce redessin, il
        // restait sur la visée si rien ne bougeait plus.
        DispatchQueue.main.asyncAfter(deadline: .now() + duree + 0.02) { [weak self] in
            self?.revision &+= 1
        }
    }

    fileprivate func noterVue(_ cible: Visite.Cible, _ morceau: String, _ vue: UIView?) {
        vues[cible, default: [:]][morceau] = vue.map { VueFaible(vue: $0) }
    }

    /// Fait défiler la liste qui porte la cible pour l'amener au-dessus de la
    /// bulle — centrée dans ce qui reste visible, ou tout en haut — et annonce
    /// au trou où elle s'arrêtera. Faux quand la cible n'a pas de vue posée :
    /// une liste ne crée pas les lignes loin de l'écran.
    @discardableResult
    func amener(_ cible: Visite.Cible, enHaut: Bool = false, siCachee: Bool = false) -> Bool {
        let posees = (vues[cible] ?? [:]).values.compactMap(\.vue).filter { $0.window != nil }
        guard let premiere = posees.first else { return false }
        var parent = premiere.superview
        while let p = parent, !(p is UIScrollView) { parent = p.superview }
        guard let liste = parent as? UIScrollView else { return false }

        let dansLaListe = posees.map { $0.convert($0.bounds, to: liste) }.reduce(posees.isEmpty ? .zero : posees[0].convert(posees[0].bounds, to: liste)) { $0.union($1) }
        let marges = liste.adjustedContentInset
        let mini = -marges.top
        let maxi = max(mini, liste.contentSize.height + marges.bottom - liste.bounds.height)
        // Ce qui reste visible entre la barre du haut et la bulle.
        let hautVisible = marges.top + 8
        let basVisible = liste.bounds.height - 280
        let voulu = enHaut ? mini : dansLaListe.midY - (hautVisible + basVisible) / 2
        var cible_y = min(max(voulu, mini), maxi)
        // Déjà en vue au-dessus de la bulle : la liste ne bouge pas.
        if siCachee {
            let haut = dansLaListe.minY - liste.contentOffset.y
            let bas = dansLaListe.maxY - liste.contentOffset.y
            if haut >= hautVisible && bas <= basVisible { cible_y = liste.contentOffset.y }
        }
        let ecart = cible_y - liste.contentOffset.y

        // Sans défilement, rien à viser : le trou suit la cible, page qui
        // glisse comprise.
        guard abs(ecart) > 0.5 else { return true }
        let ecran = posees.map { $0.convert($0.bounds, to: nil) }.reduce(posees[0].convert(posees[0].bounds, to: nil)) { $0.union($1) }
        viser(cible, ecran.offsetBy(dx: 0, dy: -ecart))
        liste.setContentOffset(CGPoint(x: liste.contentOffset.x, y: cible_y), animated: true)
        return true
    }
    #endif

    fileprivate func noter(_ cible: Visite.Cible, _ morceau: String, _ cadre: CGRect?) {
        if cadres[cible]?[morceau] == cadre { return }
        cadres[cible, default: [:]][morceau] = cadre
        // Publié pendant la visite seulement : ailleurs, chaque défilement
        // redessinerait un voile absent.
        if Visite.shared.active { revision &+= 1 }
    }
}


// MARK: - Les vues qui se signalent

extension View {
    /// Signale le cadre de cette vue à la visite, pour qu'elle puisse
    /// l'éclairer. `morceau` distingue les lignes d'une même section.
    func cibleDeVisite(_ cible: Visite.Cible?, morceau: String = "") -> some View {
        modifier(CibleDeVisite(cible: cible, morceau: morceau))
    }

    /// Pour une ligne de liste : c'est le fond de la cellule qui se mesure, pas
    /// son contenu, plus étroit qu'elle des marges de la liste. Le trou prend
    /// ainsi la taille exacte de ce qu'on voit.
    @ViewBuilder
    func ligneDeVisite(_ cible: Visite.Cible?, morceau: String = "") -> some View {
        if let cible {
            listRowBackground(Color(.secondarySystemGroupedBackground)
                .cibleDeVisite(cible, morceau: morceau))
        } else {
            self
        }
    }
}

private struct CibleDeVisite: ViewModifier {
    let cible: Visite.Cible?
    let morceau: String
    /// Deux vues peuvent donner le même morceau — les lignes d'un même bilan :
    /// chacune garde sa place.
    @State private var jeton = UUID().uuidString

    func body(content: Content) -> some View {
        if let cible {
            signale(content, cible)
        } else {
            content
        }
    }

    private func signale(_ content: Content, _ cible: Visite.Cible) -> some View {
        content
            #if os(iOS)
            .background(RepereUIKit(cible: cible, cle: morceau + jeton))
            #endif
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { cadre in
                CadresDeVisite.shared.noter(cible, morceau + jeton, cadre)
            }
            .onDisappear { CadresDeVisite.shared.noter(cible, morceau + jeton, nil) }
    }
}


// MARK: - Ce que dit chaque étape

/// Le texte et les boutons d'une étape, et ce qu'elle éclaire.
private struct Bulle {
    var titre: String
    var texte: String
    var cible: Visite.Cible?
    /// Le morceau éclairé répond au doigt : c'est lui qu'on attend.
    var trouCliquable = false
    var principal: (String, () -> Void)?
    var secondaire: (String, () -> Void)?
    var tertiaire: (String, () -> Void)?
    /// Où se tient la bulle. Fixée par étape : déduite du trou, elle sautait
    /// d'un bord à l'autre pendant que la liste défilait.
    var enHaut = false
    /// Une touche n'importe où sur le voile fait avancer.
    var toucherPartout: (() -> Void)?
    /// La bulle se pose au-dessus de ce cadre au lieu du bas de l'écran.
    var auDessusDe: CGRect?
}


#if os(iOS)

// MARK: - La fenêtre

/// La fenêtre du voile. Une touche dans le trou, quand il est cliquable, passe
/// à la fenêtre de l'app en dessous ; toute autre touche reste ici, où le voile
/// l'avale et où la bulle a ses boutons.
final class FenetreDeVisite: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let visite = Visite.shared
        guard visite.active, !visite.masquee else { return nil }
        // Au scan, l'accueil répond partout, sauf sous « Plus tard ».
        if visite.etape == .scan {
            guard let lien = VoileDeVisite.cadrePlusTard, lien.contains(point) else { return nil }
            return super.hitTest(point, with: event)
        }
        if let trou = VoileDeVisite.trouCliquable, trou.contains(point) { return nil }
        return super.hitTest(point, with: event)
    }

    private static var fenetre: FenetreDeVisite?

    /// Posée une fois, au lancement, au-dessus de la fenêtre de l'app.
    static func installer(nfcReader: NFCReader, historyManager: HistoryManager) {
        guard fenetre == nil,
              let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene
        else { return }
        let f = FenetreDeVisite(windowScene: scene)
        f.windowLevel = .normal + 1
        f.backgroundColor = .clear
        let hote = UIHostingController(rootView: VoileDeVisite(nfcReader: nfcReader, historyManager: historyManager))
        hote.view.backgroundColor = .clear
        f.rootViewController = hote
        f.isHidden = false
        fenetre = f
    }

    /// Le cadre de l'onglet Historique dans la barre d'onglets de l'app : la
    /// barre ne se signale pas comme une vue SwiftUI.
    static func cadreOngletHistorique() -> CGRect? {
        guard let scene = fenetre?.windowScene,
              let app = scene.windows.first(where: { !($0 is FenetreDeVisite) }) else { return nil }
        func chercher(_ v: UIView) -> UITabBar? {
            if let barre = v as? UITabBar, !barre.isHidden { return barre }
            for s in v.subviews { if let b = chercher(s) { return b } }
            return nil
        }
        guard let barre = chercher(app) else { return nil }
        // Les boutons d'onglet eux-mêmes, icône et libellé compris. La barre
        // en porte deux jeux superposés : un par abscisse suffit.
        var boutons: [CGRect] = []
        func boutonsDe(_ v: UIView) {
            if String(describing: type(of: v)).contains("TabButton") {
                let c = v.convert(v.bounds, to: nil)
                if !boutons.contains(where: { abs($0.minX - c.minX) < 1 }) { boutons.append(c) }
                return
            }
            v.subviews.forEach(boutonsDe)
        }
        boutonsDe(barre)
        boutons.sort { $0.minX < $1.minX }
        return boutons.count == 3 ? boutons[1] : nil
    }
}


// MARK: - Le voile

struct VoileDeVisite: View {
    @ObservedObject var nfcReader: NFCReader
    @ObservedObject var historyManager: HistoryManager
    @ObservedObject private var visite = Visite.shared
    @ObservedObject private var lesCadres = CadresDeVisite.shared
    @ObservedObject private var gps = LocationProvider.shared
    @AppStorage(HistoryManager.settingKey) private var isHistoryEnabled = false
    @AppStorage(LocationProvider.settingKey) private var locateOnScan = false
    @AppStorage(PartageArrets.settingKey) private var partageArrets = false

    /// Le trou où une touche passe à l'app, lu par la fenêtre.
    static var trouCliquable: CGRect?
    /// Le lien « Plus tard » de l'étape du scan, seul endroit qui répond ici.
    static var cadrePlusTard: CGRect?

    @State private var attendLaPosition = false
    @State private var cadreOnglet: CGRect?

    var body: some View {
        GeometryReader { geo in
            if let etape = visite.etape, Visite.pagesPleines.contains(etape) {
                let _ = Self.retenir(nil)
                // Le fond reste pendant que les pages se fondent l'une dans
                // l'autre : sans lui, l'app transparaissait entre deux.
                ZStack {
                    Color(.systemBackground)
                    pagePleine(etape)
                        .transition(.opacity)
                }
            } else if visite.etape == .scan, !nfcReader.isScanning, !nfcReader.isReadComplete {
                let _ = Self.retenir(nil)
                plusTard
            } else if let etape = visite.etape, etape != .scan, !visite.masquee, !nfcReader.isScanning {
                let bulle = bulle(etape)
                let trou = bulle.cible.flatMap(cadre)
                let rayon = bulle.cible.flatMap { c in trou.map { visite.rayon(c, cadre: $0) } } ?? 0
                let _ = Self.retenir(bulle.trouCliquable ? trou : nil)
                ZStack {
                    voile(trou: trou, rayon: rayon, toucher: bulle.toucherPartout)
                    vueBulle(bulle, taille: geo.size)
                }
                .transition(.opacity)
            } else {
                let _ = Self.retenir(nil)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.3), value: visite.etape)
        .onChange(of: gps.authorization) { _, statut in
            guard attendLaPosition, statut != .notDetermined else { return }
            attendLaPosition = false
            visite.suivante()
        }
        // La carte est lue : la sienne, ou celle de test.
        .onChange(of: nfcReader.isReadComplete) { _, lue in
            guard lue, visite.etape == .scan else { return }
            visite.carteMontree = nfcReader.cardID
            visite.sansSpeciaux = nfcReader.tagSpecialEvents.isEmpty
            visite.suivante()
        }
        #if targetEnvironment(simulator)
        .task(id: visite.etape) { await piloter() }
        #endif
        .task(id: visite.etape) {
            // La barre d'onglets se cherche une fois posée.
            if visite.etape == .ongletHistorique {
                // La carte de test attend dans l'historique, en tête de liste,
                // même quand c'est la sienne qu'on a scannée.
                historyManager.ajouterCarteDeDemo()
                cadreOnglet = FenetreDeVisite.cadreOngletHistorique()
            }
        }
    }

    /// Bonjour, l'historique et la position : des pages entières, avant l'app.
    private func pagePleine(_ etape: Visite.Etape) -> some View {
        let (symbole, titre, texte, oui, non): (String, String, String, (String, () -> Void), (String, () -> Void)?) = {
            switch etape {
            case .historique:
                return ("clock.arrow.circlepath", "On garde l'historique ?",
                        "Ta carte ne retient que tes trois derniers passages, puis elle efface. Si l'app garde chaque scan, elle peut recoller tes trajets jour après jour.\n\nPense à scanner ta carte régulièrement : c'est ce qui rend l'historique fiable. Tout reste sur ton téléphone.",
                        ("Oui, garder l'historique", {
                            isHistoryEnabled = true
                            visite.suivante()
                        }),
                        ("Non merci", { visite.suivante() }))
            case .localisation:
                return ("location.fill", "Localisation",
                        "Certaines lignes de bus ne partagent pas leurs arrêts publiquement. Avec ta position GPS au moment du scan, l'app te propose de retenir cet arrêt pour tes prochains scans.\n\nTa position reste sur ton téléphone.",
                        ("Activer la localisation", activerLaPosition),
                        ("Plus tard", { visite.suivante() }))
            case .partage:
                let repondre = { (oui: Bool) in
                    UserDefaults.standard.set(true, forKey: PartageArrets.demandeKey)
                    partageArrets = oui
                    Task {
                        if oui { await PartageArrets.shared.synchroniser() }
                        else { await PartageArrets.shared.eteindre() }
                    }
                    visite.suivante()
                }
                let reglages = visite.partageSeul ? "\n\nTu peux changer d'avis dans les Réglages." : ""
                return ("person.2.fill", visite.partageSeul ? "Nouveau : on partage les arrêts ?" : "On partage les arrêts ?",
                        "Quand tu nommes un arrêt inconnu, les autres le reçoivent, et toi tu reçois les leurs.\n\nC'est anonyme et chiffré. Ni ta carte, ni tes horaires, ni ta position ne partent, et personne ne peut reconstituer tes arrêts ou tes trajets depuis le serveur." + reglages,
                        ("Oui, envoyer et recevoir", { repondre(true) }),
                        ("Non, ne rien partager", { repondre(false) }))
            default:
                return ("wave.3.forward", "NaviReader",
                        "NaviReader lit ta carte Navigo : forfait, derniers passages et heures de validation.",
                        ("C'est parti", { visite.suivante() }),
                        ("Ignorer", { visite.terminer() }))
            }
        }()
        return VStack(spacing: 0) {
            Spacer()
            Image(systemName: symbole)
                .font(.system(size: 58, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 116, height: 116)
                .background(Circle().fill(Color.accentColor.opacity(0.12)))
                .padding(.bottom, 28)
            Text(titre)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .padding(.bottom, 14)
            Text(texte)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(action: oui.1) {
                Text(oui.0)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if let non {
                Button(non.0, action: non.1)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 60)
        .padding(.bottom, 30)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(etape)
    }

    /// L'étape du scan : l'accueil de l'app, tel quel, et de quoi s'en passer.
    private var plusTard: some View {
        Button("Plus tard") { montrerLaCarteDeTest() }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Self.cadrePlusTard = $0 }
            .padding(.bottom, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private static func retenir(_ trou: CGRect?) {
        trouCliquable = trou
    }

    private func cadre(_ cible: Visite.Cible) -> CGRect? {
        if cible == .ongletHistorique { return cadreOnglet }
        return visite.cadre(cible)
    }

    // MARK: Dessin

    /// Un seul tracé, plein autour du trou, que le ressort fait glisser d'une
    /// cible à l'autre et suivre pendant que la liste défile. Un masque
    /// composité, refait à chaque image, saccadait.
    private func voile(trou: CGRect?, rayon: CGFloat, toucher: (() -> Void)?) -> some View {
        let forme = trou ?? CGRect(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY, width: 0, height: 0)
        return ZStack {
            VoileTroue(trou: forme, rayon: rayon)
                .fill(.black.opacity(0.4), style: FillStyle(eoFill: true))
            ContourDuTrou(trou: forme, rayon: rayon)
                .stroke(.white.opacity(trou == nil ? 0 : 0.9), lineWidth: 2)
                .allowsHitTesting(false)
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.92), value: forme)
        .animation(.spring(response: 0.32, dampingFraction: 0.92), value: rayon)
        // Le voile avale les touches : la fenêtre ne laisse passer que celles
        // du trou.
        .contentShape(Rectangle())
        .onTapGesture { toucher?() }
    }

    /// La bulle reste en place d'une étape à l'autre : seul son contenu change.
    private func vueBulle(_ bulle: Bulle, taille: CGSize) -> some View {
        let enHaut = bulle.enHaut
        // Posée au-dessus de la barre d'onglets, elle s'arrondit partout.
        let leve = bulle.auDessusDe.map { taille.height - $0.minY + 24 } ?? 0
        let bas: CGFloat = leve > 0 ? 30 : 0
        return VStack(alignment: .leading, spacing: 10) {
            Text(bulle.titre)
                .font(.title3.bold())
            if !bulle.texte.isEmpty {
                Text(bulle.texte)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let principal = bulle.principal {
                Button(action: principal.1) {
                    Text(principal.0)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 6)
            }
            if let secondaire = bulle.secondaire {
                Button(secondaire.0, action: secondaire.1)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, bulle.principal == nil ? 6 : 0)
            }
            if let tertiaire = bulle.tertiaire {
                Button(tertiaire.0, action: tertiaire.1)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, enHaut ? 70 : 24)
        .padding(.bottom, enHaut || leve > 0 ? 24 : 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Une feuille sur toute la largeur, collée au bord, arrondie du seul
        // côté de l'écran.
        .background(
            UnevenRoundedRectangle(topLeadingRadius: enHaut ? 0 : 30, bottomLeadingRadius: enHaut ? 30 : bas,
                                   bottomTrailingRadius: enHaut ? 30 : bas, topTrailingRadius: enHaut ? 0 : 30,
                                   style: .continuous)
                .fill(.background)
                .shadow(color: .black.opacity(0.2), radius: 16, y: enHaut ? 6 : -6)
        )
        .padding(.horizontal, leve > 0 ? 12 : 0)
        .padding(.bottom, leve)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: enHaut ? .top : .bottom)
    }

    // MARK: Les étapes

    private func bulle(_ etape: Visite.Etape) -> Bulle {
        switch etape {
        // Pages pleines et accueil de l'app : pas de bulle.
        case .bienvenue, .historique, .localisation, .partage, .scan:
            return Bulle(titre: "", texte: "")
        case .personnaliser:
            // Sans historique, la carte n'est rangée nulle part : rien à nommer.
            if historyManager.history.contains(where: { $0.cardID == nfcReader.cardID }) {
                return Bulle(titre: "Personnalise ta carte",
                             texte: "Choisis un design, puis donne-lui un nom pour la retrouver dans l'historique.",
                             cible: .carteImage,
                             principal: ("Suivant", { visite.demande = .image }),
                             secondaire: ("Ignorer", suivant))
            }
            return Bulle(titre: "Carte lue",
                         texte: "Sans historique, l'app ne garde pas la carte, donc pas de nom ni d'image. Ça s'active quand tu veux dans les Réglages.",
                         principal: ("Suivant", suivant), toucherPartout: suivant)
        case .contrat:
            return info("Ton forfait",
                        "Ce qui est chargé sur ta carte : le forfait, ses zones et jusqu'à quand il marche.",
                        .contrats)
        case .evenements:
            return info("Tes derniers passages",
                        "Chaque validation, avec l'arrêt, la ligne et l'heure.",
                        .evenements)
        case .speciaux:
            return info("Les cas à part",
                        "La carte garde aussi de côté les validations refusées, comme une double validation.",
                        .speciaux)
        case .ongletHistorique:
            return Bulle(titre: "Direction l'historique",
                         texte: "Touche l'onglet Historique.",
                         cible: .ongletHistorique, trouCliquable: true,
                         auDessusDe: cadreOnglet)
        case .carteDemo:
            return Bulle(titre: "Tes cartes",
                         texte: "Ici tu retrouves toutes les cartes que tu as scannées. On t'en a ajouté une de test, « \(CarteDeDemo.nom) », avec quelques jours de trajets dans Paris.",
                         cible: .ligneDemo, trouCliquable: true,
                         principal: ("Suivant", { visite.demande = .ouvrirDemo }))
        case .calculateur:
            return Bulle(titre: "Ça te revient à combien ?",
                         texte: "Le calculateur regarde tes trajets du mois et te dit si ton forfait vaut le coup.",
                         cible: .calculateur, trouCliquable: true,
                         principal: ("Suivant", { visite.demande = .calculateur }))
        case .pageCalculateur:
            return info("Mois par mois",
                        "Ce que tes trajets auraient coûté au ticket, comparé à ton forfait.",
                        .pageCalculateur)
        case .reconstituer:
            return Bulle(titre: "Ton historique de validations",
                         texte: "L'app recolle les passages de chaque scan pour retrouver tes trajets.",
                         cible: .reconstituer, trouCliquable: true,
                         principal: ("Suivant", { visite.demande = .voyages }))
        case .voyages:
            return info("Tes trajets, jour par jour",
                        "Cet historique se construit avec tes scans. Ta carte n'en garde que trois, alors scanne-la régulièrement : plus tu scannes, plus il est complet.",
                        .listeVoyages)
        case .apercuCarte:
            return Bulle(titre: "Et sur la carte",
                         texte: "",
                         cible: .apercuCarte, trouCliquable: true,
                         principal: ("Suivant", { visite.demande = .carteEnGrand }))
        case .carteEnGrand:
            return Bulle(titre: "Tous tes trajets, sur le plan",
                         texte: "Zoome, et remonte dans le temps avec le curseur.\n\nDernier conseil : scanne ta carte après chaque trajet. Elle n'en garde que trois, l'app se souvient du reste.",
                         cible: .carteEnGrand, principal: ("Terminer", { visite.terminer() }))
        }
    }

    private func suivant() { visite.suivante() }

    /// Une étape qui ne fait que montrer : « Suivant », ou une touche n'importe
    /// où sur le voile.
    private func info(_ titre: String, _ texte: String, _ cible: Visite.Cible, enHaut: Bool = false) -> Bulle {
        Bulle(titre: titre, texte: texte, cible: cible,
              principal: ("Suivant", suivant), enHaut: enHaut, toucherPartout: suivant)
    }

    #if targetEnvironment(simulator)
    /// Au simulateur, `-visiteAuto YES` joue la présentation seule, une étape
    /// toutes les quatre secondes : le bouton de la bulle, ou une touche au
    /// centre du trou, passée par l'accessibilité de la fenêtre de l'app —
    /// c'est ce qui est sous le trou qui répond, comme sous le doigt.
    private func piloter() async {
        guard UserDefaults.standard.bool(forKey: "visiteAuto"), let etape = visite.etape else { return }
        print("VISITE \(Date().timeIntervalSince1970) \(etape)")
        try? await Task.sleep(for: .seconds(4))
        guard !Task.isCancelled, visite.etape == etape else { return }
        let b = bulle(etape)
        if etape == .historique { isHistoryEnabled = true }
        if etape == .personnaliser { return visite.suivante() }
        if Visite.pagesPleines.contains(etape) { return visite.suivante() }
        // Avec `-debugCarte`, un scan simulé de cette carte ; sinon la carte de test.
        if etape == .scan {
            if UserDefaults.standard.string(forKey: "debugCarte") != nil {
                return nfcReader.beginScanning(historyManager: historyManager)
            }
            return montrerLaCarteDeTest()
        }
        // La barre d'onglets ne répond pas à l'accessibilité au point touché.
        if etape == .ongletHistorique { visite.ongletDemande = 1; return }
        // Le choix d'un design ouvre une feuille : le pilote ne la remplit pas.
        if etape == .personnaliser { return visite.suivante() }
        if b.trouCliquable, b.principal == nil, let trou = b.cible.flatMap(cadre) {
            toucher(CGPoint(x: trou.midX, y: trou.midY))
        } else if let principal = b.principal {
            principal.1()
        }
    }

    private func toucher(_ point: CGPoint) {
        guard let app = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.windows.first { !($0 is FenetreDeVisite) } }).first
        else { return }
        let element = app.accessibilityHitTest(point, event: nil) as? NSObject
        print("VISITE touche \(point) → \(element?.accessibilityLabel ?? "rien")")
        _ = element?.accessibilityActivate()
    }
    #endif

    // MARK: Les gestes

    private func activerLaPosition() {
        locateOnScan = true
        // Déjà tranché par iOS : rien à attendre.
        guard gps.authorization == .notDetermined else { return visite.suivante() }
        attendLaPosition = true
        gps.requestPermission()
    }

    /// Faute de carte, celle de test : rangée dans l'historique comme une
    /// carte lue, et affichée à sa place.
    private func montrerLaCarteDeTest() {
        historyManager.ajouterCarteDeDemo()
        if let donnees = CarteDeDemo.donnees {
            nfcReader.importJSON(from: donnees, historyManager: historyManager)
        }
    }
}
#endif


// MARK: - Le trou, animé

/// Un rectangle arrondi qui s'anime d'un cadre à l'autre, coins compris.
private protocol TrouAnimable: Shape {
    var trou: CGRect { get set }
    var rayon: CGFloat { get set }
}

extension TrouAnimable {
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>,
                                       AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get {
            AnimatablePair(AnimatablePair(trou.minX, trou.minY),
                           AnimatablePair(AnimatablePair(trou.width, trou.height), rayon))
        }
        set {
            trou = CGRect(x: newValue.first.first, y: newValue.first.second,
                          width: newValue.second.first.first, height: newValue.second.first.second)
            rayon = newValue.second.second
        }
    }
}

private struct VoileTroue: TrouAnimable {
    var trou: CGRect
    var rayon: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addRoundedRect(in: trou, cornerSize: CGSize(width: rayon, height: rayon), style: .continuous)
        return p
    }
}

private struct ContourDuTrou: TrouAnimable {
    var trou: CGRect
    var rayon: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(roundedRect: trou, cornerRadius: rayon, style: .continuous)
    }
}


#if os(iOS)
/// Une vue UIKit vide sous la cible, qui la rattache à la liste qui la porte.
private struct RepereUIKit: UIViewRepresentable {
    let cible: Visite.Cible
    let cle: String

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        CadresDeVisite.shared.noterVue(cible, cle, v)
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {}

    static func dismantleUIView(_ v: UIView, coordinator: ()) {}
}
#endif
