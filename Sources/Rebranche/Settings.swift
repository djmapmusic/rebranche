// Rebranché — fenêtres Réglages et À propos.

import SwiftUI
import UniformTypeIdentifiers
import RebrancheCore
import AppKit

// MARK: - Langue

enum AppLanguage: String, CaseIterable, Identifiable {
    case automatic = "", fr, en, es
    var id: String { rawValue }

    /// Nom de la langue, écrit dans cette langue (sauf « Automatique », traduit).
    var label: Text {
        switch self {
        case .automatic: return Text("Automatique (langue du Mac)")
        case .fr: return Text(verbatim: "Français")
        case .en: return Text(verbatim: "English")
        case .es: return Text(verbatim: "Español")
        }
    }

    /// Langue choisie pour Rebranché seulement (sans toucher à celle du Mac).
    static var current: AppLanguage {
        if Store.demo { return .automatic }
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        guard let langs = domain["AppleLanguages"] as? [String], let first = langs.first else { return .automatic }
        return AppLanguage(rawValue: String(first.prefix(2))) ?? .automatic
    }

    func apply() {
        if self == .automatic {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
        }
    }
}

/// Relance Rebranché (pour appliquer une nouvelle langue).
@MainActor
func relaunchApp() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
    try? p.run()
    NSApp.terminate(nil)
}

// MARK: - Réglages

struct SettingsView: View {
    @EnvironmentObject var s: Store

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("Général", systemImage: "gearshape") }
            ReconnectSettings()
                .tabItem { Label("Reconnexion", systemImage: "arrow.triangle.2.circlepath") }
            NotificationSettings()
                .tabItem { Label("Notifications", systemImage: "bell") }
            AdvancedSettings()
                .tabItem { Label("Avancé", systemImage: "wrench.and.screwdriver") }
        }
        .padding(20)
        .frame(width: 500)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var s: Store
    @EnvironmentObject var updates: Updates
    @State private var language = AppLanguage.current
    private let initialLanguage = AppLanguage.current

    var body: some View {
        Form {
            Picker("Langue", selection: $language) {
                ForEach(AppLanguage.allCases) { l in l.label.tag(l) }
            }
            .onChange(of: language) { _, new in new.apply() }
            if language != initialLanguage {
                HStack {
                    Text("Rebranché doit redémarrer pour changer de langue.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Relancer maintenant") { relaunchApp() }
                }
            }
            Toggle("Ouvrir à l'ouverture de session", isOn: Binding(
                get: { s.launchAtLogin }, set: { s.setLaunchAtLogin($0) }))
            Toggle("Masquer les partages du bureau et du Finder", isOn: $s.hideFromDesktop)
            Text("Les partages masqués restent accessibles depuis Rebranché.").font(.caption).foregroundStyle(.secondary)
            Picker("Raccourci clavier", selection: $s.hotKey) {
                Text("Aucun").tag("")
                ForEach(HotKeyChoice.all) { c in Text(verbatim: c.label).tag(c.id) }
            }
            Text("Ouvre ou ferme la fenêtre de Rebranché, peu importe l'app devant.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Toggle("Rechercher les mises à jour automatiquement", isOn: Binding(
                    get: { updates.automatic }, set: { updates.automatic = $0 }))
                Spacer()
                Button("Rechercher maintenant") { updates.checkNow() }.disabled(!updates.canCheck)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ReconnectSettings: View {
    @EnvironmentObject var s: Store

    var body: some View {
        Form {
            Toggle("Reconnecter automatiquement", isOn: $s.autoReconnect)
            Text("Seulement les partages que tu as connectés avec Rebranché. Un partage déconnecté avec ⏏ ne revient pas tout seul.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Vérifier", selection: $s.checkInterval) {
                Text("Chaque minute").tag(1)
                Text("Toutes les 5 minutes").tag(5)
                Text("Toutes les 15 minutes").tag(15)
            }
            .disabled(!s.autoReconnect)
            Text("Rebranché vérifie aussi au réveil du Mac et quand le réseau change.").font(.caption).foregroundStyle(.secondary)
            Picker("Serveur qui ne répond plus", selection: $s.staleChecks) {
                Text("Démonter après 2 vérifications").tag(2)
                Text("Démonter après 5 vérifications").tag(5)
                Text("Ne jamais démonter").tag(0)
            }
            Text("Démonter un serveur muet évite que le Finder se fige. Le partage revient dès que le serveur répond.")
                .font(.caption).foregroundStyle(.secondary)

            Section("Réseaux") {
                Toggle("Reconnecter seulement sur mes réseaux", isOn: $s.onlyKnownNetworks)
                    .disabled(!s.autoReconnect)
                Text("Ailleurs (café, travail, hôtel…), Rebranché n'essaie pas de joindre tes serveurs. Un réseau est reconnu par son routeur, en Wi-Fi comme par câble.")
                    .font(.caption).foregroundStyle(.secondary)
                if s.onlyKnownNetworks {
                    ForEach(s.knownNetworks) { n in
                        HStack {
                            Image(systemName: n.routerMAC == s.network.routerMAC ? "house.fill" : "house")
                                .foregroundStyle(n.routerMAC == s.network.routerMAC ? Color.rebranche : .secondary)
                            Text(verbatim: n.name)
                            if n.routerMAC == s.network.routerMAC {
                                Text("(réseau actuel)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { s.removeNetwork(n) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(Text("Retirer ce réseau"))
                        }
                    }
                    if !s.currentNetworkKnown {
                        HStack {
                            Text("Réseau actuel : inconnu").foregroundStyle(.secondary)
                            Spacer()
                            Button("Ajouter ce réseau") { s.addCurrentNetwork() }
                                .disabled(s.network.routerMAC == nil)
                        }
                    }
                    Toggle("Aussi quand un VPN est actif", isOn: $s.allowVPN)
                }
            }
        }
        .formStyle(.grouped)
        .task { await s.updateNetwork() }
    }
}

private struct NotificationSettings: View {
    @EnvironmentObject var s: Store

    var body: some View {
        Form {
            Toggle("M'avertir quand un partage se déconnecte", isOn: $s.notifyDisconnect)
            Toggle("M'avertir quand un partage se reconnecte", isOn: $s.notifyReconnect)
            Text("macOS te demandera d'autoriser les notifications la première fois.").font(.caption).foregroundStyle(.secondary)
            Button("Ouvrir les réglages de notifications de macOS") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AdvancedSettings: View {
    @EnvironmentObject var s: Store
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Button("Exporter le journal…") { exportLog() }
                Text("Utile pour signaler un problème. Le journal contient les noms de tes serveurs et de tes partages, mais aucun mot de passe.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Exporter les réglages…") { exportSettings(s) }
                    Button("Importer des réglages…") { importSettings(s) }
                }
                Text("Pour copier tes serveurs, groupes et préférences sur un autre Mac. Aucun mot de passe n'est exporté.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("App Raccourcis") {
                Text("Rebranché ajoute ses actions à l'app Raccourcis : connecter ou déconnecter un groupe, reconnecter tes partages, tout déconnecter.")
                    .font(.caption).foregroundStyle(.secondary)
                Text(verbatim: "rebranche://connect-group?name=…   rebranche://disconnect-all")
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section {
                Button("Oublier tous les serveurs…", role: .destructive) { confirmReset = true }
                Text("Vide la liste des serveurs et des partages enregistrés. Ne déconnecte rien et ne touche pas au trousseau.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Oublier tous les serveurs ?", isPresented: $confirmReset) {
            Button("Oublier", role: .destructive) { s.resetAll() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les serveurs annoncés sur le réseau réapparaîtront tout seuls. Les serveurs ajoutés à la main devront être ajoutés de nouveau.")
        }
    }
}

// MARK: - À propos

struct AboutView: View {
    @EnvironmentObject var s: Store
    private let site = URL(string: "https://www.map2.net/rebranche.html")!
    private let repo = URL(string: "https://github.com/djmapmusic/rebranche")!
    private let issues = URL(string: "https://github.com/djmapmusic/rebranche/issues")!
    private let license = URL(string: "https://github.com/djmapmusic/rebranche/blob/main/LICENSE")!

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Rebranché").font(.title).fontWeight(.semibold)
            Text("Se prononce « ruh-bran-SHAY »").font(.callout).foregroundStyle(.secondary)
            Text("Reconnecte automatiquement tes partages réseau sur Mac")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Version \(s.version) (\(s.build))").font(.caption).foregroundStyle(.secondary)
                .textSelection(.enabled)

            Divider().padding(.vertical, 4)

            Text("Un projet MAP2.NET, fait au Saguenay").multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Par djmapmusic").foregroundStyle(.secondary)
            HStack(spacing: 14) {
                Link(destination: site) { Label { Text(verbatim: "map2.net") } icon: { Image(systemName: "globe") } }
                Link(destination: repo) { Label { Text(verbatim: "GitHub") } icon: { Image(systemName: "chevron.left.forwardslash.chevron.right") } }
            }
            Button("Signaler un problème") { NSWorkspace.shared.open(issues) }
                .padding(.top, 2)

            VStack(spacing: 2) {
                Link(destination: license) { Text("Logiciel libre — licence MIT") }
                    .font(.caption2)
                Text(verbatim: "© 2026 djmapmusic").font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 340)
    }
}

// MARK: - Export et import des réglages

@MainActor
func exportSettings(_ s: Store) {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Rebranche-reglages.json"
    panel.allowedContentTypes = [.json]
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
        try s.makeExport().encoded().write(to: url, options: .atomic)
        s.message = String(localized: "Réglages exportés.")
    } catch {
        s.message = String(localized: "Exportation impossible : \(error.localizedDescription)")
    }
}

@MainActor
func importSettings(_ s: Store) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
        let x = try SettingsExport.decode(Data(contentsOf: url))
        let alert = NSAlert()
        alert.messageText = String(localized: "Importer ces réglages ?")
        alert.informativeText = String(localized: "\(x.servers.count) serveur(s), \(x.groups.count) groupe(s) et \(x.wanted.count) partage(s) à garder connectés seront ajoutés à ceux de ce Mac. Rien n'est effacé.")
        alert.addButton(withTitle: String(localized: "Importer"))
        alert.addButton(withTitle: String(localized: "Annuler"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        s.applyImport(x)
        s.message = String(localized: "Réglages importés.")
    } catch {
        s.message = String(localized: "Ce fichier n'est pas un export de Rebranché valide.")
    }
}
