// Rebranché — mode démo : données inventées pour les captures d'écran et le GIF de présentation.
// Lancement : Rebranche --demo [--demo-shots <dossier>] [--demo-gif <dossier>] [-AppleLanguages "(en)"]
// Aucune vraie donnée (serveurs, adresses, comptes) n'est lue ni enregistrée dans ce mode.

import AppKit
import RebrancheCore

extension Store {
    /// Langue de l'interface (fr, en, es) pour choisir des noms inventés cohérents.
    private static var demoLang: String {
        let l = Bundle.main.preferredLocalizations.first ?? "fr"
        return ["en", "es"].contains(l) ? l : "fr"
    }

    func setupDemo() {
        let names: (home: String, studio: String, homeShares: [String], studioShares: [String])
        switch Store.demoLang {
        case "en": names = ("Home-NAS", "Studio-NAS", ["Documents", "Music", "Photos", "Time Machine"], ["Archive", "Projects", "Videos"])
        case "es": names = ("Casa-NAS", "Estudio-NAS", ["Documentos", "Música", "Fotos", "Time Machine"], ["Archivo", "Proyectos", "Vídeos"])
        default:   names = ("Maison-NAS", "Studio-NAS", ["Documents", "Musique", "Photos", "Time Machine"], ["Archives", "Projets", "Vidéos"])
        }
        let home = Server(name: names.home, host: names.home.lowercased() + ".local", manual: false)
        let studio = Server(name: names.studio, host: names.studio.lowercased() + ".local", manual: false)
        servers = [home, studio]
        shares = [home.id: names.homeShares, studio.id: names.studioShares]
        listState = [home.id: .ok, studio.id: .ok]
        mounted = [MountedShare(host: home.host, share: names.homeShares[0], path: "/Volumes/" + names.homeShares[0])]
        wanted = [Wanted(server: home.id, share: names.homeShares[0])]
        selected = []; busy = []; message = nil; demoOffline = []
        reachable = [home.id: true, studio.id: true]
        // Un groupe inventé : un dossier connecté, l'autre pas encore.
        let groupName: String
        switch Store.demoLang {
        case "en": groupName = "Work"
        case "es": groupName = "Trabajo"
        default:   groupName = "Travail"
        }
        groups = [ShareGroup(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: groupName,
                             members: [Wanted(server: home.id, share: names.homeShares[0]),
                                       Wanted(server: studio.id, share: names.studioShares[1])])]
        // Un peu d'historique inventé, pour la fenêtre Historique.
        let now = Date()
        func ev(_ h: Double, _ k: HistoryEvent.Kind, _ s: Server, _ sh: String? = nil) -> HistoryEvent {
            HistoryEvent(date: now.addingTimeInterval(-h * 3600), kind: k, server: s.id, serverName: s.name, share: sh)
        }
        history = [
            ev(2, .restored, home, names.homeShares[0]),
            ev(2.05, .serverUp, home),
            ev(2.3, .serverDown, home),
            ev(2.3, .lost, home, names.homeShares[0]),
            ev(26, .restored, home, names.homeShares[0]),
            ev(26.1, .wake, home),
            ev(26.2, .silent, home, names.homeShares[0]),
        ]
    }

    /// Connexion simulée : un court délai, puis le partage apparaît comme connecté.
    func demoConnect(_ s: Server, _ share: String) async {
        let k = key(s, share)
        busy.insert(k)
        try? await Task.sleep(nanoseconds: 900_000_000)
        busy.remove(k)
        guard !demoOffline.contains(s.id) else { return }
        if mountedShare(s, share) == nil {
            mounted.append(MountedShare(host: s.host, share: share, path: "/Volumes/" + share))
        }
        wanted.insert(Wanted(server: s.id, share: share))
    }

    /// Scénario du GIF : on coche deux dossiers, on connecte, le NAS disparaît, puis revient tout seul.
    func runDemoScript() {
        setupDemo()
        guard let home = servers.first else { return }
        let picks = Array((shares[home.id] ?? []).dropFirst().prefix(2))
        func at(_ t: Double, _ f: @escaping @MainActor () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
        }
        if picks.count == 2 {
            at(1.5) { self.toggleSelected(home, picks[0]) }
            at(2.3) { self.toggleSelected(home, picks[1]) }
            at(3.5) { self.connectSelected() }
        }
        at(7.5) {                                     // le NAS s'éteint : ses partages tombent
            self.demoOffline.insert(home.id)
            self.listState[home.id] = .unreachable
            for m in self.mounted where self.server(for: m)?.id == home.id { self.record(.lost, home, m.share) }
            self.mounted.removeAll { self.server(for: $0)?.id == home.id }
            self.noteReachable(home, false)
        }
        at(10.5) {                                    // il revient : Rebranché reconnecte tout seul
            self.demoOffline.remove(home.id)
            self.listState[home.id] = .ok
            self.noteReachable(home, true)
            self.reconnectTick()
        }
    }
}

/// Capture d'une fenêtre de l'app par elle-même (aucune permission d'enregistrement d'écran requise),
/// en haute résolution (Retina, ×2).
@MainActor
func demoSnapshot(_ w: NSWindow, to url: URL) {
    w.makeFirstResponder(nil)
    guard let view = w.contentView?.superview ?? w.contentView else { return }
    view.layoutSubtreeIfNeeded()
    let b = view.bounds
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    rep.size = b.size
    view.cacheDisplay(in: b, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: url)
}

/// Valeur qui suit une option de lancement (ex. --demo-shots /chemin).
func demoArgument(_ name: String) -> String? {
    let a = ProcessInfo.processInfo.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}
