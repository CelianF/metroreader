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
    @AppStorage(HistoryManager.settingKey) private var isHistoryEnabled = false
    // Allumé d'origine, comme le lit `HistoriqueICloud.reglageActif`.
    @AppStorage(HistoriqueICloud.settingKey) private var historiqueICloud = true
    #if os(iOS)
    // Éteint par défaut : la valeur par défaut d'un @AppStorage n'écrit rien
    // dans UserDefaults, si bien qu'un interrupteur allumé d'origine se lisait
    // éteint côté lecture — et iOS, lui, n'avait jamais été sollicité.
    @AppStorage(LocationProvider.settingKey) private var locateOnScan = false
    @ObservedObject private var gps = LocationProvider.shared
    #endif

    @AppStorage(TimerSettings.alreadyValidated) private var alreadyValidatedTimer = true
    @AppStorage(TimerSettings.sale) private var saleTimer = true
    @AppStorage(TimerSettings.validite) private var validiteTimer = true
    @AppStorage(PrixSettings.afficher) private var afficherPrix = false
    // Éteint par défaut : le système demande son autorisation à l'allumage.
    @AppStorage(ExpirationForfait.settingKey) private var notifierExpiration = false
    @AppStorage(ExpirationForfait.delaiKey) private var delaiExpiration = 0
    @AppStorage(ExpirationForfait.cartesExcluesKey) private var cartesExclues = ""
    @State private var notificationsRefusees = false
    
    @ObservedObject private var journal = ManualEntries.shared

    /// Les logos de marque ne sont pas des SF Symbols : il faut les
    /// dimensionner soi-même, et leur faire suivre les tailles de texte de
    /// l'utilisateur.
    @ScaledMetric(relativeTo: .body) private var coteLogo: CGFloat = 20

    @State private var showingDeleteAlert = false
    @State private var showingJournalAlert = false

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

    /// « Toutes », ou combien de cartes de l'historique sont suivies.
    private var resumeDesCartesSuivies: String {
        let exclues = ExpirationForfait.cartesExclues(cartesExclues)
        let cartes = historyManager.history
        let suivies = cartes.filter { !exclues.contains($0.cardID) }.count
        return suivies == cartes.count ? "Toutes" : "\(suivies) sur \(cartes.count)"
    }

    private func basculerNotification(_ active: Bool) async {
        guard active else {
            ExpirationForfait.annulerTout()
            notificationsRefusees = false
            return
        }
        let permise = await ExpirationForfait.demanderAutorisation()
        notificationsRefusees = !permise
        if permise { ExpirationForfait.planifierHistorique(historyManager.history) }
    }

    var body: some View {
        List {
            Section {
                #if os(iOS)
                Toggle(isOn: $autoLaunchScan) {
                    Label("Scan au démarrage", systemImage: "bolt.fill")
                }
                #endif


                Toggle(isOn: $isHistoryEnabled) {
                    Label("Conserver l'historique", systemImage: "clock.arrow.circlepath")
                }

                if isHistoryEnabled {
                    Toggle(isOn: $historiqueICloud) {
                        Label("Synchroniser avec iCloud", systemImage: "icloud")
                    }
                }

                #if os(iOS)
                Toggle(isOn: $locateOnScan) {
                    Label("Relever la position au scan", systemImage: "location")
                }
                .onChange(of: locateOnScan) { _, active in
                    if active { gps.requestPermission() }
                }

                if locateOnScan, gps.isDeniedBySystem,
                   let reglages = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: reglages) {
                        Label("Autoriser dans les réglages de l'iPhone", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                #endif

                Toggle(isOn: $notifierExpiration) {
                    Label("Prévenir à l'expiration du forfait", systemImage: "bell")
                }
                .onChange(of: notifierExpiration) { _, active in
                    Task { await basculerNotification(active) }
                }
                .task {
                    guard notifierExpiration else { return }
                    notificationsRefusees = await ExpirationForfait.refuseeParLeSysteme()
                }

                if notifierExpiration {
                    Stepper(value: $delaiExpiration, in: 0...ExpirationForfait.delaiMax) {
                        HStack {
                            Text("Prévenir")
                            Spacer()
                            Text(ExpirationForfait.libelle(delaiJours: delaiExpiration))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: delaiExpiration) { _, _ in
                        ExpirationForfait.planifierHistorique(historyManager.history)
                    }
                }

                if notifierExpiration {
                    NavigationLink {
                        CartesSuiviesView(historyManager: historyManager)
                    } label: {
                        HStack {
                            Text("Cartes")
                            Spacer()
                            Text(resumeDesCartesSuivies)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if notifierExpiration, notificationsRefusees {
                    #if os(iOS)
                    if let reglages = URL(string: UIApplication.openSettingsURLString) {
                        Link(destination: reglages) {
                            Label("Autoriser dans les réglages de l'iPhone", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                    #endif
                }
            } header: {
                Text("Comportement")
            } footer: {
                #if os(iOS)
                Text("""
                L'historique synchronisé passe par ton compte iCloud, chiffré de bout en bout : seuls tes appareils peuvent le lire.

                La position sert à proposer les arrêts proches d'un arrêt inconnu. Jamais enregistrée ni transmise.

                La notification d'expiration sonne à 9 h, d'après la dernière lecture de la carte : relis-la après un renouvellement.
                """)
                #else
                Text("L'historique synchronisé passe par ton compte iCloud, chiffré de bout en bout : seuls tes appareils peuvent le lire.\n\nLa notification d'expiration sonne à 9 h, d'après la dernière lecture de la carte : relis-la après un renouvellement.")
                #endif
            }

            Section(header: Text("Timers")) {
                Toggle(isOn: $alreadyValidatedTimer) {
                    Label("Pass déjà validé", systemImage: "arrow.uturn.backward.circle")
                }

                Toggle(isOn: $saleTimer) {
                    Label("Titres Incompatibles", systemImage: "cart")
                }

                Toggle(isOn: $validiteTimer) {
                    Label("Validité", systemImage: "checkmark.seal")
                }

                NavigationLink {
                    ValiditeSettingsView()
                } label: {
                    Label("Options de validité", systemImage: "slider.horizontal.3")
                }
                .disabled(!validiteTimer)
            }

            Section {
                Toggle(isOn: $afficherPrix) {
                    Label("Prix des trajets", systemImage: "eurosign.circle")
                }

                NavigationLink {
                    PrixDesForfaitsView()
                } label: {
                    Label("Prix des forfaits", systemImage: "tag")
                }
            } header: {
                Text("Prix")
            } footer: {
                Text("Sous chaque trajet de l'historique : la part du forfait qui l'a payé, ou son estimation en Liberté+. Le calculateur, dans la fiche de chaque carte, compare ses mois aux forfaits.")
            }

            Section {
                NavigationLink {
                    ShippedCorrectionsView()
                } label: {
                    Label("Corrections livrées", systemImage: "checkmark.seal")
                }
                .eteint(quand: LineCorrections.all.isEmpty && StopCorrections.consultables.isEmpty
                        && StopCorrections.deLigne.isEmpty && GateCorrections.all.isEmpty)
            } header: {
                Text("Données")
            } footer: {
                Text("Corrections fournies avec l'app, en lecture seule. Tes saisies passent devant.")
            }

            Section {
                NavigationLink {
                    ManualDataView()
                } label: {
                    Label("Données saisies", systemImage: "tablecells")
                }

                if let data = journal.export {
                    ShareLink(item: ManualEntriesFile(data: data, fileName: "donnees-saisies.json"),
                              preview: SharePreview("Données saisies")) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .eteint(quand: journal.isEmpty)
                }

                Button(role: .destructive) {
                    showingJournalAlert = true
                } label: {
                    Label("Supprimer", systemImage: "trash")
                }
                .destructrice(vide: journal.isEmpty && journal.ignoredStops.isEmpty)
            } footer: {
                Text("Les réseaux, lignes et arrêts que tu as identifiés. Partage-les pour enrichir l'app.")
            }

            #if os(iOS)
            PartageArretsSection()
            #endif

            #if os(iOS)
            // Derrière le mode debug : la présentation se joue une fois, au
            // premier lancement.
            if modeDebug {
            Section {
                Button {
                    Visite.shared.commencer()
                } label: {
                    Label("Revoir la présentation", systemImage: "sparkles")
                }
            }
            }
            
            #endif

            Section {
                Button(role: .destructive) {
                    showingDeleteAlert = true
                } label: {
                    Label("Effacer tout l'historique", systemImage: "trash")
                }
                .destructrice(vide: historyManager.history.isEmpty)
            } header: {
                Text("Confidentialité")
            }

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

                    NavigationLink("Journal de la dernière lecture NFC") {
                        JournalNFCView()
                    }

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
                Link(destination: URL(string: "https://github.com/CelianF/metroreader")!) {
                    HStack {
                        Label {
                            Text("GitHub").foregroundColor(.primary)
                        } icon: {
                            // Le sigle est presque noir : rendu en template
                            // pour qu'il suive le thème au lieu de disparaître
                            // sur fond sombre. Le Discord, lui, garde sa
                            // couleur, qui tient dans les deux.
                            Image("GitHub")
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
                Link(destination: URL(string: "https://discord.gg/KJbVn9wXBg")!) {
                    HStack {
                        Label {
                            Text("Discord").foregroundColor(.primary)
                        } icon: {
                            // Le logo de la marque plutôt qu'un symbole
                            // approchant. Encadré à la largeur d'un SF Symbol
                            // pour que les deux libellés s'alignent.
                            Image("Discord")
                                .resizable()
                                .scaledToFit()
                                .frame(width: coteLogo, height: coteLogo)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right.circle.fill")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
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
        .alert("Effacer l'historique ?", isPresented: $showingDeleteAlert) {
            Button("Annuler", role: .cancel) { }
            Button("Tout effacer", role: .destructive) {
                historyManager.clearAll()
            }
        } message: {
            Text(isHistoryEnabled && historiqueICloud
                 ? "Cette action est irréversible. Tous vos scans enregistrés seront supprimés, d'iCloud et de vos autres appareils aussi."
                 : "Cette action est irréversible. Tous vos scans enregistrés seront supprimés.")
        }
        .alert("Supprimer les données saisies ?", isPresented: $showingJournalAlert) {
            Button("Annuler", role: .cancel) { }
            Button("Tout effacer", role: .destructive) { journal.clearAll() }
        } message: {
            Text("Les réseaux, lignes et arrêts que tu as identifiés seront oubliés, et réafficheront leur identifiant brut. Les arrêts ignorés réapparaîtront.")
        }
    }
}

#Preview {
    SettingsPageView(historyManager: HistoryManager())
}


private extension View {
    /// Éteint une rangée quand il n'y a rien à partager ni à effacer.
    ///
    /// `.disabled` seul bloque bien le geste, mais ne grise rien dans une liste :
    /// le libellé garde son noir et l'icône sa teinte, si bien que le bouton
    /// paraît disponible et qu'on le touche pour rien. On dit donc
    /// l'indisponibilité nous-mêmes, et seulement dans ce cas — sinon le rouge
    /// du bouton destructeur y passerait aussi.
    @ViewBuilder
    func eteint(quand vide: Bool) -> some View {
        if vide {
            self.disabled(true).foregroundStyle(.tertiary)
        } else {
            self
        }
    }

    /// Une rangée qui efface : rouge d'un bout à l'autre, et éteinte quand il
    /// n'y a rien à effacer.
    ///
    /// Le rôle destructeur ne rougit que le libellé ; le pictogramme, lui,
    /// suit la teinte d'accentuation et restait bleu. `.tint(.red)` n'y change
    /// rien, il faut le dire en couleur de premier plan. Mais alors la rangée
    /// éteinte garderait son rouge — une couleur posée ici l'emporte sur le
    /// gris que `eteint` appliquerait par-dessus. Les deux états sont donc
    /// décidés au même endroit, l'un excluant l'autre.
    @ViewBuilder
    func destructrice(vide: Bool) -> some View {
        if vide {
            self.disabled(true).foregroundStyle(.tertiary)
        } else {
            self.foregroundStyle(.red)
        }
    }
}
