//
//  SettingsPageView.swift
//  metroreader
//
//  Created by Antoine Souben-Fink on 30/12/2025.
//

import SwiftUI

struct SettingsPageView: View {
    @ObservedObject var historyManager: HistoryManager
    // This stores the preference in the phone's memory automatically
    #if os(iOS)
    @AppStorage("autoLaunchScan") private var autoLaunchScan = false
    #endif
    @AppStorage(PrixSettings.afficher) private var afficherPrix = false

    /// Les logos de marque ne sont pas des SF Symbols : il faut les
    /// dimensionner soi-même, et leur faire suivre les tailles de texte de
    /// l'utilisateur.
    @ScaledMetric(relativeTo: .body) private var coteLogo: CGFloat = 20

    @AppStorage(ModeDebug.deverrouille) private var modeDebug = false
    @AppStorage(ModeDebug.donneesBrutes) private var donneesBrutes = false
    @AppStorage(ModeDebug.base) private var baseBrute = BaseBrute.hexadecimal
    @AppStorage(ModeDebug.transitionsBrutes) private var transitionsBrutes = false
    /// Les touches rapprochées sur la version, et l'heure de la dernière.
    @State private var touchesVersion = 0
    @State private var derniereToucheVersion: Date?
    
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    /// Sept touches sur la version, sans plus d'une seconde entre deux,
    /// débloquent le mode debug. Une pause remet le compte à zéro.
    private func toucherLaVersion() {
        guard !modeDebug else { return }
        let maintenant = Date()
        if let derniere = derniereToucheVersion, maintenant.timeIntervalSince(derniere) > 1 {
            touchesVersion = 0
        }
        derniereToucheVersion = maintenant
        touchesVersion += 1
        guard touchesVersion >= 7 else { return }
        touchesVersion = 0
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        withAnimation { modeDebug = true }
    }

    var body: some View {
        List {
            #if os(iOS)
            Section {
                Toggle(isOn: $autoLaunchScan) {
                    Label("Scan au démarrage", systemImage: "bolt.fill")
                }
            }
            #endif

            Section {
                NavigationLink {
                    HistoriqueSettingsView(historyManager: historyManager)
                } label: {
                    Label("Historique", systemImage: "clock.arrow.circlepath")
                }

                NavigationLink {
                    ArretsEtLignesSettingsView()
                } label: {
                    Label("Données arrêts & lignes", systemImage: "mappin.and.ellipse")
                }

                NavigationLink {
                    TimersSettingsView()
                } label: {
                    Label("Timers", systemImage: "timer")
                }
            }

            #if os(iOS)
            Section {
                NavigationLink {
                    SignalerProblemeView(historyManager: historyManager)
                } label: {
                    Label("Signaler un problème", systemImage: "exclamationmark.bubble")
                }
            }
            #endif

            Section(header: Text("Fait avec ❤️ par")) {
                CreditRow(nom: "DocSystem",
                          role: "Recherche, rétro-ingénierie et développement",
                          photo: "DocSystem",
                          compte: URL(string: "https://twitter.com/TheDocSystem")!)

                CreditRow(nom: "Stitch",
                          role: "Développement, jeu de données et interface",
                          photo: "Stitch",
                          compte: URL(string: "https://twitter.com/TweetingStitch")!)

                NavigationLink {
                    CreditsAssetsView()
                } label: {
                    Label("Assets", systemImage: "photo.on.rectangle")
                }
            }
            
            // Juste au-dessus d'« À propos », dont le pied reste le dernier
            // mot de l'écran.
            if modeDebug {
                Section {
                    Toggle("Afficher les données brutes", isOn: $donneesBrutes.animation())

                    if donneesBrutes {
                        Picker("Base", selection: $baseBrute) {
                            Text("Hexadécimal").tag(BaseBrute.hexadecimal)
                            Text("Décimal").tag(BaseBrute.decimal)
                        }
                        .pickerStyle(.segmented)
                    }

                    Toggle("Désactiver les correspondances", isOn: $transitionsBrutes)

                    Toggle("Prix des trajets", isOn: $afficherPrix)

                    NavigationLink("Journal de la dernière lecture NFC") {
                        JournalNFCView()
                    }

                    #if os(iOS)
                    Button("Revoir la présentation") { Visite.shared.commencer() }
                    #endif

                    Button {
                        withAnimation {
                            donneesBrutes = false
                            transitionsBrutes = false
                            modeDebug = false
                        }
                    } label: {
                        Text("Quitter le mode debug")
                    }
                } header: {
                    Text("Debug")
                } footer: {
                    Text("Données brutes : dans les fiches et l'environnement, le champ tel que la carte l'écrit, à côté de sa traduction. Correspondances désactivées : chaque validation garde la transition écrite par son valideur, et les trajets ne se rangent que sur elle.")
                }
            }

            Section {
                HStack {
                    Text("Version")
                    Spacer()
                    Text("\(appVersion) (\(buildNumber))")
                        .foregroundColor(.secondary)
                }
                // Sept touches rapprochées ici débloquent le mode debug.
                .contentShape(Rectangle())
                .onTapGesture { toucherLaVersion() }
                // Le sigle de GitHub est presque noir : rendu en template pour
                // qu'il suive le thème au lieu de disparaître sur fond sombre.
                // Le Discord, lui, garde sa couleur, qui tient dans les deux.
                lien("GitHub (client)", logo: "GitHub", "https://github.com/CelianF/metroreader")
                lien("GitHub (serveur)", logo: "GitHub", "https://github.com/CelianF/metroreaderserver")
                lien("Discord", logo: "Discord", "https://discord.gg/KJbVn9wXBg")
            } header: {
                Text("À propos")
            } footer: {
                // Dernier mot de l'écran, et de l'application : ce qu'elle est,
                // et surtout ce qu'elle n'est pas.
                Text("""
                Cette application est un service indépendant et non officiel. Elle n'est en aucun cas affiliée, approuvée ou gérée par Île-de-France Mobilités ou la Calypso Networks Association.

                L'application permet uniquement la lecture locale des données à titre informatif. Elle ne permet aucunement d'acheter, de recharger, de valider ou de modifier des titres de transport.
                """)
                .padding(.top, 4)
            }
        }
    }

    /// Un lien vers l'extérieur, sous le logo de la marque plutôt qu'un symbole
    /// approchant, encadré à la largeur d'un SF Symbol pour que les libellés
    /// s'alignent.
    private func lien(_ titre: String, logo: String, _ adresse: String) -> some View {
        Link(destination: URL(string: adresse)!) {
            HStack {
                Label {
                    Text(titre).foregroundColor(.primary)
                } icon: {
                    Image(logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: coteLogo, height: coteLogo)
                        .foregroundColor(.primary)
                }
                Spacer()
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

#Preview {
    SettingsPageView(historyManager: HistoryManager())
}
