// Rebranché — point d'entrée, fenêtres (principale, Réglages, À propos) et icône de la barre des menus.

import SwiftUI
import AppKit

/// Gère les fenêtres. Pendant qu'une fenêtre est ouverte, l'app apparaît dans le Dock ;
/// quand toutes sont fermées, elle retourne discrètement dans la barre des menus.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    let actions = WindowActions()
    let updates = Updates()
    private var windows: [String: NSWindow] = [:]
    private var atLogin = false

    override init() {
        super.init()
        actions.openSettings = { [weak self] in self?.showSettings() }
        actions.openAbout = { [weak self] in self?.showAbout() }
        actions.checkForUpdates = { [weak self] in self?.updates.checkNow() }
        actions.openHistory = { [weak self] in self?.showHistory() }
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
        if !atLogin { showMain() }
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

// MARK: - App

@main
struct RebrancheApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environmentObject(delegate.store)
                .environmentObject(delegate.actions)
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
