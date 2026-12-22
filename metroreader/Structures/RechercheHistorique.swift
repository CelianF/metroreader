//
//  RechercheHistorique.swift
//  metroreader
//

import Foundation


/// Un mot sous lequel une fiche de l'historique se laisse trouver, et ce qu'il
/// nomme : de quoi dire, sous la ligne, pourquoi elle répond.
struct TermeDeRecherche: Hashable {
    enum Nature: String {
        case carte = "Carte"
        case visuel = "Visuel"
        case date = "Scan"
        case contrat = "Contrat"
        case ligne = "Ligne"
        case arret = "Arrêt"
        case exploitant = "Exploitant"
        case mode = "Mode"
    }

    let nature: Nature
    let texte: String

    /// « Arrêt · Villiers - Champigny - Bry »
    var libelle: String { "\(nature.rawValue) · \(texte)" }
}


/// Ce qu'une fiche contient, dit en mots : la carte, ses contrats, et pour
/// chaque validation la ligne, l'arrêt, l'exploitant et le mode.
enum TermesDeLaFiche {
    /// Ce qui se lit sans rien décoder des validations : immédiat.
    static func entete(_ record: ScanRecord) -> [TermeDeRecherche] {
        var termes: [TermeDeRecherche] = [
            .init(nature: .carte, texte: record.displayTitle),
            .init(nature: .visuel, texte: record.image),
            .init(nature: .date, texte: record.date.formatted(date: .long, time: .omitted)),
            .init(nature: .date, texte: record.date.formatted(date: .numeric, time: .omitted)),
        ]
        if record.cardID != 0 {
            termes.append(.init(nature: .carte, texte: String(record.cardID)))
        }
        return termes
    }

    /// Tout le reste : les contrats et chaque validation passée par les tables.
    /// Plusieurs centaines de validations sur une carte chargée — à calculer
    /// hors du fil principal.
    static func contenu(_ record: ScanRecord) -> [TermeDeRecherche] {
        var vus = Set<TermeDeRecherche>()
        var termes: [TermeDeRecherche] = []
        func ajouter(_ nature: TermeDeRecherche.Nature, _ texte: String?) {
            guard let texte = texte?.trimmingCharacters(in: .whitespaces), !texte.isEmpty,
                  !texte.hasPrefix("Unknown") else { return }
            let terme = TermeDeRecherche(nature: nature, texte: texte)
            if vus.insert(terme).inserted { termes.append(terme) }
        }

        for contrat in record.contracts {
            if let tarif = getKey(contrat, "ContractTariff") {
                ajouter(.contrat, interpretTariff(tarif, getKey(contrat, "ContractValidityEndDate") ?? ""))
            }
            if let vendeur = getKey(contrat, "ContractProvider"), let id = Int(vendeur, radix: 2), id != 0 {
                ajouter(.exploitant, interpretServiceProviderName(id))
            }
        }

        for evenement in record.events + record.specialEvents {
            // Un emplacement vide de la carte n'a ni date ni code.
            guard getKey(evenement, "EventCode") != nil else { continue }
            let resolu = ResolvedEvent(evenement)
            if let ligne = resolu.routeName, resolu.route?.found == true {
                ajouter(.ligne, ligne)
                // « Métro 15 », « Bus 183 », « RER B » : la ligne telle qu'on la
                // cherche, son mode devant.
                ajouter(.ligne, "\(resolu.mode) \(ligne)")
            }
            if resolu.location.found && !resolu.isStopIgnored {
                ajouter(.arret, resolu.location.name)
            }
            if resolu.providerId != 0 {
                let exploitant = ProviderCatalog.findProvider(resolu.providerId)
                ajouter(.exploitant, exploitant?.nomCourt)
                ajouter(.exploitant, exploitant?.detail)
                ajouter(.exploitant, interpretServiceProviderName(resolu.providerId))
            }
            ajouter(.mode, resolu.mode)
        }
        return termes
    }

    /// Le premier terme qui contient l'un des mots cherchés, en préférant ceux
    /// qui en contiennent le plus.
    static func meilleur(_ termes: [TermeDeRecherche], pour mots: [Substring]) -> TermeDeRecherche? {
        var meilleur: (terme: TermeDeRecherche, score: Int)?
        for terme in termes {
            let score = mots.filter { terme.texte.localizedStandardContains($0) }.count
            if score > 0, score > (meilleur?.score ?? 0) { meilleur = (terme, score) }
            if score == mots.count { break }
        }
        return meilleur?.terme
    }
}


/// Les termes de chaque fiche, calculés une fois et gardés tant que la fiche
/// et le journal des saisies ne changent pas.
@MainActor
final class IndexDeRecherche: ObservableObject {
    @Published private(set) var contenus: [UUID: [TermeDeRecherche]] = [:]
    @Published private(set) var enCours = false

    /// Ce que valait la fiche quand ses termes ont été tirés : un nouveau scan
    /// de la même carte, un nom donné, un arrêt nommé au journal les périment.
    private var signatures: [UUID: Int] = [:]
    private var tache: Task<Void, Never>?
    /// L'historique tel qu'il est devenu pendant un calcul : repris à la fin.
    private var enAttente: [ScanRecord]?

    private func signature(_ record: ScanRecord) -> Int {
        var h = Hasher()
        h.combine(record.date)
        h.combine(record.eventsData?.count)
        h.combine(record.specialEventsData?.count)
        h.combine(record.contractsData?.count)
        let journal = ManualEntries.shared
        h.combine(journal.stops.count)
        h.combine(journal.lines.count)
        h.combine(journal.providers.count)
        h.combine(ArretsCommunaute.shared.nombre)
        return h.finalize()
    }

    /// Complète l'index pour ces fiches, en arrière-plan.
    func indexer(_ records: [ScanRecord]) {
        guard tache == nil else { enAttente = records; return }
        let aFaire = records.filter { signatures[$0.id] != signature($0) }
        guard !aFaire.isEmpty else { return }
        let signes = Dictionary(aFaire.map { ($0.id, signature($0)) }, uniquingKeysWith: { a, _ in a })
        enCours = true
        tache = Task { [weak self] in
            for record in aFaire {
                let termes = await Task.detached(priority: .userInitiated) {
                    TermesDeLaFiche.contenu(record)
                }.value
                guard let self else { return }
                self.contenus[record.id] = termes
                self.signatures[record.id] = signes[record.id]
            }
            guard let self else { return }
            self.tache = nil
            self.enCours = false
            if let suivants = self.enAttente {
                self.enAttente = nil
                self.indexer(suivants)
            }
        }
    }
}
