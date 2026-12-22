//
//  PartageArrets.swift
//  metroreader
//

import Foundation
import CryptoKit
import DeviceCheck
import Security


/// Le partage des arrêts nommés à la main : un seul réglage, qui envoie et
/// reçoit, ou ne fait rien.
///
/// Rien n'identifie l'utilisateur. App Attest prouve au serveur qu'une vraie
/// copie de l'app lui parle, par une clé que l'iPhone fabrique et garde ; et
/// chaque arrêt part sous une empreinte différente, tirée d'un secret qui ne
/// quitte pas l'appareil. Ni la carte, ni l'heure, ni la position ne partent :
/// seulement ce que la carte annonce de l'arrêt, le nom choisi, comment il l'a
/// été, et si la position du scan le confirmait.
///
/// Le code du serveur est public : https://github.com/CelianF/metroreaderserver
actor PartageArrets {
    static let shared = PartageArrets()

    /// Éteint par défaut : rien ne part ni n'arrive sans un oui.
    static let settingKey = "partageArrets"
    /// Vrai une fois la question posée : par la présentation, par l'écran de
    /// mise à jour, ou par les Réglages.
    static let demandeKey = "partageArretsDemande"
    /// Vrai quand le serveur a écarté cet appareil.
    static let banniKey = "partageArretsBanni"
    /// Combien d'arrêts de cet iPhone sont sur le serveur.
    static let nombreKey = "partageArretsNombre"
    private static let cleKey = "partageArretsCle"
    private static let etagKey = "partageArretsEtag"
    private static let recuKey = "partageArretsRecu"
    private static let etagCorrectionsKey = "partageCorrectionsEtag"
    private static let recuCorrectionsKey = "partageCorrectionsRecu"

    static var actif: Bool { UserDefaults.standard.bool(forKey: settingKey) }

    private static let serveur = URL(string: "https://navireader.transiplan.fr/v1/")!
    private static let lotMax = 100
    private static let modes: Set<String> = ["Bus urbain", "Bus interurbain", "Tramway", "Métro", "Train"]

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    enum Echec: Error { case refus(Int, String), indisponible }

    // MARK: Ce qui part

    /// Un arrêt tel que le serveur l'attend.
    struct Envoi: Codable, Equatable {
        let exploitant: Int
        let mode: String
        var ligne: String?
        var course: Int?
        let code: Int
        var tag: String
        var nom: String?
        var origine: String?
        var gps: Bool?

        /// Ce qui désigne l'arrêt, comme le serveur le range : par ligne sur un
        /// bus ou un tram, sur le réseau entier pour le rail.
        var cle: String {
            let ou = NavigoStations.numeroteParLigne(mode) ? (ligne ?? course.map { "c\($0)" } ?? "") : ""
            return "\(exploitant)|\(mode)|\(ou)|\(code)"
        }

        /// Le même, réduit à ce qu'il faut pour le désigner.
        var designation: Envoi {
            Envoi(exploitant: exploitant, mode: mode, ligne: ligne, course: course, code: code, tag: tag)
        }
    }

    /// Ce que le serveur a déjà reçu d'ici, et ce qu'il doit oublier.
    private struct Etat: Codable {
        var envoyes: [String: Envoi] = [:]
        var aRetirer: [String: Envoi] = [:]
    }

    private static let url = Persistance.documents.appendingPathComponent("partage-arrets.json")

    private var etat: Etat = {
        guard let data = try? Data(contentsOf: PartageArrets.url) else { return Etat() }
        return (try? JSONDecoder().decode(Etat.self, from: data)) ?? Etat()
    }()

    private func retenir() {
        try? JSONEncoder().encode(etat).write(to: Self.url, options: .atomic)
        UserDefaults.standard.set(etat.envoyes.count, forKey: Self.nombreKey)
    }

    /// La ligne IDFM de cette course : celle que l'utilisateur a nommée, sinon
    /// celle du référentiel, comme à l'affichage.
    static func ligne(_ provider: Int, _ course: Int, _ mode: String) -> String? {
        if let saisie = ManualEntries.shared.lineEntry(provider: provider, route: course, mode: mode) {
            return saisie.publicId
        }
        return NavigoLines.find(provider, course, mode)?.public_id
    }

    private static func envoi(_ report: StopReport, secret: SymmetricKey) -> Envoi? {
        let mode = report.mode == "RER" ? "Train" : report.mode
        guard modes.contains(mode), report.providerId > 0,
              // Le référentiel le nomme déjà : rien à apprendre à personne.
              NavigoStations.find(report.providerId, report.routeNumber, report.locationId, mode) == nil
        else { return nil }
        let origine: String
        switch report.source {
        case .gps: origine = "gps"
        case .ligne: origine = "ligne"
        case .manuelle: origine = "manuelle"
        case .backend: origine = "communaute"
        case .nonAffiche: return nil
        case nil: origine = "inconnue"
        }
        let parLigne = NavigoStations.numeroteParLigne(mode)
        guard !parLigne || report.routeNumber != nil else { return nil }
        var envoi = Envoi(exploitant: report.providerId, mode: mode,
                          ligne: report.routeNumber.flatMap { ligne(report.providerId, $0, report.mode) },
                          course: parLigne ? report.routeNumber : nil,
                          code: report.locationId, tag: "", nom: report.stationName, origine: origine,
                          gps: report.confirmeParGPS ?? (report.source == .gps))
        envoi.tag = Data(HMAC<SHA256>.authenticationCode(for: Data(envoi.cle.utf8), using: secret))
            .base64EncodedString()
        return envoi
    }

    // MARK: Quand

    private var attente: Task<Void, Never>?
    private var enCours = false

    /// Une saisie vient de changer : on laisse le temps de se reprendre.
    func prevoir() {
        attente?.cancel()
        attente = Task {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            await synchroniser()
        }
    }

    /// Une saisie supprimée se retire aussi du serveur.
    func oublier(_ report: StopReport) async {
        guard let secret = Self.secret(),
              let envoi = await MainActor.run(body: { Self.envoi(report, secret: secret) }),
              let parti = etat.envoyes.removeValue(forKey: envoi.cle) else { return }
        etat.aRetirer[parti.cle] = parti
        retenir()
        prevoir()
    }

    /// Reçoit, retire, envoie. Tout échec attend la prochaine ouverture.
    func synchroniser() async {
        guard !enCours else { return }
        enCours = true
        defer { enCours = false }
        // Chacun de son côté : un envoi refusé n'empêche pas de recevoir. Un
        // retrait demandé, lui, se fait même partage éteint.
        await tenter("réception") { if Self.actif { try await recevoir() } }
        await tenter("corrections") { if Self.actif { try await recevoirLesCorrections() } }
        await tenter("envoi") { if Self.actif { try await envoyer() } }
        await tenter("retrait") { try await retirer() }
    }

    private func tenter(_ quoi: String, _ action: () async throws -> Void) async {
        do { try await action() } catch { print("Partage des arrêts, \(quoi) : \(error)") }
    }

    /// Éteint : l'app oublie ce qu'elle a reçu. Ce qui est parti reste, sauf
    /// demande de retrait.
    func eteindre() async {
        attente?.cancel()
        ArretsCommunaute.shared.effacer()
        CorrectionsServeur.effacer()
        for cle in [Self.etagKey, Self.recuKey, Self.etagCorrectionsKey, Self.recuCorrectionsKey] {
            UserDefaults.standard.removeObject(forKey: cle)
        }
        await prevenirLesVues()
    }

    /// Retire du serveur tout ce que cet iPhone y a mis. Vrai si c'est fait.
    func retirerTout() async -> Bool {
        etat.aRetirer.merge(etat.envoyes) { _, neuf in neuf }
        etat.envoyes = [:]
        retenir()
        do { try await retirer() } catch { print("Retrait : \(error)") }
        return etat.aRetirer.isEmpty
    }

    private func prevenirLesVues() async {
        await MainActor.run { ManualEntries.shared.signalerLaCommunaute() }
    }

    // MARK: Échanges

    private func recevoir() async throws {
        // Lisible sur le web, la liste montrerait les quartiers des premiers à
        // partager : le serveur ne la donne qu'à l'app.
        let neuve = try await telecharger("arrets", existe: ArretsCommunaute.shared.existe,
                                          etag: Self.etagKey, recu: Self.recuKey,
                                          garder: ArretsCommunaute.shared.remplacer)
        if neuve { await prevenirLesVues() }
    }

    private func recevoirLesCorrections() async throws {
        _ = try await telecharger("corrections", existe: CorrectionsServeur.existe,
                                  etag: Self.etagCorrectionsKey, recu: Self.recuCorrectionsKey,
                                  garder: CorrectionsServeur.remplacer)
    }

    /// Un fichier entier, au plus une fois par heure, par une demande signée comme
    /// un envoi. Vrai quand une version neuve est rangée.
    private func telecharger(_ route: String, existe: Bool, etag: String, recu: String,
                             garder: (Data) -> Bool) async throws -> Bool {
        let reglages = UserDefaults.standard
        if existe, let date = reglages.object(forKey: recu) as? Date, abs(date.timeIntervalSinceNow) < 3600 { return false }
        let (data, http) = try await poster(route, Lecture(etag: existe ? reglages.string(forKey: etag) : nil))
        // Le partage a pu s'éteindre pendant la requête.
        guard Self.actif else { return false }
        // 204 : rien n'a changé.
        let neuve = http.statusCode != 204
        if neuve {
            guard garder(data) else { throw Echec.indisponible }
            reglages.set(http.value(forHTTPHeaderField: "ETag"), forKey: etag)
        }
        reglages.set(Date(), forKey: recu)
        return neuve
    }

    private func envoyer() async throws {
        guard !UserDefaults.standard.bool(forKey: Self.banniKey), let secret = Self.secret() else { return }
        let saisies = await MainActor.run {
            ManualEntries.shared.stops.compactMap { Self.envoi($0, secret: secret) }
        }
        // La plus récente d'abord dans le journal : c'est elle qui vaut.
        var vus = Set<String>()
        let nouveaux = saisies.filter { vus.insert($0.cle).inserted && etat.envoyes[$0.cle] != $0 }
        retirerLesDoublons(de: nouveaux)
        for debut in stride(from: 0, to: nouveaux.count, by: Self.lotMax) {
            guard Self.actif else { return }
            let lot = Array(nouveaux[debut..<min(debut + Self.lotMax, nouveaux.count)])
            try await poster("contributions", ["arrets": lot])
            for envoi in lot { etat.envoyes[envoi.cle] = envoi }
            retenir()
        }
    }

    /// La même saisie déjà partie sous une autre empreinte — la ligne a été
    /// nommée depuis, ou l'iPhone a changé — compterait deux fois.
    private func retirerLesDoublons(de nouveaux: [Envoi]) {
        for neuf in nouveaux {
            for (cle, ancien) in etat.envoyes
            where ancien.tag != neuf.tag && ancien.exploitant == neuf.exploitant && ancien.mode == neuf.mode
                && ancien.code == neuf.code && ancien.course == neuf.course {
                etat.envoyes[cle] = nil
                etat.aRetirer[cle] = ancien
            }
        }
    }

    private func retirer() async throws {
        while !etat.aRetirer.isEmpty {
            let lot = Array(etat.aRetirer.values.prefix(Self.lotMax))
            try await poster("retrait", ["arrets": lot.map(\.designation)])
            for envoi in lot { etat.aRetirer[envoi.cle] = nil }
            retenir()
        }
    }

    /// Signale à la modération un nom qui n'a rien à faire là.
    func signaler(_ arret: ArretCommunaute) async -> Bool {
        guard let nom = arret.nom, let secret = Self.secret() else { return false }
        var envoi = Envoi(exploitant: arret.exploitant, mode: arret.mode, ligne: arret.ligne,
                          course: arret.course, code: arret.code, tag: "")
        envoi.tag = Data(HMAC<SHA256>.authenticationCode(for: Data(envoi.cle.utf8), using: secret))
            .base64EncodedString()
        do {
            try await poster("signalements", Signalement(arret: envoi, nom: nom))
            return true
        } catch {
            return false
        }
    }

    private struct Signalement: Encodable { let arret: Envoi; let nom: String }
    private struct Lecture: Encodable { let etag: String? }

    // MARK: App Attest

    private struct Defi: Decodable { let defi: String }
    private struct Erreur: Decodable { let erreur: String }
    private struct Inscription: Encodable { let defi, cle, attestation: String; let jeton: String? }
    /// Le contenu, le défi et le jeton dans le même objet : tout est signé.
    private struct Signe<T: Encodable>: Encodable {
        let contenu: T
        let defi: String
        let jeton: String?

        enum Cles: String, CodingKey { case defi, jeton }

        func encode(to encoder: Encoder) throws {
            try contenu.encode(to: encoder)
            var c = encoder.container(keyedBy: Cles.self)
            try c.encode(defi, forKey: .defi)
            try c.encodeIfPresent(jeton, forKey: .jeton)
        }
    }

    private func requete(_ route: String, corps: Data? = nil, entetes: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        var r = URLRequest(url: Self.serveur.appendingPathComponent(route))
        if let corps {
            r.httpMethod = "POST"
            r.httpBody = corps
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (nom, valeur) in entetes { r.setValue(valeur, forHTTPHeaderField: nom) }
        let (data, reponse) = try await session.data(for: r)
        guard let http = reponse as? HTTPURLResponse else { throw Echec.indisponible }
        guard (200..<300).contains(http.statusCode) else {
            let erreur = (try? JSONDecoder().decode(Erreur.self, from: data))?.erreur ?? ""
            if erreur == "banni" { UserDefaults.standard.set(true, forKey: Self.banniKey) }
            throw Echec.refus(http.statusCode, erreur)
        }
        return (data, http)
    }

    private func demanderUnDefi() async throws -> String {
        try JSONDecoder().decode(Defi.self, from: await requete("defi").0).defi
    }

    /// Ce qui laisse Apple, et Apple seule, reconnaître un appareil banni.
    private func jeton() async -> String? {
        guard DCDevice.current.isSupported else { return nil }
        return try? await DCDevice.current.generateToken().base64EncodedString()
    }

    /// La clé de cette installation, attestée par Apple au premier envoi.
    private func cleAttestee() async throws -> String {
        if let connue = UserDefaults.standard.string(forKey: Self.cleKey) { return connue }
        let service = DCAppAttestService.shared
        // Absent du simulateur : rien n'y part ni n'y arrive.
        guard service.isSupported else { throw Echec.indisponible }
        let cle = try await service.generateKey()
        let defi = try await demanderUnDefi()
        let attestation = try await service.attestKey(cle, clientDataHash: Data(SHA256.hash(data: Data(defi.utf8))))
        let corps = try JSONEncoder().encode(Inscription(defi: defi, cle: cle,
                                                         attestation: attestation.base64EncodedString(),
                                                         jeton: await jeton()))
        _ = try await requete("appareils", corps: corps)
        UserDefaults.standard.set(cle, forKey: Self.cleKey)
        return cle
    }

    @discardableResult
    private func poster<T: Encodable>(_ route: String, _ contenu: T,
                                      encore: Bool = true) async throws -> (Data, HTTPURLResponse) {
        do {
            let cle = try await cleAttestee()
            let defi = try await demanderUnDefi()
            let corps = try JSONEncoder().encode(Signe(contenu: contenu, defi: defi, jeton: await jeton()))
            let signature = try await DCAppAttestService.shared
                .generateAssertion(cle, clientDataHash: Data(SHA256.hash(data: corps)))
            return try await requete(route, corps: corps,
                                     entetes: ["X-Cle": cle, "X-Signature": signature.base64EncodedString()])
        } catch {
            // Une clé perdue — app restaurée sur un autre iPhone, appareil oublié
            // du serveur après un an — se refait, une fois.
            let perdue: Bool
            if case Echec.refus(_, "inconnu") = error { perdue = true } else {
                perdue = (error as? DCError)?.code == .invalidKey
            }
            guard perdue, encore else { throw error }
            UserDefaults.standard.removeObject(forKey: Self.cleKey)
            return try await poster(route, contenu, encore: false)
        }
    }

    // MARK: Le secret des empreintes

    /// Dans le trousseau, sur cet iPhone seulement : il survit à une
    /// réinstallation, pour que réinstaller ne donne pas une seconde voix.
    private static func secret() -> SymmetricKey? {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: "partage-arrets",
                                   kSecAttrAccount as String: "secret"]
        var lu: CFTypeRef?
        let statut = SecItemCopyMatching(base.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &lu)
        if statut == errSecSuccess, let data = lu as? Data { return SymmetricKey(data: data) }
        // Trousseau verrouillé : surtout ne pas en fabriquer un second.
        guard statut == errSecItemNotFound else { return nil }
        let neuf = SymmetricKey(size: .bits256)
        let ajout = base.merging([
            kSecValueData as String: neuf.withUnsafeBytes { Data($0) },
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(ajout as CFDictionary, nil) == errSecSuccess ? neuf : nil
    }
}
