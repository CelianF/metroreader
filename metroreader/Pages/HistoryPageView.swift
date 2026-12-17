//
//  HistoryPageView.swift
//  metroreader
//
//  Created by Antoine Souben-Fink on 30/12/2026.
//  Edited by Célian Faucille on 10/01/2026

import SwiftUI


struct HistoryPageView: View {
    @ObservedObject var historyManager: HistoryManager
    @AppStorage(HistoryManager.settingKey) private var isHistoryEnabled = false

    // Ligne en cours de déplacement d'une section à l'autre : elle est retirée
    // des deux listes le temps que son retrait s'anime, puis réinsérée à sa
    // nouvelle place. Sans ça SwiftUI retire et insère dans la même passe, et
    // le déplacement inter-sections n'est pas animé.
    @State private var movingRecordID: UUID?

    private static let moveDuration = 0.3

    @ObservedObject private var visite = Visite.shared
    /// La carte de test, ouverte par la visite sans toucher sa ligne.
    @State private var demoOuverte = false

    /// Ce que l'on cherche dans l'historique : un nom de carte, son numéro,
    /// son visuel, le jour du scan, un contrat, et dans les validations une
    /// ligne, un arrêt, un exploitant ou un mode.
    @State private var recherche = ""
    @StateObject private var index = IndexDeRecherche()

    private var pinned: [ScanRecord] {
        historyManager.pinnedRecords.filter { $0.id != movingRecordID && correspond($0) }
    }

    private var unpinned: [ScanRecord] {
        historyManager.unpinnedRecords.filter { $0.id != movingRecordID && correspond($0) }
    }

    private var recherchant: Bool {
        !recherche.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var mots: [Substring] {
        recherche.split(whereSeparator: \.isWhitespace)
    }

    private func termes(_ record: ScanRecord) -> [TermeDeRecherche] {
        TermesDeLaFiche.entete(record) + (index.contenus[record.id] ?? [])
    }

    /// La fiche répond-elle à la recherche ? Chaque mot doit se retrouver
    /// quelque part — « easy mars » trouve le Navigo Easy scanné en mars,
    /// « 15 bry » la carte validée sur la 15 à Villiers - Champigny - Bry —,
    /// sans égard aux majuscules ni aux accents.
    private func correspond(_ record: ScanRecord) -> Bool {
        let mots = mots
        guard !mots.isEmpty else { return true }
        let termes = termes(record)
        return mots.allSatisfy { mot in
            termes.contains { $0.texte.localizedStandardContains(mot) }
        }
    }

    /// Pourquoi la fiche répond, quand ce n'est pas son titre qui le dit déjà.
    private func raison(_ record: ScanRecord) -> String? {
        let mots = mots
        guard !mots.isEmpty,
              !mots.allSatisfy({ record.displayTitle.localizedStandardContains($0) }) else { return nil }
        return TermesDeLaFiche.meilleur(termes(record), pour: mots)
            .flatMap { $0.nature == .carte ? nil : $0.libelle }
    }

    private func movePin(_ record: ScanRecord) {
        guard movingRecordID == nil else { return }

        // 1. La ligne disparaît, le trou se referme.
        withAnimation(.easeInOut(duration: Self.moveDuration)) {
            movingRecordID = record.id
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.moveDuration) {
            // La ligne est masquée : basculer l'épinglage ne se voit pas.
            historyManager.togglePin(for: record)

            // 2. Un trou s'ouvre à la nouvelle place et la ligne le remplit.
            withAnimation(.easeInOut(duration: Self.moveDuration)) {
                movingRecordID = nil
            }
        }
    }

    var body: some View {
        List {
            // Section des épinglés
            if !pinned.isEmpty {
                Section(header: HStack {
                    Image(systemName: "pin.fill")
                    Text("Épinglés")
                }.foregroundColor(.yellow)) {
                    ForEach(pinned) { record in
                        HistoryRowButton(record: record, historyManager: historyManager,
                                         raison: raison(record)) {
                            movePin(record)
                        }
                    }
                }
            }

            // Section des récents. Sans épinglés, pas de titre : l'onglet dit
            // déjà « Historique ».
            Section {
                ForEach(unpinned) { record in
                    HistoryRowButton(record: record, historyManager: historyManager,
                                     raison: raison(record)) {
                        movePin(record)
                    }
                }
                .onDelete { indexSet in
                    // Les index portent sur la liste affichée, pas sur l'historique
                    historyManager.supprimer(Set(indexSet.map { unpinned[$0].id }))
                }
            } header: {
                if !pinned.isEmpty {
                    Text("Récents")
                }
            } footer: {
                // Le contenu des cartes se lit en arrière-plan : d'ici là, seuls
                // les noms, numéros et dates répondent.
                if recherchant && index.enCours {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Lecture des validations…")
                    }
                }
            }
        }
        .onChange(of: recherchant) { _, actif in
            if actif { index.indexer(historyManager.history) }
        }
        .onChange(of: historyManager.history.map(\.date)) { _, _ in
            if recherchant { index.indexer(historyManager.history) }
        }
        .modifier(RechercheDansLHistorique(texte: $recherche,
                                           active: !historyManager.history.isEmpty))
        .navigationDestination(isPresented: $demoOuverte) {
            if let fiche = historyManager.history.first(where: { $0.cardID == CarteDeDemo.cardID }) {
                ScanView(cardID: fiche.cardID, tagIcc: fiche.icc, tagEnvHolder: fiche.envHolder,
                         tagContracts: fiche.contracts, tagEvents: fiche.events,
                         tagSpecialEvents: fiche.specialEvents, export: fiche.export,
                         depuisHistorique: true, historyManager: historyManager)
            }
        }
        .onChange(of: visite.demande) { _, demande in
            guard demande == .ouvrirDemo else { return }
            visite.demande = nil
            demoOuverte = true
        }
        .overlay {
            // L'historique est éteint d'origine : sans ce mot, la page vide
            // ne dit ni pourquoi elle l'est, ni ce qu'on gagnerait à l'allumer.
            if recherchant && !index.enCours && !historyManager.history.isEmpty
                && pinned.isEmpty && unpinned.isEmpty {
                ContentUnavailableView.search(text: recherche)
            } else if historyManager.history.isEmpty {
                if isHistoryEnabled {
                    ContentUnavailableView {
                        Label("Aucun scan", systemImage: "clock.arrow.circlepath")
                    } description: {
                        Text("Les cartes que tu scannes ou importes s'enregistreront ici.")
                    }
                } else {
                    ContentUnavailableView {
                        Label("Historique désactivé", systemImage: "clock.arrow.circlepath")
                    } description: {
                        Text("En activant l'historique, tu gardes la mémoire de tes déplacements passés et tu peux consulter tes anciens scans.")
                    } actions: {
                        Button("Activer l'historique") {
                            withAnimation { isHistoryEnabled = true }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }
}

/// La barre de recherche, seulement quand il y a de quoi chercher : sur un
/// historique vide ou éteint, elle ne ferait que surmonter l'explication.
private struct RechercheDansLHistorique: ViewModifier {
    @Binding var texte: String
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.searchable(text: $texte, prompt: "Nom, numéro, date…")
        } else {
            content
        }
    }
}

#Preview {
    HistoryPageView(historyManager: HistoryManager())
}
