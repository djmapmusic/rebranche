// Rebranché — interface du panneau (barre des menus et fenêtre principale).

import SwiftUI
import AppKit
import RebrancheCore

/// Orange de Rebranché (entre #F07A50 et #D9532E).
extension Color {
    static let rebranche = Color(red: 0.90, green: 0.40, blue: 0.24)
}

/// Actions qui ouvrent des fenêtres (fournies par l'AppDelegate).
@MainActor
final class WindowActions: ObservableObject {
    var openSettings: () -> Void = {}
    var openAbout: () -> Void = {}
    var checkForUpdates: () -> Void = {}
    var openHistory: () -> Void = {}
}

struct ContentView: View {
    @EnvironmentObject var s: Store
    @EnvironmentObject var actions: WindowActions
    @State private var newHost = ""
    @State private var askGroupName = false
    @State private var groupName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "externaldrive.connected.to.line.below.fill").foregroundStyle(Color.rebranche)
                Text("Rebranché").font(.headline)
                Spacer()
                Button { s.refreshAll() } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel(Text("Actualiser"))
                    .buttonStyle(.borderless).help(Text("Actualiser"))
                Menu {
                    Button("Réglages…") { actions.openSettings() }
                    Button("Historique…") { actions.openHistory() }
                    Button("Nouveau groupe…") { groupName = ""; askGroupName = true }
                        .disabled(s.selected.isEmpty && s.mounted.isEmpty)
                    Button("À propos de Rebranché") { actions.openAbout() }
                    Button("Rechercher les mises à jour…") { actions.checkForUpdates() }
                    Divider()
                    Button("Quitter Rebranché") { NSApp.terminate(nil) }
                } label: { Image(systemName: "gearshape") }
                .accessibilityLabel(Text("Réglages"))
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            if !s.mounted.isEmpty {
                SectionTitle("Connectés")
                ForEach(s.mounted) { m in
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill").foregroundStyle(Color.rebranche)
                        Button { s.open(m) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: m.share).lineLimit(1)
                                Text(verbatim: displayHost(m)).font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(Text("Ouvrir dans le Finder"))
                        Button { s.disconnect(m) } label: { Image(systemName: "eject.fill") }
                            .accessibilityLabel(Text("Déconnecter \(m.share)"))
                            .buttonStyle(.borderless).help(Text("Déconnecter"))
                    }
                    .padding(.vertical, 2)
                }
                Divider()
            }

            if !s.groups.isEmpty {
                SectionTitle("Groupes")
                ForEach(s.groups) { g in GroupRow(group: g) }
                Divider()
            }

            SectionTitle("Serveurs")
            if s.servers.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Recherche de serveurs sur le réseau…").foregroundStyle(.secondary)
                }
            }
            ForEach(s.servers) { srv in ServerSection(server: srv) }

            if !s.selected.isEmpty {
                HStack {
                    Button { s.connectSelected() } label: {
                        Text("Connecter la sélection (\(s.selected.count))").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    Button { groupName = ""; askGroupName = true } label: { Image(systemName: "folder.badge.plus") }
                        .help(Text("Enregistrer la sélection comme groupe"))
                        .accessibilityLabel(Text("Enregistrer la sélection comme groupe"))
                }
                .controlSize(.large)
            }

            Divider()

            HStack {
                TextField("Ajouter un serveur (nom ou adresse IP)", text: $newHost)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Ajouter", action: add).disabled(newHost.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let msg = s.message {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Color.rebranche)
                    Text(verbatim: msg).font(.caption).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { s.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                        .accessibilityLabel(Text("Fermer le message"))
                }
            }

            HStack {
                if !s.mounted.isEmpty {
                    Button("Tout déconnecter") { s.disconnectAll() }
                }
                Spacer()
                Text(verbatim: "v\(s.version)").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(width: 380)
        .tint(Color.rebranche)
        .alert("Nouveau groupe", isPresented: $askGroupName) {
            TextField("Nom du groupe", text: $groupName)
            Button("Créer") { s.createGroup(named: groupName) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(s.selected.isEmpty ? "Le groupe contiendra les partages connectés en ce moment."
                                    : "Le groupe contiendra les partages cochés.")
        }
    }

    private func add() {
        s.addServer(newHost)
        newHost = ""
    }

    private func displayHost(_ m: MountedShare) -> String {
        s.server(for: m)?.name ?? m.host
    }
}

struct SectionTitle: View {
    let key: LocalizedStringKey
    init(_ k: LocalizedStringKey) { key = k }
    var body: some View {
        Text(key).textCase(.uppercase).font(.caption).fontWeight(.semibold).foregroundStyle(.secondary)
    }
}

struct ServerSection: View {
    @EnvironmentObject var s: Store
    let server: Server

    var body: some View {
        let open = !s.collapsed.contains(server.id)
        let state = s.listState[server.id] ?? .idle
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button { s.toggleCollapsed(server) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(open ? 90 : 0))
                            .frame(width: 10)
                        Image(systemName: "server.rack")
                        Text(verbatim: server.name).fontWeight(.semibold)
                        HealthDot(health: s.health(server), drops: s.drops(server, days: 1))
                        if server.name.lowercased() != server.host.lowercased() {
                            Text(verbatim: server.host).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if state == .loading { ProgressView().controlSize(.small) }
                Menu {
                    Button("Actualiser la liste") { s.refreshShares(server) }
                    Button("S'identifier dans le Finder…") { s.login(server) }
                    Divider()
                    if server.mac != nil {
                        Toggle("Réveiller au besoin (Wake-on-LAN)", isOn: Binding(
                            get: { server.wake == true }, set: { s.setWake(server, $0) }))
                        Button("Réveiller maintenant") { s.wake(server) }
                    } else {
                        Text("Réveil : adresse matérielle pas encore connue")
                    }
                    if server.manual || state == .unreachable {
                        Divider()
                        Button("Retirer ce serveur", role: .destructive) { s.removeServer(server) }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(Text("Options de \(server.name)"))
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            if open {
                VStack(alignment: .leading, spacing: 3) {
                    switch state {
                    case .needsLogin:
                        HStack {
                            Text("Identification requise").font(.caption).foregroundStyle(.secondary)
                            Button("S'identifier…") { s.login(server) }.controlSize(.small)
                        }
                    case .unreachable:
                        if let t = s.wokeAt[server.id], Date().timeIntervalSince(t) < 180 {
                            Text("Signal de réveil envoyé, en attente du serveur…").font(.caption).foregroundStyle(Color.rebranche)
                        } else {
                            Text("Serveur injoignable pour l'instant").font(.caption).foregroundStyle(.secondary)
                        }
                    case .error(let m):
                        Text(verbatim: m).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    default: EmptyView()
                    }
                    let names = s.shares[server.id] ?? []
                    if names.isEmpty && state == .ok {
                        Text("Aucun partage visible").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(names, id: \.self) { name in ShareRow(server: server, name: name) }
                }
                .padding(.leading, 22)
            }
        }
        .padding(.vertical, 2)
    }
}

struct ShareRow: View {
    @EnvironmentObject var s: Store
    let server: Server
    let name: String

    var body: some View {
        let k = s.key(server, name)
        HStack(spacing: 6) {
            if let m = s.mountedShare(server, name) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Button { s.open(m) } label: {
                    Text(verbatim: name).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help(Text("Ouvrir dans le Finder"))
                Button { s.disconnect(m) } label: { Image(systemName: "eject") }
                    .accessibilityLabel(Text("Déconnecter \(name)"))
                    .buttonStyle(.borderless).help(Text("Déconnecter"))
            } else if s.busy.contains(k) {
                ProgressView().controlSize(.mini).frame(width: 14)
                Text(verbatim: name).foregroundStyle(.secondary)
                Spacer()
            } else {
                Toggle(isOn: Binding(get: { s.selected.contains(k) }, set: { _ in s.toggleSelected(server, name) })) {
                    Text(verbatim: name)
                }
                .toggleStyle(.checkbox)
                Spacer()
                if s.isWanted(server, name) {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.rebranche)
                        .help(Text("Se reconnectera automatiquement dès que le serveur répond"))
                    Button { s.forget(server, name) } label: { Image(systemName: "xmark.circle") }
                        .accessibilityLabel(Text("Ne plus reconnecter \(name)"))
                        .buttonStyle(.borderless).help(Text("Ne plus reconnecter automatiquement"))
                }
            }
        }
    }
}

/// Voyant de santé d'un serveur (vert, orange, rouge, gris), avec une bulle d'aide.
struct HealthDot: View {
    let health: Health
    let drops: Int

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(Circle().strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
            .help(Text(label))
            .accessibilityElement()
            .accessibilityLabel(Text(label))
    }

    private var color: Color {
        switch health {
        case .good: .green
        case .unstable: .orange
        case .down: .red
        case .unknown: .gray.opacity(0.5)
        }
    }

    private var label: String {
        switch health {
        case .good: String(localized: "En bonne santé")
        case .unstable:
            drops >= 3 ? String(localized: "Instable : \(drops) déconnexions en 24 h")
                       : String(localized: "Un partage attend d'être reconnecté")
        case .down: String(localized: "Ne répond pas")
        case .unknown: String(localized: "Pas encore vérifié")
        }
    }
}

/// Un groupe de partages : connecter ou déconnecter tout le groupe d'un clic.
struct GroupRow: View {
    @EnvironmentObject var s: Store
    let group: ShareGroup
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        let n = s.connectedCount(group), total = group.members.count
        HStack(spacing: 8) {
            Image(systemName: n == total ? "folder.fill.badge.person.crop" : "folder.badge.person.crop")
                .foregroundStyle(n == total ? Color.rebranche : .secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: group.name).lineLimit(1)
                Text("\(n) sur \(total) connecté(s)").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if n < total {
                Button("Connecter") { s.connectGroup(group) }.controlSize(.small)
            }
            if n > 0 {
                Button { s.disconnectGroup(group) } label: { Image(systemName: "eject.fill") }
                    .buttonStyle(.borderless)
                    .help(Text("Déconnecter le groupe"))
                    .accessibilityLabel(Text("Déconnecter le groupe \(group.name)"))
            }
            Menu {
                Button("Renommer…") { newName = group.name; renaming = true }
                Button("Supprimer le groupe", role: .destructive) { s.deleteGroup(group) }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel(Text("Options du groupe \(group.name)"))
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.vertical, 2)
        .help(Text(verbatim: group.members.map(\.share).joined(separator: ", ")))
        .alert("Renommer le groupe", isPresented: $renaming) {
            TextField("Nom du groupe", text: $newName)
            Button("Renommer") { s.renameGroup(group, to: newName) }
            Button("Annuler", role: .cancel) {}
        }
    }
}
