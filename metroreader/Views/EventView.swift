//
//  EventView.swift
//  metroreader
//
//  Created by Antoine Souben-Fink on 07/02/2025.
//

import SwiftUI
import MapKit

struct EventView: View {
    var eventInfo: [String: Any] = [:]
    /// La transition que le trajet raconte, tirée par la liste de `Validations`,
    /// qui connaît les voisines ; rien pour une validation lue seule.
    var transition: String?
    /// La règle qui a décidé de cette transition, tirée de la même liste ; rien
    /// pour une validation lue seule, qui la retrouve d'elle-même.
    var regle: RegleDeTransition?
    var contractsInfos: [[String: Any]] = []

    // La résolution est refaite à chaque rendu et le journal est observé : ce
    // qu'on vient d'identifier s'affiche sans quitter l'écran.
    @ObservedObject private var entries = ManualEntries.shared
    @ObservedObject private var gps = LocationProvider.shared
    @AppStorage(LocationProvider.settingKey) private var locateOnScan = false
    @AppStorage(ModeDebug.donneesBrutes) private var afficheBrut = false
    @AppStorage(ModeDebug.base) private var baseBrute = BaseBrute.hexadecimal
    @AppStorage(ModeDebug.deverrouille) private var modeDebug = false
    @Environment(\.paysagePlie) private var paysagePlie
    @Environment(\.ecranDeplie) private var ecranDeplie
    private var enColonne: Bool { paysagePlie || ecranDeplie }
    /// La base des données brutes à afficher, rien quand elles sont masquées.
    private var brut: BaseBrute? { afficheBrut ? baseBrute : nil }
    @Environment(\.openURL) private var openURL

    @State private var cityName: String = "Loading..."
    @State private var identifying: Identification?
    /// La localisation vient d'être activée depuis cette fiche : la carte
    /// reste pour le confirmer, plutôt que de disparaître sans un mot.
    @State private var vientDActiver = false

    private enum Identification: Int, Identifiable {
        case stop, line, provider
        var id: Int { rawValue }
    }

    init(eventInfo: [String: Any] = [:], transition: String? = nil, regle: RegleDeTransition? = nil,
         contractsInfos: [[String: Any]] = []) {
        self.eventInfo = eventInfo
        self.transition = transition
        self.regle = regle
        self.contractsInfos = contractsInfos
    }

    private var event: ResolvedEvent { ResolvedEvent(eventInfo, transition: transition) }

    private var eventInstant: Date? { ResolvedEvent.instant(eventInfo) }

    /// Les pastilles de ligne, ou le mode quand aucune ligne n'est connue.
    @ViewBuilder
    private func modeOuLignes(_ event: ResolvedEvent) -> some View {
        if !event.routeCandidates.isEmpty {
            HStack(spacing: 6) {
                LineIcons(lines: event.routeCandidates)
                if let base = brut, let course = texteBrut([getKey(eventInfo, "EventRouteNumber")], en: base) {
                    course
                }
            }
        } else {
            Text("\(event.mode)")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.gray)
        }
    }

    var body: some View {
        let event = self.event
        List {
            Section {
                VStack(alignment: .center, spacing: 8) {
                    if event.location.found {
                        Text("\(event.location.name)")
                            .brut(getKey(eventInfo, "EventLocationId"), si: brut)
                            .font(.largeTitle)
                            .fontWeight(.bold)
                            .multilineTextAlignment(.center)
                            // Dans une colonne du Duo, plié couché ou déplié,
                            // « Denfert- / Rochereau » se coupait : le nom
                            // tient sur une ligne, quitte à rapetisser.
                            .lineLimit(enColonne ? 1 : nil)
                            .minimumScaleFactor(enColonne ? 0.5 : 1)
                            .frame(maxWidth: .infinity, alignment: .center)

                        // Les autres lignes de l'arrêt : celle qu'on a prise vient
                        // juste dessous, la répéter collait deux fois le même B.
                        let autresLignes = event.location.lines.filter { ligne in
                            !event.routeCandidates.contains { $0.public_id == ligne.public_id }
                        }
                        if !autresLignes.isEmpty {
                            LineIcons(lines: autresLignes)
                        }

                        // « Correspondance (voie publique) » ne tient pas à côté
                        // du mode : le libellé passe dessous plutôt que de se
                        // replier en deux lignes contre lui.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 0) {
                                modeOuLignes(event)
                                Text(" - \(interpretTransitionLabel(event.transition, mode: event.mode))")
                                    .brut(getKey(eventInfo, "EventCode"), si: brut)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundColor(.gray)
                            }
                            VStack(spacing: 4) {
                                modeOuLignes(event)
                                Text(interpretTransitionLabel(event.transition, mode: event.mode))
                                    .brut(getKey(eventInfo, "EventCode"), si: brut)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundColor(.gray)
                            }
                        }
                    } else {
                        HStack(spacing: 0) {
                            if !event.routeCandidates.isEmpty {
                                LineIcons(lines: event.routeCandidates, size: 50.0)
                                if let base = brut, let course = texteBrut([getKey(eventInfo, "EventRouteNumber")], en: base) {
                                    course.padding(.leading, 6)
                                }
                            } else {
                                Text("\(event.mode)")
                                    .font(.largeTitle)
                                    .fontWeight(.bold)
                            }
                        }

                        Text(interpretTransitionLabel(event.transition, mode: event.mode))
                            .brut(getKey(eventInfo, "EventCode"), si: brut)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(.gray)
                    }

                    // Deux pastilles côte à côte se liraient comme un arrêt
                    // desservi par deux lignes. Ici c'est l'inverse : une seule
                    // a été prise, et on ne sait pas laquelle.
                    if event.isLineAmbiguous {
                        Text("\(event.routeCandidates.count) lignes répondent à ce numéro de course : rien sur la carte ne dit laquelle tu as prise.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    // Ce que la carte annonce sans que le référentiel sache le
                    // nommer : chaque manque se comble ici, et la saisie se
                    // relit dans Réglages › Données.
                    if event.hasSomethingToIdentify {
                        VStack(spacing: 6) {
                            if event.isStopUnidentified, let locationId = event.locationId {
                                // Quand la position a été relevée au bon moment,
                                // l'arrêt le plus proche est presque toujours le
                                // bon : on le propose d'un bouton, et la liste
                                // reste à côté pour les cas où il ne l'est pas.
                                // Quand aucun relevé ne peut avoir lieu, la même
                                // carte le dit et propose de l'activer.
                                if let voisin = suggestion(pour: event) {
                                    suggestionCard(voisin, locationId: locationId, event: event)
                                } else if localisationAActiver || vientDActiver {
                                    activationCard(locationId: locationId)
                                } else {
                                    identifyButton("Arrêt inconnu (\(locationId))", icon: "mappin.slash") {
                                        identifying = .stop
                                    }
                                }
                            }
                            if event.isLineUnidentified, let routeNumber = event.routeNumber {
                                // La position du scan désigne les lignes qui
                                // passent là : celle qui porte le numéro annoncé
                                // vient en tête, les autres se choisissent sur
                                // place.
                                let proches = lignesProches(pour: event)
                                if !proches.isEmpty {
                                    LigneDetectee(propositions: proches, routeNumber: routeNumber,
                                                  ajouter: { ajouterLigne($0, pour: event) },
                                                  autre: { identifying = .line })
                                } else {
                                    identifyButton("Ligne inconnue (\(routeNumber))", icon: "arrow.triangle.swap") {
                                        identifying = .line
                                    }
                                }
                            }
                            if event.isProviderUnidentified {
                                identifyButton("Réseau inconnu (\(event.providerId))", icon: "building.2") {
                                    identifying = .provider
                                }
                            }
                        }
                        .padding(.top, 4)
                    }

                    // Nommé par d'autres : on le dit, et on demande un avis.
                    if let avis = event.communaute {
                        AvisCommunaute(arret: avis,
                                       confirmer: { confirmer(avis, pour: event) },
                                       corriger: { identifying = .stop })
                    }

                    if let resultat = interpretEventResult(of: eventInfo) {
                        Text(resultat)
                            .brut(getKey(eventInfo, "EventResult"), si: brut)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                    }
                    
                    Text("\(interpretDate(getKey(eventInfo, "EventDateStamp") ?? "")) \(interpretTime(getKey(eventInfo, "EventTimeStamp") ?? ""))")
                        .brut(getKey(eventInfo, "EventDateStamp"), getKey(eventInfo, "EventTimeStamp"), si: brut)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)

                    // Un arrêt inconnu n'a rien à contester ; un arrêt écarté,
                    // lui, peut revenir.
                    if event.isBus, event.location.found || event.isStopIgnored {
                        MauvaisArret(eventInfo: eventInfo, event: event)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.white.opacity(0.0))
            }
            
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    if let contrat = contratDesigne(par: eventInfo, parmi: contractsInfos) {
                        Text("Payé avec \(interpretTariff(getKey(contrat, "ContractTariff") ?? "", getKey(contrat, "ContractValidityEndDate") ?? ""))")
                            .brut(getKey(eventInfo, "EventContractPointer"), getKey(contrat, "ContractTariff"), si: brut)
                            .fontWeight(.semibold)
                    }
                    else {
                        Text("Payé avec Navigo")
                            .brut(getKey(eventInfo, "EventContractPointer"), si: brut)
                            .fontWeight(.semibold)
                    }
                }
            }
            
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    // Une délégation se lit en trois lignes plutôt qu'en un
                    // libellé qui ne tenait pas sur la sienne.
                    if let delegation = interpretServiceProviderParts(event.providerId) {
                        HStack {
                            Text("Réseau")
                                .fontWeight(.semibold)
                            Spacer()
                            Text(delegation.reseau)
                                .brut(getKey(eventInfo, "EventServiceProvider"), si: brut)
                                .fontWeight(.semibold)
                                .multilineTextAlignment(.trailing)
                        }
                        Divider()
                        HStack {
                            Text("Exploitant")
                                .fontWeight(.semibold)
                            Spacer()
                            Text(delegation.exploitant)
                                .fontWeight(.semibold)
                                .multilineTextAlignment(.trailing)
                        }
                        if let dsp = delegation.dsp {
                            Divider()
                            HStack {
                                Text("DSP")
                                    .fontWeight(.semibold)
                                Spacer()
                                Text("\(dsp)")
                                    .fontWeight(.semibold)
                            }
                        }
                    } else {
                        HStack {
                            Text("Transporteur")
                                .fontWeight(.semibold)
                            Spacer()
                            Text(interpretServiceProviderName(event.providerId))
                                .brut(getKey(eventInfo, "EventServiceProvider"), si: brut)
                                .fontWeight(.semibold)
                        }
                    }
                    
                    if let eventLocationGate = getKey(eventInfo, "EventLocationGate") {
                        Divider()
                        
                        HStack {
                            Text("Porte")
                                .fontWeight(.semibold)
                            Spacer()
                            Text("\(interpretInt(eventLocationGate))")
                                .brut(eventLocationGate, si: brut)
                                .fontWeight(.semibold)
                        }
                    }
                    
                    Divider()
                    
                    HStack {
                        Text("Valideur")
                            .fontWeight(.semibold)
                        Spacer()
                        Text("\(interpretInt(getKey(eventInfo, "EventDevice") ?? ""))")
                            .brut(getKey(eventInfo, "EventDevice"), si: brut)
                            .fontWeight(.semibold)
                    }
                    
                    if let eventVehicleId = getKey(eventInfo, "EventVehicleId") {
                        Divider()
                        
                        HStack {
                            Text("Véhicule")
                                .fontWeight(.semibold)
                            Spacer()
                            Text("\(interpretInt(eventVehicleId))")
                                .brut(eventVehicleId, si: brut)
                                .fontWeight(.semibold)
                        }
                    }
                    
                    if let route = event.route, let routeFromLocation = event.location.lines.first(where: { $0.line_id == route.line_id && $0.provider_id == route.provider_id }), let direction = routeFromLocation.direction {
                        Divider()
                        
                        HStack {
                            Text("Direction")
                                .fontWeight(.semibold)
                            Spacer()
                            Text("\(direction)")
                                .fontWeight(.semibold)
                        }
                    }
                }
            }
            
            if event.location.isLocatable {
                let center = CLLocationCoordinate2D(latitude: event.location.lat, longitude: event.location.lon)
                Section {
                    Map(initialPosition: .region(MKCoordinateRegion(
                        center: center,
                        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                    ))) {
                        if let pictogramme = pictogrammeIDFM(modeDuPictogramme(mode: event.mode, transition: event.transition)) {
                            Marker(event.location.name, image: pictogramme, coordinate: center)
                                .tint(TransitionKind(event.transition).color)
                        } else {
                            Marker(event.location.name, systemImage: "questionmark", coordinate: center)
                                .tint(TransitionKind(event.transition).color)
                        }
                    }
                    .frame(height: 200)
                    // La carte ne relit sa position initiale qu'à sa création :
                    // un arrêt identifié en cours de route la fait renaître.
                    .id("\(center.latitude),\(center.longitude)")
                    Text(cityName)
                        .padding()
                        .task(id: "\(center.latitude),\(center.longitude)") {
                            await fetchCityName(for: center)
                        }
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }
            else {
                Section {
                    HStack {
                        Text("Emplacement")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(event.location.name)
                            .brut(getKey(eventInfo, "EventLocationId"), si: brut)
                            .fontWeight(.semibold)
                    }
                }
            }

            if modeDebug {
                DebugDeLaValidation(eventInfo: eventInfo, event: event,
                                    regle: regle ?? Validations([eventInfo], contrats: []).regle(de: 0))
            }

            if let base = brut {
                SectionChampsBruts(champs: champsBruts(eventInfo, structure: IntercodeEvent, exclues: [cleContratPaye]),
                                   base: base)
            }
        }
        .sheet(item: $identifying) { quoi in
            switch quoi {
            case .stop:
                IdentifyStopSheet(providerId: event.providerId,
                                  locationId: event.locationId ?? 0,
                                  mode: event.lookupMode,
                                  routeNumber: event.routeNumber,
                                  lineName: event.routeName,
                                  linePublicId: event.lineData?.public_id,
                                  eventDate: eventInstant)
            case .line:
                IdentifyLineSheet(providerId: event.providerId,
                                  routeNumber: event.routeNumber ?? 0,
                                  mode: event.lookupMode,
                                  eventDate: eventInstant)
            case .provider:
                IdentifyProviderSheet(providerId: event.providerId)
            }
        }
    }

    /// Le nom de l'arrêt d'abord, en grand : c'est lui qu'on vient lire, et
    /// c'est sur lui qu'on décide. Le code brut et l'explication passent
    /// derrière.
    private func suggestionCard(_ voisin: (nom: String, lat: Double, lon: Double,
                                           distance: CLLocationDistance),
                                locationId: Int,
                                event: ResolvedEvent) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 2) {
                Label("Arrêt trouvé à \(voisin.distance.courte)", systemImage: "location.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(voisin.nom)
                    .font(.title2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }

            HStack(spacing: 10) {
                // Texte seul : l'icône poussait « Autre arrêt » sur deux lignes.
                Button {
                    ajouter(nom: voisin.nom, lat: voisin.lat, lon: voisin.lon, pour: event)
                } label: {
                    Text("Ajouter")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    identifying = .stop
                } label: {
                    Text("Autre arrêt")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)

            Text("Le code \(locationId) ne figure pas au référentiel. La position relevée pendant le scan désigne cet arrêt.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor.opacity(0.35)))
        .padding(.top, 6)
    }

    /// Réglage éteint, ou refusé par iOS : aucun relevé ne viendra désigner
    /// l'arrêt. Allumé et permis, un scan sans relevé utilisable est un scan
    /// fait trop tard après la validation — il n'y a alors rien à activer.
    private var localisationAActiver: Bool {
        #if os(iOS)
        return !locateOnScan || gps.isDeniedBySystem
        #else
        // Sur Mac, les cartes arrivent par import : aucun scan à localiser.
        return false
        #endif
    }

    /// Le pendant de la carte de suggestion quand aucune position ne désigne
    /// l'arrêt : même encadré, mêmes deux boutons. Le relevé a lieu au scan,
    /// pas ici — activer ne retrouve pas l'arrêt de cette validation-ci, et la
    /// note le dit.
    private func activationCard(locationId: Int) -> some View {
        let refusee = gps.isDeniedBySystem
        let activee = locateOnScan && !refusee
        let note = if refusee {
            "Le code \(locationId) ne figure pas au référentiel. L'accès à la position est refusé : il se rétablit dans les réglages de l'iPhone."
        } else if activee {
            "Localisation activée pour les prochains scans. Scanne ta carte juste après avoir validé : l'arrêt le plus proche sera proposé."
        } else {
            "Le code \(locationId) ne figure pas au référentiel. Avec la localisation, un scan fait juste après la validation propose l'arrêt le plus proche."
        }

        return VStack(spacing: 14) {
            VStack(spacing: 2) {
                Text("Arrêt inconnu")
                    .font(.title2)
                    .fontWeight(.bold)

                Label("Détectable avec la localisation", systemImage: "location")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button {
                    activerLocalisation()
                } label: {
                    Group {
                        if activee {
                            Label("Activée", systemImage: "checkmark")
                        } else {
                            Text("Activer")
                        }
                    }
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(activee)

                Button {
                    identifying = .stop
                } label: {
                    Text("Voir la liste")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)

            Text(note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor.opacity(0.35)))
        .padding(.top, 6)
    }

    /// Allume le réglage comme le ferait Réglages › Position, invite d'iOS
    /// comprise.
    private func activerLocalisation() {
        #if os(iOS)
        // Refusée par iOS, l'app ne peut plus la redemander : seuls les
        // réglages de l'iPhone la rétablissent.
        if gps.isDeniedBySystem, let reglages = URL(string: UIApplication.openSettingsURLString) {
            openURL(reglages)
        }
        locateOnScan = true
        vientDActiver = true
        gps.requestPermission()
        #endif
    }

    /// L'arrêt le plus proche du relevé fait pendant le scan, quand ce relevé
    /// est assez proche de la validation pour vouloir dire quelque chose.
    ///
    /// La ligne empruntée passe avant le voisinage : le code lu vient d'un de
    /// ses valideurs, donc son arrêt est dans sa liste. Le plus proche tous
    /// réseaux confondus, lui, appartient souvent à une autre ligne passant au
    /// même endroit — et ce bouton-là s'accepte d'un geste, sans relecture.
    private func suggestion(pour event: ResolvedEvent)
    -> (nom: String, lat: Double, lon: Double, distance: CLLocationDistance)? {
        guard let releve = gps.fix(for: eventInstant) else { return nil }
        let ligne = event.lineData?.public_id
        if let arret = LineStops.around(releve.position, forLine: ligne, limit: 1).first {
            return (arret.stop.libelle, arret.stop.lat, arret.stop.lon, arret.distance)
        }
        // Les arrêts de la ligne sont connus et aucun n'est à portée : c'est
        // que le bon n'y est pas, pas qu'il faille en proposer un d'ailleurs.
        // Sans suggestion, le bouton ouvre la fiche, qui liste toute la ligne.
        guard !LineStops.connait(ligne) else { return nil }
        guard let voisin = NearbyStops.nearest(releve.position, mode: event.lookupMode) else {
            return nil
        }
        return (voisin.stop.libelle, voisin.stop.lat, voisin.stop.lon, voisin.distance)
    }

    private func ajouter(nom: String, lat: Double, lon: Double, pour event: ResolvedEvent) {
        guard let locationId = event.locationId else { return }
        entries.save(StopReport(
            id: UUID(),
            date: Date(),
            providerId: event.providerId,
            locationId: locationId,
            mode: event.lookupMode,
            routeNumber: event.routeNumber,
            lineName: event.routeName,
            stationName: nom,
            referenceId: nil,
            lat: lat,
            lon: lon,
            source: .gps,
            confirmeParGPS: true
        ))
    }

    /// Reprend à son compte le nom de la communauté.
    private func confirmer(_ avis: ArretCommunaute, pour event: ResolvedEvent) {
        guard let locationId = event.locationId, let nom = avis.nom else { return }
        entries.save(StopReport(
            id: UUID(),
            date: Date(),
            providerId: event.providerId,
            locationId: locationId,
            mode: event.lookupMode,
            routeNumber: event.routeNumber,
            lineName: event.routeName,
            stationName: nom,
            referenceId: nil,
            lat: avis.lat,
            lon: avis.lon,
            source: .backend,
            confirmeParGPS: gps.confirme(lat: avis.lat, lon: avis.lon, mode: event.lookupMode,
                                         eventDate: eventInstant)
        ))
    }

    /// Les lignes autour du relevé fait pendant le scan, quand ce relevé
    /// éclaire encore la validation.
    private func lignesProches(pour event: ResolvedEvent) -> [LignesProches.Proposition] {
        guard let releve = gps.fix(for: eventInstant) else { return [] }
        return LignesProches.autour(releve.position, mode: event.lookupMode, routeNumber: event.routeNumber)
    }

    private func ajouterLigne(_ ligne: NavigoLineInfo, pour event: ResolvedEvent) {
        guard let routeNumber = event.routeNumber else { return }
        entries.save(LineEntry(
            id: UUID(),
            date: Date(),
            providerId: event.providerId,
            routeNumber: routeNumber,
            mode: event.lookupMode,
            name: ligne.name,
            publicId: ligne.public_id,
            backgroundColor: ligne.background_color,
            textColor: ligne.text_color,
            source: .gps
        ))
    }

    private func identifyButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 15, weight: .medium))
        }
        .buttonStyle(.bordered)
    }
    
    // Reverse Geocoding to get City Name
    func fetchCityName(for coordinate: CLLocationCoordinate2D) async {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)

        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first,
              let city = placemark.locality else {
            cityName = "Unknown Location"
            return
        }
        cityName = placemark.administrativeArea.map { "\(city), \($0)" } ?? city
    }
}

/// La ligne que la position du scan désigne, et de quoi en choisir une autre
/// parmi celles qui passent là. Même encadré que l'arrêt trouvé : un geste
/// suffit quand c'est la bonne.
private struct LigneDetectee: View {
    let propositions: [LignesProches.Proposition]
    let routeNumber: Int
    let ajouter: (NavigoLineInfo) -> Void
    let autre: () -> Void

    /// La ligne choisie dans le changeur ; la plus probable tant qu'on n'y a
    /// pas touché.
    @State private var choisie: String?

    private var retenue: LignesProches.Proposition {
        propositions.first { $0.id == choisie } ?? propositions[0]
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Label(retenue.porteLeNumero ? "Ligne détectée à \(retenue.distance.courte)"
                                            : "Ligne proche, à \(retenue.distance.courte)",
                      systemImage: "location.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                PastilleLigne(retenue.ligne, taille: 34)
                    .padding(.vertical, 2)

                if propositions.count > 1 {
                    Menu {
                        Picker("Lignes autour", selection: Binding(
                            get: { retenue.id },
                            set: { choisie = $0 }
                        )) {
                            ForEach(propositions) { p in
                                Text("\(p.ligne.name) · \(p.distance.courte)").tag(p.id)
                            }
                        }
                    } label: {
                        Label("\(propositions.count - 1) autre\(propositions.count > 2 ? "s" : "") ligne\(propositions.count > 2 ? "s" : "") autour",
                              systemImage: "chevron.up.chevron.down")
                            .font(.caption)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    ajouter(retenue.ligne)
                } label: {
                    Text("Ajouter")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button(action: autre) {
                    Text("Autre ligne")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)

            Text(retenue.porteLeNumero
                 ? "La course \(routeNumber) n'est pas nommée chez cet exploitant. Une ligne de ce numéro passe là où tu as scanné."
                 : "La course \(routeNumber) n'est pas nommée chez cet exploitant. Aucune ligne de ce numéro ne passe là où tu as scanné : voici la plus proche.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor.opacity(0.35)))
        .padding(.top, 6)
    }
}

/// Sous une validation de bus, de quoi dire que l'arrêt affiché n'est pas le
/// bon, et d'où vient l'erreur.
///
/// Le valideur était mal réglé : l'arrêt s'écarte pour cette validation seule.
/// Ou le nom vient d'une saisie erronée : c'est elle qu'on supprime, et le code
/// perd son nom sur toutes les validations qui le portent — la fiche propose
/// alors de l'identifier à nouveau.
private struct MauvaisArret: View {
    let eventInfo: [String: Any]
    let event: ResolvedEvent

    @State private var choix = false

    var body: some View {
        Group {
            if event.isStopIgnored {
                HStack(spacing: 4) {
                    Text("Arrêt ignoré")
                        .foregroundStyle(.secondary)
                    Button("Rétablir") {
                        ManualEntries.shared.restoreStop(of: eventInfo)
                    }
                }
            } else {
                // Le référentiel ne se supprime pas : seule une saisie le peut.
                let saisie = event.stopReport
                Button("Mauvais arrêt détecté ?") { choix = true }
                    .confirmationDialog("Mauvais arrêt détecté ?", isPresented: $choix, titleVisibility: .visible) {
                        Button("Ignorer pour ce trajet") {
                            ManualEntries.shared.ignoreStop(of: eventInfo)
                        }
                        if let saisie {
                            Button("Supprimer des données saisies", role: .destructive) {
                                ManualEntries.shared.delete(stop: saisie.id)
                            }
                        }
                        Button("Annuler", role: .cancel) {}
                    } message: {
                        if let saisie {
                            Text("Bus mal configuré : l'arrêt est ignoré pour ce trajet seulement.\nSaisie erronée : « \(saisie.stationName) » est retiré de tes données, et le code \(String(saisie.locationId)) redevient inconnu sur toutes les validations.")
                        } else {
                            Text("Si le valideur du bus était mal configuré, l'arrêt est ignoré pour ce trajet seulement.")
                        }
                    }
            }
        }
        .font(.subheadline)
        // L'en-tête est une ligne de liste : sans ce style, toute la ligne
        // prendrait le toucher.
        .buttonStyle(.borderless)
        .padding(.top, 4)
    }
}

#Preview {
    EventView()
}
