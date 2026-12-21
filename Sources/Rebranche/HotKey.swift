// Rebranché — raccourci clavier global pour ouvrir la fenêtre, de n'importe quelle app.
// Utilise RegisterEventHotKey (Carbon) : aucune permission d'accessibilité n'est demandée.

import AppKit
import Carbon.HIToolbox

/// Les raccourcis proposés dans les Réglages.
struct HotKeyChoice: Identifiable, Hashable {
    let id: String
    let label: String          // affiché tel quel (symboles du clavier Mac)
    let keyCode: UInt32
    let modifiers: UInt32

    static let defaultID = "ctrl-opt-cmd-r"
    static let all: [HotKeyChoice] = [
        HotKeyChoice(id: "ctrl-opt-cmd-r", label: "⌃⌥⌘R", keyCode: UInt32(kVK_ANSI_R),
                     modifiers: UInt32(controlKey | optionKey | cmdKey)),
        HotKeyChoice(id: "ctrl-opt-cmd-b", label: "⌃⌥⌘B", keyCode: UInt32(kVK_ANSI_B),
                     modifiers: UInt32(controlKey | optionKey | cmdKey)),
        HotKeyChoice(id: "ctrl-opt-cmd-n", label: "⌃⌥⌘N", keyCode: UInt32(kVK_ANSI_N),
                     modifiers: UInt32(controlKey | optionKey | cmdKey)),
        HotKeyChoice(id: "shift-opt-cmd-r", label: "⇧⌥⌘R", keyCode: UInt32(kVK_ANSI_R),
                     modifiers: UInt32(shiftKey | optionKey | cmdKey)),
    ]
}

@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private static var current: HotKey?

    init(action: @escaping () -> Void) {
        self.action = action
        HotKey.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.current?.action() } }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    /// Active le raccourci choisi ("" = aucun). Renvoie faux si macOS le refuse (déjà pris).
    @discardableResult
    func set(_ id: String) -> Bool {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        guard let c = HotKeyChoice.all.first(where: { $0.id == id }) else { return true }
        let hkID = EventHotKeyID(signature: OSType(0x5242_4E43), id: 1)     // « RBNC »
        let st = RegisterEventHotKey(c.keyCode, c.modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        if st != noErr { log.error("Raccourci \(c.label, privacy: .public) refusé (\(st))") }
        return st == noErr
    }
}
