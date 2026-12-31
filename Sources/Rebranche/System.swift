// Rebranché — accès au système : montages, trousseau, réseau, Bonjour.

import Foundation
import AppKit
import Network
import NetFS
import Security
import OSLog
import dnssd
import UserNotifications
import UniformTypeIdentifiers
import RebrancheCore

let log = Logger(subsystem: "io.github.djmapmusic.rebranche", category: "app")

// MARK: - Table des montages

private func cString<T>(_ tuple: inout T) -> String {
    withUnsafePointer(to: &tuple) {
        $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { String(cString: $0) }
    }
}

/// Liste les partages SMB montés en ce moment (lecture non bloquante, même si un serveur ne répond plus).
func currentSMBMounts() -> [MountedShare] {
    var buf: UnsafeMutablePointer<statfs>?
    let n = getmntinfo(&buf, MNT_NOWAIT)
    guard n > 0, let b = buf else { return [] }
    var out: [MountedShare] = []
    for i in 0..<Int(n) {
        var fs = b[i]
        guard cString(&fs.f_fstypename) == "smbfs",
              let src = parseMountSource(cString(&fs.f_mntfromname)) else { continue }
        let path = cString(&fs.f_mntonname)
        if isSystemMount(path: path) { continue }
        out.append(MountedShare(host: src.host, share: src.share, path: path))
    }
    return out.sorted { $0.share.localizedCaseInsensitiveCompare($1.share) == .orderedAscending }
}

// MARK: - Trousseau

/// Nom d'utilisateur mémorisé dans le trousseau pour ce serveur (jamais le mot de passe).
func keychainAccount(for server: Server) -> String? {
    let n = normHost(server.host)
    let candidates = [n, cleanHost(server.host), n + ".local", server.name, server.name + "._smb._tcp.local"]
    for c in Set(candidates) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: c,
            kSecAttrProtocol as String: kSecAttrProtocolSMB,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
           let d = item as? [String: Any],
           let acct = d[kSecAttrAccount as String] as? String, !acct.isEmpty {
            return acct
        }
    }
    return nil
}

// MARK: - Réseau

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func run(_ f: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        if !done { done = true; f() }
    }
}

/// Le serveur répond-il sur le port SMB (445) ?
func isReachable(_ host: String, timeout: Double = 3) async -> Bool {
    await withCheckedContinuation { cont in
        let once = Once()
        let conn = NWConnection(host: NWEndpoint.Host(host), port: 445, using: .tcp)
        let finish: @Sendable (Bool) -> Void = { ok in once.run { conn.cancel(); cont.resume(returning: ok) } }
        conn.stateUpdateHandler = { st in
            switch st {
            case .ready: finish(true)
            case .failed, .cancelled: finish(false)
            default: break
            }
        }
        conn.start(queue: .global())
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
    }
}

/// Adresses IP d'un hôte (pour reconnaître un même serveur monté par son nom ou par son IP).
func resolveAddresses(_ host: String) -> [String] {
    var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM,
                         ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
    var res: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return [] }
    defer { freeaddrinfo(first) }
    var out: [String] = []
    var p: UnsafeMutablePointer<addrinfo>? = first
    while let ai = p {
        var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(ai.pointee.ai_addr, ai.pointee.ai_addrlen, &buf, socklen_t(buf.count),
                       nil, 0, NI_NUMERICHOST) == 0 {
            var s = String(cString: buf)
            if let pct = s.firstIndex(of: "%") { s = String(s[..<pct]) }   // fe80::1%en0 → fe80::1
            out.append(s.lowercased())
        }
        p = ai.pointee.ai_next
    }
    return Array(Set(out))
}

// MARK: - smbutil

enum ListResult: Sendable { case ok([String]), failed(ListFailure) }

/// Liste les partages d'un serveur avec smbutil (utilise le trousseau, ne demande jamais de mot de passe).
func listShares(host: String, user: String?) -> ListResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/smbutil")
    p.arguments = ["view", "-N", smbutilTarget(host: host, user: user)]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return .failed(.other(error.localizedDescription)) }
    DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if p.isRunning { p.terminate() } }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let out = String(decoding: data, as: UTF8.self)
    if p.terminationReason == .uncaughtSignal { return .failed(.unreachable) }
    if p.terminationStatus != 0 { return .failed(classifySmbutilFailure(out)) }
    return .ok(parseShareList(out))
}

// MARK: - Montage

/// Monte smb://utilisateur@hôte/partage avec NetFS (le moteur du Finder). Retourne 0 si OK.
/// - Montage « souple » : si le serveur disparaît, les accès échouent au lieu de figer le Finder.
/// - Après `timeout` secondes (45 s en automatique, 120 s à la main, le temps de taper un mot de passe),
///   on arrête d'attendre et on retourne ETIMEDOUT, mais la demande continue : l'annuler laisse un dossier vide dans /Volumes,
///   et la tentative suivante se monterait alors sous « Nom-1 ». Le résultat tardif arrive par `late`.
///   Après `giveUp` secondes sans réponse, la demande est vraiment annulée.
func mountShare(host: String, user: String?, share: String, interactive: Bool, hidden: Bool,
                timeout: Double? = nil, giveUp: Double? = nil,
                late: (@Sendable (Int32) -> Void)? = nil) async -> Int32 {
    guard let url = makeShareURL(host: host, user: user, share: share) else { return EINVAL }

    let openOpts = NSMutableDictionary()
    openOpts["UIOption"] = interactive ? "AllowUI" : "NoUI"          // kNAUIOptionKey
    let mountOpts = NSMutableDictionary()
    mountOpts["SoftMount"] = true                                     // kNetFSSoftMountKey
    if hidden { mountOpts["MountFlags"] = NSNumber(value: MNT_DONTBROWSE) } // kNetFSMountFlagsKey

    return await withCheckedContinuation { cont in
        let state = MountWait()
        var req: AsyncRequestID?
        let rc = NetFSMountURLAsync(url as CFURL, nil, nil, nil, openOpts, mountOpts, &req, DispatchQueue.global()) { status, _, _ in
            if state.finish() { cont.resume(returning: status) } else { late?(status) }
        }
        if rc != 0 {
            if state.finish() { cont.resume(returning: rc) }
        } else if let r = req {
            nonisolated(unsafe) let rid = r
            let wait = timeout ?? (interactive ? 120 : 45)
            let stop = giveUp ?? (interactive ? 600 : 240)
            DispatchQueue.global().asyncAfter(deadline: .now() + wait) {
                if state.answerEarly() { cont.resume(returning: ETIMEDOUT) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + stop) {
                if !state.isFinished { NetFSMountURLCancel(rid) }
            }
        }
    }
}

/// Suit une demande de montage : réponse déjà donnée à l'appelant ? demande terminée ?
private final class MountWait: @unchecked Sendable {
    private let lock = NSLock()
    private var answered = false
    private var finished = false
    /// La demande se termine. Vrai s'il faut encore répondre à l'appelant (sinon : résultat tardif).
    func finish() -> Bool {
        lock.lock(); defer { lock.unlock() }
        finished = true
        if answered { return false }
        answered = true
        return true
    }
    /// Délai dépassé : vrai s'il faut répondre ETIMEDOUT maintenant.
    func answerEarly() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if answered { return false }
        answered = true
        return true
    }
    var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return finished }
}

/// Démonte de force un partage dont le serveur ne répond plus (évite un Finder figé).
func forceUnmount(_ path: String) -> Bool {
    unmount(path, MNT_FORCE) == 0
}

func describeMountError(_ code: Int32) -> String {
    switch code {
    case -128: return String(localized: "Connexion annulée.")
    case ENOENT: return String(localized: "Ce partage n'existe pas (ou plus) sur le serveur.")
    case EACCES, EAUTH, EPERM: return String(localized: "Identifiant ou mot de passe refusé.")
    case EHOSTDOWN, EHOSTUNREACH, ENETUNREACH: return String(localized: "Serveur injoignable.")
    case ETIMEDOUT: return String(localized: "Le serveur ne répond pas (délai dépassé).")
    default: return String(localized: "Échec de la connexion (code \(Int(code))).")
    }
}

// MARK: - Notifications

enum Notifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, err in
            if let err { log.error("Notifications : \(err.localizedDescription, privacy: .public)") }
            else if !ok { log.notice("Notifications refusées par l'utilisateur") }
        }
    }

    static func post(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

// MARK: - Journal

/// Journal de Rebranché, gardé d'une session à l'autre : ~/Library/Logs/Rebranche/rebranche.log
/// (deux fichiers de 512 Ko au plus). Jamais de mot de passe, ni d'adresse IP ou matérielle.
enum Journal {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Rebranche/rebranche.log")
    private static let queue = DispatchQueue(label: "io.github.djmapmusic.rebranche.journal")
    private static let limit = 512 * 1024

    static func write(_ message: String) {
        guard !Store.demo else { return }
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current,
                                                formatOptions: [.withInternetDateTime])
        let line = Data("\(stamp)  \(message)\n".utf8)
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > limit {
                let old = url.appendingPathExtension("1")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: line)
            } else {
                try? line.write(to: url)
            }
        }
    }

    /// Tout le journal (ancien fichier compris), du plus ancien au plus récent.
    static func contents() -> String {
        queue.sync {
            [url.appendingPathExtension("1"), url]
                .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
                .joined()
        }
    }
}

/// Exporte le journal de Rebranché dans un fichier texte choisi par l'utilisateur.
@MainActor
func exportLog() {
    var text = Journal.contents()
    if text.isEmpty { text = String(localized: "Aucune entrée dans le journal pour cette session.") }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Rebranche-journal.txt"
    panel.allowedContentTypes = [.plainText]
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try? text.write(to: url, atomically: true, encoding: .utf8)
    NSWorkspace.shared.activateFileViewerSelecting([url])
}

// MARK: - Découverte Bonjour (NWBrowser + résolution DNS-SD)

/// Trouve les serveurs SMB annoncés sur le réseau local et donne leur vrai nom d'hôte
/// (le nom Bonjour d'un NAS n'est pas toujours son nom d'hôte).
@MainActor
final class Discovery {
    var onFound: ((_ name: String, _ host: String) -> Void)?
    private var browser: NWBrowser?
    private var resolvers: [String: BonjourResolver] = [:]

    func start() {
        let b = NWBrowser(for: .bonjour(type: "_smb._tcp", domain: "local."), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] _, changes in
            for change in changes {
                guard case let .added(result) = change,
                      case let .service(name, type, domain, _) = result.endpoint else { continue }
                Task { @MainActor in self?.resolve(name: name, type: type, domain: domain) }
            }
        }
        b.stateUpdateHandler = { state in
            if case let .failed(err) = state { log.error("Découverte Bonjour : \(err.localizedDescription, privacy: .public)") }
        }
        b.start(queue: .main)
        browser = b
    }

    func restart() {
        browser?.cancel()
        browser = nil
        resolvers.removeAll()
        start()
    }

    private func resolve(name: String, type: String, domain: String) {
        guard resolvers[name] == nil else { return }
        let r = BonjourResolver(name: name, type: type, domain: domain) { [weak self] host in
            guard let self else { return }
            self.resolvers[name] = nil
            if let host {
                log.info("Serveur trouvé : \(name, privacy: .public) → \(host, privacy: .public)")
                self.onFound?(name, host)
            }
        }
        resolvers[name] = r
        r.start()
    }
}

@MainActor
private final class BonjourResolver {
    private let name: String, type: String, domain: String
    private let completion: (String?) -> Void
    private var ref: DNSServiceRef?
    private var finished = false

    init(name: String, type: String, domain: String, completion: @escaping (String?) -> Void) {
        self.name = name; self.type = type; self.domain = domain; self.completion = completion
    }

    func start() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let err = DNSServiceResolve(&ref, 0, 0, name, type, domain, { _, _, _, errorCode, _, hosttarget, _, _, _, context in
            guard let context else { return }
            let host: String? = (errorCode == kDNSServiceErr_NoError && hosttarget != nil)
                ? String(cString: hosttarget!) : nil
            let me = Unmanaged<BonjourResolver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.finish(host) }
        }, ctx)
        guard err == kDNSServiceErr_NoError, let r = ref else { finish(nil); return }
        DNSServiceSetDispatchQueue(r, .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            MainActor.assumeIsolated { self?.finish(nil) }
        }
    }

    private func finish(_ host: String?) {
        guard !finished else { return }
        finished = true
        if let r = ref { DNSServiceRefDeallocate(r); ref = nil }
        completion(host.map(cleanHost))
    }
}
