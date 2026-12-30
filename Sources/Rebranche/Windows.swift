// Rebranché — point d'entrée, fenêtres (principale, Réglages, À propos) et icône de la barre des menus.

import SwiftUI
import AppKit
import RebrancheCore

/// Gère les fenêtres. Pendant qu'une fenêtre est ouverte, l'app apparaît dans le Dock ;
/// quand toutes sont fermées, elle retourne discrètement dans la barre des menus.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    let actions = WindowActions()
    let updates = Updates()
    private var windows: [String: NSWindow] = [:]
    private var atLogin = false
    private var hotKey: HotKey?
    static weak var shared: AppDelegate?

    override init() {
        super.init()
        actions.openSettings = { [weak self] in self?.showSettings() }
        actions.openAbout = { [weak self] in self?.showAbout() }
        actions.checkForUpdates = { [weak self] in self?.updates.checkNow() }
        actions.openHistory = { [weak self] in self?.showHistory() }
        AppDelegate.shared = self
    }

    func applicationWillFinishLaunching(_ n: Notification) {
        // Lancée automatiquement à l'ouverture de session ? Alors on reste discret (barre des menus seulement).
        if let ev = NSAppleEventManager.shared().currentAppleEvent,
           ev.eventID == kAEOpenApplication,
           ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            atLogin = true
        }
        if ProcessInfo.processInfo.systemUptime < 180 { atLogin = true }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        if Store.demo { startDemo(); return }
        Journal.write("Rebranché \(store.version) (\(store.build)) démarré\(atLogin ? " à l'ouverture de session" : "") : \(store.wanted.count) partage(s) gardé(s) connecté(s)")
        let hk = HotKey { [weak self] in self?.toggleMain() }
        hk.set(store.hotKey)
        store.onHotKeyChange = { [weak hk] id in hk?.set(id) }
        hotKey = hk
        if shouldWelcome() { showWelcome() } else if !atLogin { showMain() }
    }

    /// Bienvenue : une seule fois, pour une nouvelle installation (rien d'enregistré encore).
    /// Ceux qui mettent à jour ne la voient pas. `--welcome` la force (essais).
    private func shouldWelcome() -> Bool {
        let d = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("--welcome") { return true }
        if d.bool(forKey: "welcomeShown") { return false }
        d.set(true, forKey: "welcomeShown")
        return store.servers.isEmpty && store.wanted.isEmpty
    }

    /// Raccourci clavier : ouvre la fenêtre, ou la ferme si elle est déjà devant.
    func toggleMain() {
        if let w = windows["main"], w.isVisible, w.isKeyWindow, NSApp.isActive { w.performClose(nil); return }
        showMain()
    }

    // MARK: Commandes rebranche:// (app Raccourcis, Terminal, autres apps)

    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls { handle(u) }
    }

    /// rebranche://connect-all · disconnect-all · open · history
    /// rebranche://connect-group?name=Studio · disconnect-group?name=Studio
    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "rebranche", !Store.demo else { return }
        let cmd = (url.host ?? url.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "name" })?.value ?? ""
        log.notice("Commande reçue : \(cmd, privacy: .public) \(name, privacy: .public)")
        switch cmd {
        case "connect-all": store.connectAllWanted()
        case "disconnect-all": store.disconnectAll()
        case "open": showMain()
        case "history": showHistory()
        case "connect-group", "disconnect-group":
            guard let g = findGroup(name, in: store.groups) else {
                Notifier.post(String(localized: "Groupe introuvable"),
                              String(localized: "Aucun groupe ne s'appelle « \(name) »."))
                return
            }
            if cmd == "connect-group" { store.connectGroup(g) } else { store.disconnectGroup(g) }
        default:
            log.error("Commande inconnue : \(cmd, privacy: .public)")
        }
    }

    // MARK: Mode démo (captures d'écran et GIF)

    private func startDemo() {
        showMain()
        if let dir = demoArgument("--demo-shots") {
            let out = URL(fileURLWithPath: dir)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated {
                    if let w = self.windows["main"] { demoSnapshot(w, to: out.appendingPathComponent("main.png")) }
                    self.showSettings()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                MainActor.assumeIsolated {
                    if let w = self.windows["settings"] { demoSnapshot(w, to: out.appendingPathComponent("settings.png")) }
                    self.showAbout()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
                MainActor.assumeIsolated {
                    if let w = self.windows["about"] { demoSnapshot(w, to: out.appendingPathComponent("about.png")) }
                    self.showHistory()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                MainActor.assumeIsolated {
                    if let w = self.windows["history"] { demoSnapshot(w, to: out.appendingPathComponent("history.png")) }
                    self.showWelcome()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 7.5) {
                MainActor.assumeIsolated {
                    if let w = self.windows["welcome"] { demoSnapshot(w, to: out.appendingPathComponent("welcome.png")) }
                    NSApp.terminate(nil)
                }
            }
        } else if let dir = demoArgument("--demo-gif") {
            let out = URL(fileURLWithPath: dir)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated {
                    self.store.runDemoScript()
                    var i = 0
                    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
                        MainActor.assumeIsolated {
                            if let w = self.windows["main"] {
                                demoSnapshot(w, to: out.appendingPathComponent(String(format: "frame-%04d.png", i)))
                            }
                            i += 1
                            if i >= 140 { t.invalidate(); NSApp.terminate(nil) }
                        }
                    }
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMain()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Fenêtres

    func showMain() {
        show("main", title: String(localized: "Rebranché"), resizable: false) {
            ContentView().environmentObject(self.store).environmentObject(self.actions)
        }
    }

    func showWelcome() {
        show("welcome", title: String(localized: "Bienvenue dans Rebranché"), resizable: false) {
            WelcomeView(done: { [weak self] in
                self?.windows["welcome"]?.close()
                self?.showMain()
            }).environmentObject(self.store)
        }
    }

    func showSettings() {
        show("settings", title: String(localized: "Réglages de Rebranché"), resizable: false) {
            SettingsView().environmentObject(self.store).environmentObject(self.updates)
        }
    }

    func showHistory() {
        show("history", title: String(localized: "Historique de Rebranché"), resizable: false) {
            HistoryView().environmentObject(self.store)
        }
    }

    func showAbout() {
        show("about", title: String(localized: "À propos de Rebranché"), resizable: false) {
            AboutView().environmentObject(self.store)
        }
    }

    private func show<V: View>(_ id: String, title: String, resizable: Bool, content: () -> V) {
        let w: NSWindow
        if let existing = windows[id] {
            w = existing
        } else {
            let host = NSHostingController(rootView: content().tint(Color.rebranche))
            host.sizingOptions = [.preferredContentSize]
            w = NSWindow(contentViewController: host)
            w.title = title
            w.styleMask = resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("Rebranche-\(id)")
            windows[id] = w
        }
        NSApp.setActivationPolicy(.regular)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ n: Notification) {
        let closing = n.object as? NSWindow
        let othersVisible = windows.values.contains { $0 !== closing && $0.isVisible }
        if !othersVisible { NSApp.setActivationPolicy(.accessory) }
    }
}

// MARK: - Icône de la barre des menus

/// Icône monochrome (comme toutes les icônes de la barre des menus), avec un point orange
/// quand un partage attend d'être reconnecté.
func menuBarImage(filled: Bool, pending: Bool) -> NSImage {
    let name = filled ? "externaldrive.connected.to.line.below.fill" : "externaldrive.connected.to.line.below"
    let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
    guard let sym = NSImage(systemSymbolName: name, accessibilityDescription: "Rebranché")?
        .withSymbolConfiguration(cfg) else { return NSImage() }
    guard pending else {
        sym.isTemplate = true
        return sym
    }
    let dot: CGFloat = 6
    let size = NSSize(width: sym.size.width + 3, height: sym.size.height)
    let img = NSImage(size: size, flipped: false) { _ in
        // Couleur du texte de la barre des menus (s'adapte au mode clair / sombre).
        let tinted = sym.withSymbolConfiguration(.init(paletteColors: [NSColor.labelColor])) ?? sym
        tinted.draw(in: NSRect(x: 0, y: 0, width: sym.size.width, height: sym.size.height))
        NSColor(red: 0.90, green: 0.40, blue: 0.24, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: size.width - dot, y: size.height - dot, width: dot, height: dot)).fill()
        return true
    }
    img.isTemplate = false
    img.accessibilityDescription = String(localized: "Rebranché — partage en attente de reconnexion")
    return img
}

struct MenuBarIcon: View {
    @ObservedObject var store: Store
    var body: some View {
        Image(nsImage: menuBarImage(filled: !store.mounted.isEmpty, pending: store.pendingCount > 0))
    }
}

// MARK: - Fenêtre de la barre des menus

/// Garde la fenêtre de la barre des menus collée sous la barre quand son contenu rapetisse
/// (ex. après « Tout déconnecter ») : sans ça, macOS garde le bas de la fenêtre en place
/// et la fenêtre flotte au milieu de l'écran.
private struct MenuBarTopAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ v: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        private var top: CGFloat?
        private var observers: [NSObjectProtocol] = []
        private var fixing = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            guard let w = window else { return }
            top = nil
            let nc = NotificationCenter.default
            // Position de référence : le haut de la fenêtre quand elle s'ouvre ou se déplace.
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didMoveNotification] {
                observers.append(nc.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.remember() }
                })
            }
            observers.append(nc.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reanchor() }
            })
            DispatchQueue.main.async { [weak self] in self?.remember() }
        }

        private func remember() {
            guard !fixing, let w = window, w.isVisible else { return }
            top = w.frame.maxY
        }

        private func reanchor() {
            guard let w = window, let t = top, abs(w.frame.maxY - t) > 0.5 else { return }
            fixing = true
            w.setFrameTopLeftPoint(NSPoint(x: w.frame.minX, y: t))
            fixing = false
        }

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
    }
}

// MARK: - App

@main
struct RebrancheApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environmentObject(delegate.store)
                .environmentObject(delegate.actions)
                .background(MenuBarTopAnchor())
        } label: {
            MenuBarIcon(store: delegate.store)
        }
        .menuBarExtraStyle(.window)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("À propos de Rebranché") { delegate.showAbout() }
                Button("Rechercher les mises à jour…") { delegate.updates.checkNow() }
                    .disabled(Store.demo)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Réglages…") { delegate.showSettings() }
                    .keyboardShortcut(",", modifiers: .command)
                Button("Historique…") { delegate.showHistory() }
                    .keyboardShortcut("y", modifiers: .command)
            }
        }
    }
}
