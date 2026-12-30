// Rebranché — fenêtre de bienvenue, montrée une seule fois au premier lancement.
// Elle guide les premiers pas : réseau local, choix des dossiers, barre des menus, raccourci clavier.

import SwiftUI
import AppKit

struct WelcomeView: View {
    @EnvironmentObject var s: Store
    let done: () -> Void

    /// Guide du premier lancement, dans la langue de l'app.
    private var guide: URL {
        let lang = Bundle.main.preferredLocalizations.first ?? "fr"
        let page = lang.hasPrefix("en") ? "rebranche-aide-en" : lang.hasPrefix("es") ? "rebranche-aide-es" : "rebranche-aide"
        return URL(string: "https://www.map2.net/\(page).html")!
    }

    private var hotKeyLabel: String? { HotKeyChoice.all.first { $0.id == s.hotKey }?.label }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bienvenue dans Rebranché !").font(.title2).fontWeight(.semibold)
                    Text("Tes dossiers réseau, toujours connectés. Voici l'essentiel pour bien commencer.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                WelcomeStep(icon: "network", title: Text("Autorise le réseau local"),
                            detail: Text("Quand macOS le demande, clique « Autoriser ». Sans ça, Rebranché ne trouve aucun serveur."))
                WelcomeStep(icon: "checklist", title: Text("Choisis tes dossiers"),
                            detail: Text("Coche les partages d'un serveur, puis clique « Connecter la sélection ». Ensuite, Rebranché les reconnecte tout seul."))
                WelcomeStep(icon: "menubar.rectangle", title: Text("Rebranché vit dans la barre des menus"),
                            detail: Text("Son icône est en haut de l'écran, près de l'heure. Un point orange veut dire qu'un dossier attend d'être reconnecté."))
                WelcomeStep(icon: "eye.slash", title: Text("Tu ne vois pas l'icône ?"),
                            detail: Text("Sur un Mac à encoche, macOS cache les icônes qui ne rentrent plus dans la barre des menus. Retire une autre icône, ou rouvre Rebranché depuis le dossier Applications : sa fenêtre s'affiche."))
                if let k = hotKeyLabel {
                    WelcomeStep(icon: "keyboard", title: Text("Raccourci clavier : \(k)"),
                                detail: Text("Il ouvre ou ferme la fenêtre de Rebranché, peu importe l'app devant."))
                }
            }

            Toggle("Ouvrir Rebranché à l'ouverture de session", isOn: Binding(
                get: { s.launchAtLogin }, set: { s.setLaunchAtLogin($0) }))

            HStack {
                Link(destination: guide) {
                    Label("Guide du premier lancement", systemImage: "questionmark.circle")
                }
                Spacer()
                Button("C'est parti") { done() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

private struct WelcomeStep: View {
    let icon: String
    let title: Text
    let detail: Text

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.rebranche)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                title.fontWeight(.semibold)
                detail.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
