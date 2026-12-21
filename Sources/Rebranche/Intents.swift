// Rebranché — actions pour l'app Raccourcis (Shortcuts) et Siri.
// Elles passent par les mêmes fonctions que les boutons de la fenêtre.

import AppIntents
import Foundation
import RebrancheCore

@MainActor
private var store: Store? { AppDelegate.shared?.store }

// MARK: Groupes (choisis dans une liste par l'app Raccourcis)

struct GroupEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Groupe de partages" }
    static var defaultQuery: GroupQuery { GroupQuery() }

    var id: UUID
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct GroupQuery: EntityQuery {
    @MainActor
    private func all() -> [GroupEntity] {
        (store?.groups ?? []).map { GroupEntity(id: $0.id, name: $0.name) }
    }
    func entities(for identifiers: [UUID]) async throws -> [GroupEntity] {
        await all().filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [GroupEntity] {
        await all()
    }
}

@MainActor
private func group(_ e: GroupEntity) -> ShareGroup? {
    store?.groups.first { $0.id == e.id } ?? findGroup(e.name, in: store?.groups ?? [])
}

// MARK: Actions

struct ConnectGroupIntent: AppIntent {
    static var title: LocalizedStringResource { "Connecter un groupe" }
    static var description: IntentDescription { IntentDescription("Connecte tous les partages d'un groupe de Rebranché.") }

    @Parameter(title: "Groupe")
    var group: GroupEntity

    static var parameterSummary: some ParameterSummary { Summary("Connecter \(\.$group)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let g = Rebranche.group(group) { store?.connectGroup(g) }
        return .result()
    }
}

struct DisconnectGroupIntent: AppIntent {
    static var title: LocalizedStringResource { "Déconnecter un groupe" }
    static var description: IntentDescription { IntentDescription("Déconnecte les partages d'un groupe de Rebranché.") }

    @Parameter(title: "Groupe")
    var group: GroupEntity

    static var parameterSummary: some ParameterSummary { Summary("Déconnecter \(\.$group)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let g = Rebranche.group(group) { store?.disconnectGroup(g) }
        return .result()
    }
}

struct ConnectAllIntent: AppIntent {
    static var title: LocalizedStringResource { "Reconnecter mes partages" }
    static var description: IntentDescription { IntentDescription("Reconnecte tout de suite les partages que Rebranché garde connectés.") }

    @MainActor
    func perform() async throws -> some IntentResult {
        store?.connectAllWanted()
        return .result()
    }
}

struct DisconnectAllIntent: AppIntent {
    static var title: LocalizedStringResource { "Tout déconnecter" }
    static var description: IntentDescription { IntentDescription("Déconnecte tous les partages réseau.") }

    @MainActor
    func perform() async throws -> some IntentResult {
        store?.disconnectAll()
        return .result()
    }
}

struct OpenRebrancheIntent: AppIntent {
    static var title: LocalizedStringResource { "Ouvrir Rebranché" }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppDelegate.shared?.showMain()
        return .result()
    }
}

struct RebrancheShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ConnectAllIntent(), phrases: ["Reconnecter mes partages avec \(.applicationName)"],
                    shortTitle: "Reconnecter", systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: DisconnectAllIntent(), phrases: ["Tout déconnecter dans \(.applicationName)"],
                    shortTitle: "Tout déconnecter", systemImageName: "eject")
        AppShortcut(intent: ConnectGroupIntent(), phrases: ["Connecter un groupe avec \(.applicationName)"],
                    shortTitle: "Connecter un groupe", systemImageName: "folder.badge.plus")
    }
}
