// Rebranché — état de l'app : serveurs, partages, montages, reconnexion automatique.

import Foundation
import AppKit
import Network
import ServiceManagement
import RebrancheCore

enum ListState: Equatable {
    case idle, loading, ok, needsLogin, unreachable
    case error(String)
}

@MainActor
final class Store: ObservableObject {
    @Published var servers: [Server] = []
    @Published var shares: [String: [String]] = [:]          // par Server.id
    @Published var listState: [String: ListState] = [:]
    @Published var collapsed: Set<String> = []
    @Published var mounted: [MountedShare] = []
    @Published var selected: Set<String> = []                 // clés de partage
    @Published var busy: Set<String> = []
    @Published var wanted: Set<Wanted> = []
    @Published var message: String?
    @Published var hideFromDesktop: Bool { didSet { defaults.set(hideFromDesktop, forKey: "hide"); hideChanged() } }
    @Published var autoReconnect: Bool { didSet { defaults.set(autoReconnect, forKey: "auto"); if autoReconnect { reconnectSoon(1) } } }
    /// Intervalle de vérification, en minutes (1, 5 ou 15).
    @Published var checkInterval: Int { didSet { defaults.set(checkInterval, forKey: "interval"); scheduleCheckTimer() } }
    /// Nombre de vérifications sans réponse avant de démonter un serveur muet (0 = jamais).
    @Published var staleChecks: Int { didSet { defaults.set(staleChecks, forKey: "staleChecks") } }
    @Published var notifyDisconnect: Bool { didSet { defaults.set(notifyDisconnect, forKey: "notifyOff"); if notifyDisconnect { Notifier.requestAuthorization() } } }
    @Published var notifyReconnect: Bool { didSet { defaults.set(notifyReconnect, forKey: "notifyOn"); if notifyReconnect { Notifier.requestAuthorization() } } }
    /// Reconnecter seulement sur les réseaux connus (reconnus par leur routeur).
    @Published var onlyKnownNetworks: Bool { didSet { defaults.set(onlyKnownNetworks, forKey: "onlyKnown"); onlyKnownChanged() } }
    /// … ou quand un VPN est actif.
    @Published var allowVPN: Bool { didSet { defaults.set(allowVPN, forKey: "allowVPN"); reconnectSoon(1) } }
    @Published var knownNetworks: [NetworkPlace] = []
    /// Groupes de partages (connecter ou déconnecter plusieurs partages d'un coup).
    @Published var groups: [ShareGroup] = []
    /// Raccourci clavier global pour ouvrir Rebranché (voir HotKey.swift ; "" = aucun).
    @Published var hotKey: String { didSet { defaults.set(hotKey, forKey: "hotkey"); onHotKeyChange?(hotKey) } }
    var onHotKeyChange: ((String) -> Void)?
    /// Le réseau où se trouve le Mac en ce moment.
    @Published var network = CurrentNetwork(routerIP: nil, routerMAC: nil, vpnActive: false)
    /// Dernier signal de réveil envoyé, par serveur.
    @Published var wokeAt: [String: Date] = [:]
    /// Historique des déconnexions et reconnexions (le plus récent d'abord ; gardé sur ce Mac seulement).
    @Published var history: [HistoryEvent] = []
    /// Dernier résultat connu : le serveur répond-il ? (par Server.id)
    @Published var reachable: [String: Bool] = [:]
    /// Partages démontés exprès (serveur muet) : pas besoin de les noter aussi comme « perdus ».
    private var expectedGone: Set<String> = []
    /// Montages automatiques qui ont dépassé le délai mais sont encore en cours chez macOS :
    /// on n'en relance pas un autre (il se monterait sous « Nom-1 »).
    private var lateMounts: Set<String> = []
    /// Message affiché après « S'identifier… » ; effacé dès que la liste du serveur réussit.
    private static let loginHint = String(localized: "Identifie-toi dans la fenêtre du Finder (coche « Mémoriser dans le trousseau »), puis clique sur ↻.")
    /// Échecs de suite, pour le voyant et l'historique.
    private var healthMisses = SilenceTracker()
    /// Le Mac est en veille : aucune vérification (macOS se réveille parfois brièvement, sans réseau).
    private var sleepState = SleepState()
    private var asleep: Bool { sleepState.isAsleep(uptime: ProcessInfo.processInfo.systemUptime) }

    /// La reconnexion automatique est-elle permise ici ?
    var networkAllowed: Bool {
        reconnectAllowed(onlyKnown: onlyKnownNetworks, known: knownNetworks, currentRouterMAC: network.routerMAC,
                         vpnActive: network.vpnActive, allowVPN: allowVPN)
    }
    var currentNetworkKnown: Bool {
        guard let m = network.routerMAC else { return false }
        return knownNetworks.contains { $0.routerMAC == m }
    }

    /// Partages gérés par Rebranché qui ne sont pas connectés en ce moment.
    var pendingCount: Int {
        wanted.filter { w in
            guard let s = servers.first(where: { $0.id == w.server }) else { return false }
            return mountedShare(s, w.share) == nil
        }.count
    }

    /// Autres noms d'un même serveur (adresses IP, nom Bonjour…), pour ne pas monter deux fois le même partage.
    private var aliases: [String: Set<String>] = [:]
    /// Nombre de vérifications consécutives où un serveur avec des partages montés ne répondait plus.
    private var staleMisses = SilenceTracker()
    private var checkingStale: Set<String> = []

    /// Mode démo (option de lancement --demo) : serveurs et partages inventés, aucun accès au réseau,
    /// rien d'enregistré. Sert aux captures d'écran et au GIF de présentation.
    nonisolated static let demo = ProcessInfo.processInfo.arguments.contains("--demo")
    /// Serveurs « hors ligne » en mode démo.
    var demoOffline: Set<String> = []

    private let defaults = Store.demo ? (UserDefaults(suiteName: "io.github.djmapmusic.rebranche.demo") ?? .standard) : .standard
    private let discovery = Discovery()
    private let pathMonitor = NWPathMonitor()
    private var timers: [Timer] = []
    private var checkTimer: Timer?
    private var pendingReconnect: DispatchWorkItem?

    init() {
        if !Store.demo { Store.migrateFromMesPartages(defaults) }
        hideFromDesktop = defaults.object(forKey: "hide") as? Bool ?? true
        autoReconnect = defaults.object(forKey: "auto") as? Bool ?? true
        checkInterval = defaults.object(forKey: "interval") as? Int ?? 1
        staleChecks = defaults.object(forKey: "staleChecks") as? Int ?? 2
        notifyDisconnect = defaults.bool(forKey: "notifyOff")
        notifyReconnect = defaults.bool(forKey: "notifyOn")
        onlyKnownNetworks = defaults.bool(forKey: "onlyKnown")
        hotKey = defaults.string(forKey: "hotkey") ?? HotKeyChoice.defaultID
        allowVPN = defaults.object(forKey: "allowVPN") as? Bool ?? true
        if let d = defaults.data(forKey: "groups"), let g = try? JSONDecoder().decode([ShareGroup].self, from: d) { groups = g }
        if let d = defaults.data(forKey: "history"), let h = try? JSONDecoder().decode([HistoryEvent].self, from: d) { history = h }
        if let d = defaults.data(forKey: "networks"), let n = try? JSONDecoder().decode([NetworkPlace].self, from: d) { knownNetworks = n }
        if let d = defaults.data(forKey: "servers"), let s = try? JSONDecoder().decode([Server].self, from: d) { servers = s }
        if let d = defaults.data(forKey: "wanted"), let w = try? JSONDecoder().decode(Set<Wanted>.self, from: d) { wanted = w }
        if let d = defaults.data(forKey: "shares"), let s = try? JSONDecoder().decode([String: [String]].self, from: d) { shares = s }
        if let c = defaults.array(forKey: "collapsed") as? [String] { collapsed = Set(c) }

        if Store.demo { setupDemo(); return }

        Task { await updateNetwork() }
        refreshMounted()

        discovery.onFound = { [weak self] name, host in self?.found(name: name, host: host) }
        discovery.start()
        for s in servers { refreshShares(s) }

        // Selon l'intervalle choisi : reconnexion + détection des montages gelés. Toutes les 10 s : état des montages.
        scheduleCheckTimer()
        timers.append(Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkMissedWake()
                self?.refreshMounted()
            }
        })

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.macWoke(missed: false) }
        }
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                Journal.write("Le Mac va se mettre en veille")
                self?.sleepState.willSleep(uptime: ProcessInfo.processInfo.systemUptime)
            }
        }
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshMounted() }
            }
        }
        // Changement de réseau (Wi-Fi, câble, VPN…)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.reconnectSoon(4) }
        }
        pathMonitor.start(queue: .global())

        reconnectSoon(3)
    }

    /// Réveil du Mac (annoncé par macOS, ou déduit quand l'annonce a manqué).
    private func macWoke(missed: Bool) {
        log.info("Réveil de la veille")
        Journal.write(missed ? "Réveil non annoncé par macOS (veille annulée ?) : reprise de la reconnexion" : "Réveil du Mac")
        sleepState.didWake()
        staleMisses.macWoke(at: Date())
        healthMisses.macWoke(at: Date())
        discovery.restart()
        reconnectSoon(8)
    }

    /// macOS a annoncé la veille mais jamais le réveil : sans ça, la reconnexion resterait arrêtée.
    private func checkMissedWake() {
        if sleepState.missedWake(uptime: ProcessInfo.processInfo.systemUptime) { macWoke(missed: true) }
    }

    private func scheduleCheckTimer() {
        checkTimer?.invalidate()
        checkTimer = Timer.scheduledTimer(withTimeInterval: Double(max(1, checkInterval)) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reconnectTick() }
        }
    }

    // MARK: Persistance

    /// L'app s'appelait « Mes Partages » : on reprend ses réglages une seule fois.
    private static func migrateFromMesPartages(_ d: UserDefaults) {
        guard !d.bool(forKey: "migratedFromMesPartages") else { return }
        d.set(true, forKey: "migratedFromMesPartages")
        guard d.object(forKey: "servers") == nil,
              let old = UserDefaults(suiteName: "com.perso.mespartages") else { return }
        for k in ["hide", "auto", "servers", "wanted", "shares", "collapsed"] {
            if let v = old.object(forKey: k) { d.set(v, forKey: k) }
        }
    }

    private func save() {
        guard !Store.demo else { return }
        defaults.set(try? JSONEncoder().encode(servers), forKey: "servers")
        defaults.set(try? JSONEncoder().encode(wanted), forKey: "wanted")
        defaults.set(try? JSONEncoder().encode(shares), forKey: "shares")
        defaults.set(Array(collapsed), forKey: "collapsed")
        defaults.set(try? JSONEncoder().encode(knownNetworks), forKey: "networks")
        defaults.set(try? JSONEncoder().encode(groups), forKey: "groups")
    }

    // MARK: Serveurs

    private func found(name: String, host: String) {
        let h = cleanHost(host)
        // Déjà connu sous ce nom d'hôte, sous son nom Bonjour ou sous une de ses adresses ?
        if let i = servers.firstIndex(where: { $0.id == normHost(h) || $0.id == normHost(name) || matches($0, host: h) }) {
            addAliases(servers[i], [normHost(h), normHost(name)])
            if !servers[i].manual && servers[i].name != name { servers[i].name = name; save() }
            let st = listState[servers[i].id]
            if st == nil || st == .unreachable { refreshShares(servers[i]) }
            return
        }
        let s = Server(name: name, host: h, manual: false)
        servers.append(s)
        addAliases(s, [normHost(name)])
        sortServers(); save()
        refreshShares(s)
    }

    private func sortServers() {
        servers.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func addServer(_ raw: String) {
        let h = cleanHost(raw)
        guard !h.isEmpty else { return }
        if let s = servers.first(where: { $0.id == normHost(h) || matches($0, host: h) }) { refreshShares(s); return }
        let s = Server(name: h, host: h, manual: true)
        servers.append(s)
        sortServers(); save()
        refreshShares(s)
    }

    func removeServer(_ s: Server) {
        servers.removeAll { $0.id == s.id }
        wanted = wanted.filter { $0.server != s.id }
        shares[s.id] = nil
        listState[s.id] = nil
        aliases[s.id] = nil
        save()
    }

    func toggleCollapsed(_ s: Server) {
        if collapsed.contains(s.id) { collapsed.remove(s.id) } else { collapsed.insert(s.id) }
        save()
    }

    func refreshAll() {
        message = nil
        if Store.demo { reconnectTick(); return }
        discovery.restart()
        for s in servers { refreshShares(s) }
        refreshMounted()
        reconnectSoon(1)
    }

    func refreshShares(_ s: Server) {
        if Store.demo { listState[s.id] = demoOffline.contains(s.id) ? .unreachable : .ok; return }
        if listState[s.id] == .loading { return }
        listState[s.id] = .loading
        let host = s.host
        let user = keychainAccount(for: s)
        Task.detached {
            let ips = resolveAddresses(host)
            var r = listShares(host: host, user: user)
            if case .failed(.needsLogin) = r, user != nil { r = listShares(host: host, user: nil) } // essai invité
            let result = r
            // Serveur joignable : on note son adresse matérielle (pour pouvoir le réveiller plus tard).
            var mac: String?
            switch r { case .ok, .failed(.needsLogin): mac = hardwareAddress(ofServer: host); default: break }
            let learned = mac
            await MainActor.run {
                self.addAliases(s, ips)
                if let m = learned, let i = self.servers.firstIndex(where: { $0.id == s.id }), self.servers[i].mac != m {
                    self.servers[i].mac = m
                    self.save()
                    log.info("Adresse matérielle de \(s.name, privacy: .public) : \(m, privacy: .public)")
                }
                let before = self.listState[s.id]
                switch result {
                case .ok(let names):
                    self.shares[s.id] = names
                    self.listState[s.id] = .ok
                    self.noteReachable(s, true)
                    if self.message == Store.loginHint { self.message = nil }
                    self.save()
                case .failed(.needsLogin):
                    self.noteReachable(s, true)
                    // Un de ses partages est déjà connecté : on est donc identifié. On montre la liste
                    // connue plus les partages connectés, au lieu de redemander l'identification.
                    let here = self.mounted.filter { self.matches(s, host: $0.host) }.map(\.share)
                    if here.isEmpty {
                        self.listState[s.id] = .needsLogin
                        if before != .needsLogin { Journal.write("Liste des partages de \(s.name) : identification requise") }
                    } else {
                        var names = self.shares[s.id] ?? []
                        for n in here where !names.contains(where: { $0.lowercased() == n.lowercased() }) { names.append(n) }
                        self.shares[s.id] = names
                        self.listState[s.id] = .ok
                        if self.message == Store.loginHint { self.message = nil }
                        Journal.write("Liste des partages de \(s.name) refusée, mais \(here.count) partage(s) connecté(s) : liste connue affichée")
                    }
                case .failed(.unreachable):
                    self.listState[s.id] = .unreachable; self.noteReachable(s, false)
                    if before != .unreachable { Journal.write("Liste des partages de \(s.name) : serveur injoignable") }
                case .failed(.other(let m)):
                    log.error("Liste des partages de \(s.name, privacy: .public) : \(m, privacy: .public)")
                    if before != .error(m) { Journal.write("Liste des partages de \(s.name) : erreur (\(m))") }
                    self.listState[s.id] = .error(m)
                }
            }
        }
    }

    /// Ouvre le serveur dans le Finder : macOS affiche sa fenêtre d'identification
    /// (cocher « Mémoriser ce mot de passe dans mon trousseau »). Ensuite on réessaie.
    func login(_ s: Server) {
        if Store.demo { return }
        if let url = URL(string: "smb://" + urlHost(s.host)) { NSWorkspace.shared.open(url) }
        message = Store.loginHint
    }

    // MARK: Alias (même serveur sous plusieurs noms)

    private func addAliases(_ s: Server, _ names: [String]) {
        var set = aliases[s.id] ?? [s.id]
        for n in names where !n.isEmpty { set.insert(normHost(n)) }
        aliases[s.id] = set
    }

    private func matches(_ s: Server, host: String) -> Bool {
        (aliases[s.id] ?? [s.id]).contains(normHost(host))
    }

    /// Le serveur connu qui correspond à ce montage, s'il y en a un.
    func server(for m: MountedShare) -> Server? {
        servers.first { matches($0, host: m.host) }
    }

    // MARK: Montages

    func refreshMounted() {
        if Store.demo { return }
        let m = currentSMBMounts()
        guard m != mounted else { return }
        // Un partage géré par Rebranché vient de disparaître sans qu'on l'ait demandé ?
        let still = Set(m.map(\.path))
        for old in mounted where !still.contains(old.path) {
            guard let s = server(for: old), isWanted(s, old.share) else { continue }
            if expectedGone.remove(old.path) == nil {
                record(.lost, s, old.share)
                Journal.write("Déconnecté sans demande : \(old.share) sur \(s.name) (\(old.path))")
            }
            if notifyDisconnect {
                Notifier.post(String(localized: "Partage déconnecté"),
                              String(localized: "« \(old.share) » sur \(s.name) n'est plus connecté. Rebranché le reconnectera dès que possible."))
            }
        }
        let added = m.filter { !mounted.contains($0) }
        mounted = m
        // Un partage vient d'apparaître (identification dans le Finder, reconnexion…) :
        // la liste de son serveur peut maintenant réussir.
        for s in servers where added.contains(where: { matches(s, host: $0.host) }) {
            switch listState[s.id] {
            case .ok?, .loading?: break
            default: refreshShares(s)
            }
        }
    }

    func key(_ server: Server, _ share: String) -> String { shareKey(server.id, share) }

    func mountedShare(_ server: Server, _ share: String) -> MountedShare? {
        mounted.first { $0.share.lowercased() == share.lowercased() && matches(server, host: $0.host) }
    }

    func isWanted(_ server: Server, _ share: String) -> Bool {
        wanted.contains { $0.key == key(server, share) }
    }

    func toggleSelected(_ server: Server, _ share: String) {
        let k = key(server, share)
        if selected.contains(k) { selected.remove(k) } else { selected.insert(k) }
    }

    func connectSelected() {
        message = nil
        var jobs: [(Server, String)] = []
        for s in servers {
            for name in shares[s.id] ?? [] where selected.contains(key(s, name)) && mountedShare(s, name) == nil {
                jobs.append((s, name))
            }
        }
        selected.removeAll()
        Task {
            // Une à la fois : une seule fenêtre de mot de passe à la fois si nécessaire.
            for (s, name) in jobs { await connect(s, name, interactive: true) }
        }
    }

    func connect(_ s: Server, _ share: String, interactive: Bool) async {
        let k = key(s, share)
        guard !busy.contains(k), !lateMounts.contains(k) else { return }
        busy.insert(k)
        defer { busy.remove(k) }
        if Store.demo {
            let was = mountedShare(s, share) != nil
            await demoConnect(s, share)
            if !interactive && !was && mountedShare(s, share) != nil { record(.restored, s, share) }
            return
        }
        refreshMounted()
        if mountedShare(s, share) != nil {          // déjà monté (peut-être par le Finder, sous un autre nom)
            wanted.insert(Wanted(server: s.id, share: share)); save()
            return
        }
        let user = keychainAccount(for: s)
        log.info("Connexion \(interactive ? "manuelle" : "automatique", privacy: .public) : \(share, privacy: .public) sur \(s.name, privacy: .public)")
        let t0 = Date()
        let rc = await mountShare(host: s.host, user: user, share: share, interactive: interactive, hidden: hideFromDesktop,
                                  late: { [weak self] status in
            Task { @MainActor in self?.lateMountFinished(s, share, status: status, started: t0, interactive: interactive) }
        })
        refreshMounted()
        let secs = String(format: "%.1f", Date().timeIntervalSince(t0))
        if rc == 0 || rc == EEXIST || mountedShare(s, share) != nil {
            log.info("Connecté : \(share, privacy: .public)")
            Journal.write("Connecté (\(interactive ? "manuel" : "auto")) : \(share) sur \(s.name), \(secs) s, chemin \(mountedShare(s, share)?.path ?? "?")")
            wanted.insert(Wanted(server: s.id, share: share))
            save()
            if !interactive { record(.restored, s, share) }
            if !interactive && notifyReconnect {
                Notifier.post(String(localized: "Partage reconnecté"),
                              String(localized: "« \(share) » sur \(s.name) est de nouveau connecté."))
            }
        } else {
            if rc == ETIMEDOUT {
                // macOS travaille encore : on attend son résultat au lieu de relancer (voir mountShare).
                lateMounts.insert(k)
                Journal.write("Toujours en cours après \(secs) s (\(interactive ? "manuel" : "auto")) : \(share) sur \(s.name), on attend la réponse de macOS")
                if interactive { message = String(localized: "« \(share) » : macOS ne répond pas encore. Rebranché attend sa réponse. Si rien ne se passe, redémarre le Mac (le Finder est sans doute bloqué lui aussi).") }
                return
            }
            log.error("Échec \(share, privacy: .public) : code \(rc)")
            Journal.write("Échec (\(interactive ? "manuel" : "auto")) : \(share) sur \(s.name), code \(rc) (\(describeMountError(rc))), \(secs) s")
            if interactive { message = String(localized: "\(share) : \(describeMountError(rc))") }
            else if shouldRecordFailure(history, server: s.id, share: share, now: Date()) { record(.failed, s, share) }
        }
    }

    /// Résultat d'un montage automatique qui avait dépassé le délai.
    private func lateMountFinished(_ s: Server, _ share: String, status: Int32, started: Date, interactive: Bool) {
        lateMounts.remove(key(s, share))
        refreshMounted()
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        if status == 0 || status == EEXIST || mountedShare(s, share) != nil {
            Journal.write("Connecté (\(interactive ? "manuel" : "auto"), en retard) : \(share) sur \(s.name), \(secs) s, chemin \(mountedShare(s, share)?.path ?? "?")")
            if interactive {
                wanted.insert(Wanted(server: s.id, share: share)); save()
                if message?.hasPrefix("« \(share) »") == true { message = nil }
                return
            }
            record(.restored, s, share)
            if notifyReconnect {
                Notifier.post(String(localized: "Partage reconnecté"),
                              String(localized: "« \(share) » sur \(s.name) est de nouveau connecté."))
            }
        } else {
            Journal.write("Échec (\(interactive ? "manuel" : "auto"), en retard) : \(share) sur \(s.name), code \(status) (\(describeMountError(status))), \(secs) s")
            if interactive { message = String(localized: "\(share) : \(describeMountError(status))"); return }
            if shouldRecordFailure(history, server: s.id, share: share, now: Date()) { record(.failed, s, share) }
            reconnectSoon(20)
        }
    }

    func open(_ m: MountedShare) {
        if Store.demo { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: m.path))
    }

    /// Déconnexion volontaire : on retire aussi le partage de la reconnexion automatique.
    func disconnect(_ m: MountedShare) {
        if let s = server(for: m) {
            let k = key(s, m.share)
            wanted = wanted.filter { $0.key != k }
            save()
        }
        if Store.demo { mounted.removeAll { $0 == m }; return }
        let path = m.path
        Task.detached {
            var err: String?
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: path)) }
            catch { err = error.localizedDescription }
            let errMsg = err
            await MainActor.run {
                self.refreshMounted()
                if let e = errMsg {
                    log.error("Déconnexion impossible de \(m.share, privacy: .public) : \(e, privacy: .public)")
                    self.message = String(localized: "Impossible de déconnecter « \(m.share) » : un fichier est peut-être ouvert. (\(e))")
                }
            }
        }
    }

    func forget(_ s: Server, _ share: String) {
        wanted = wanted.filter { $0.key != key(s, share) }
        save()
    }

    func disconnectAll() {
        for m in mounted { disconnect(m) }
    }

    // MARK: Reconnexion automatique

    func reconnectSoon(_ seconds: Double) {
        pendingReconnect?.cancel()
        let w = DispatchWorkItem { [weak self] in Task { @MainActor in self?.reconnectTick() } }
        pendingReconnect = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    func reconnectTick() {
        checkMissedWake()
        guard !asleep else { return }
        refreshMounted()
        checkStaleMounts()
        guard autoReconnect else { return }
        if Store.demo { reconnectWanted(); return }
        Task {
            await updateNetwork()
            reconnectWanted()
        }
    }

    private func reconnectWanted() {
        guard Store.demo || networkAllowed else {
            if !wanted.isEmpty {
                log.info("Réseau non reconnu : pas de reconnexion automatique ici")
                Journal.write("Réseau non reconnu : pas de reconnexion automatique ici")
            }
            return
        }
        for w in wanted where !busy.contains(w.key) && !lateMounts.contains(w.key) {
            guard let s = servers.first(where: { $0.id == w.server }), mountedShare(s, w.share) == nil else { continue }
            busy.insert(w.key)                       // réservé tout de suite : pas de double tentative
            Task {
                let started = Date()
                let ok = Store.demo ? !demoOffline.contains(s.id) : await isReachable(s.host)
                busy.remove(w.key)
                noteReachable(s, ok, started: started)
                if !ok { Journal.write("Reconnexion de \(w.share) : \(s.name) ne répond pas") }
                if ok { await connect(s, w.share, interactive: false) } else { wakeIfNeeded(s) }
            }
        }
    }

    // MARK: Réseau actuel et réveil des serveurs (Wake-on-LAN)

    func updateNetwork() async {
        guard !Store.demo else { return }
        let n = await Task.detached { detectCurrentNetwork() }.value
        if n != network {
            log.info("Réseau : routeur \(n.routerIP ?? "?", privacy: .public) \(n.routerMAC ?? "?", privacy: .public), VPN \(n.vpnActive ? "oui" : "non", privacy: .public)")
            network = n
            Journal.write("Réseau changé (VPN : \(n.vpnActive ? "oui" : "non"), réseau connu : \(networkAllowed ? "oui" : "non"))")
        }
    }

    /// Ajoute le réseau actuel aux réseaux connus.
    func addCurrentNetwork() {
        guard let m = network.routerMAC, !currentNetworkKnown else { return }
        let name = String(localized: "Réseau du routeur \(network.routerIP ?? m)")
        knownNetworks.append(NetworkPlace(routerMAC: m, name: name))
        save()
        reconnectSoon(1)
    }

    func removeNetwork(_ n: NetworkPlace) {
        knownNetworks.removeAll { $0.id == n.id }
        save()
    }

    private func onlyKnownChanged() {
        // Première activation : le réseau actuel devient le réseau « maison ».
        if onlyKnownNetworks && knownNetworks.isEmpty { addCurrentNetwork() }
        reconnectSoon(1)
    }

    func setWake(_ s: Server, _ on: Bool) {
        guard let i = servers.firstIndex(where: { $0.id == s.id }) else { return }
        servers[i].wake = on
        save()
    }

    /// Réveil automatique : au plus une fois toutes les 2 minutes par serveur.
    private func wakeIfNeeded(_ s: Server) {
        guard !Store.demo, s.wake == true, s.mac != nil else { return }
        if let last = wokeAt[s.id], Date().timeIntervalSince(last) < 120 { return }
        wake(s)
    }

    /// Envoie le signal de réveil, puis réessaie de se connecter un peu plus tard.
    func wake(_ s: Server) {
        guard !Store.demo, let mac = s.mac else { return }
        wokeAt[s.id] = Date()
        record(.wake, s, nil)
        Task.detached {
            let ok = sendWakeOnLAN(mac: mac)
            log.notice("Réveil de \(s.name, privacy: .public) (\(mac, privacy: .public)) : \(ok ? "signal envoyé" : "échec", privacy: .public)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshShares(s)
                self?.reconnectTick()
            }
        }
    }

    /// Un partage monté dont le serveur ne répond plus depuis 2 vérifications (≈ 2 min) est démonté de force,
    /// pour que le Finder ne fige pas. Il sera remonté tout seul quand le serveur reviendra.
    /// On ne touche qu'aux partages que Rebranché gère (reconnexion automatique).
    private func checkStaleMounts() {
        if Store.demo { return }
        let ours = mounted.compactMap { m -> (MountedShare, Server)? in
            guard let s = server(for: m), isWanted(s, m.share) else { return nil }
            return (m, s)
        }
        let byServer = Dictionary(grouping: ours, by: { $0.1.id })
        for (sid, items) in byServer {
            guard let s = items.first?.1, checkingStale.insert(sid).inserted else { continue }
            Task {
                defer { checkingStale.remove(sid) }          // une seule vérification à la fois par serveur
                let started = Date()
                let up = await isReachable(s.host, timeout: 4)
                noteReachable(s, up, started: started)
                if up {
                    staleMisses.answered(sid)
                    return
                }
                guard staleChecks > 0, !asleep else { return }
                guard staleMisses.missed(sid, started: started) >= staleChecks else { return }
                staleMisses.answered(sid)
                for (m, _) in items {
                    let path = m.path
                    expectedGone.insert(path)
                    record(.silent, s, m.share)
                    let ok = await Task.detached { forceUnmount(path) }.value
                    log.notice("Serveur \(s.name, privacy: .public) muet : démontage de \(m.share, privacy: .public) → \(ok ? "OK" : "échec", privacy: .public)")
                    Journal.write("Serveur \(s.name) muet : démontage de \(m.share) → \(ok ? "OK" : "échec")")
                }
                refreshMounted()
            }
        }
    }

    private func hideChanged() {
        guard !mounted.isEmpty else { return }
        message = hideFromDesktop
            ? String(localized: "Les partages seront masqués aux prochaines connexions (déconnecte puis reconnecte pour l'appliquer maintenant).")
            : String(localized: "Les partages seront visibles aux prochaines connexions.")
    }

    // MARK: Ouverture à la connexion

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = String(localized: "Ouverture automatique : \(error.localizedDescription)")
        }
        objectWillChange.send()
    }

    var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    /// Oublie tous les serveurs et partages enregistrés (ne déconnecte rien).
    // MARK: Groupes de partages

    /// Crée un groupe avec les partages cochés (ou, à défaut, ceux qui sont connectés).
    @discardableResult
    func createGroup(named name: String) -> ShareGroup? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return nil }
        var members: [Wanted] = []
        for srv in servers {
            for sh in shares[srv.id] ?? [] where selected.contains(key(srv, sh)) {
                members.append(Wanted(server: srv.id, share: sh))
            }
        }
        if members.isEmpty {
            members = mounted.compactMap { m in server(for: m).map { Wanted(server: $0.id, share: m.share) } }
        }
        members = uniqueMembers(members)
        guard !members.isEmpty else { return nil }
        let g = ShareGroup(name: n, members: members)
        groups.removeAll { $0.name.lowercased() == n.lowercased() }
        groups.append(g)
        selected.removeAll()
        save()
        return g
    }

    func renameGroup(_ g: ShareGroup, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, let i = groups.firstIndex(where: { $0.id == g.id }) else { return }
        groups[i].name = n
        save()
    }

    func deleteGroup(_ g: ShareGroup) {
        groups.removeAll { $0.id == g.id }
        save()
    }

    /// Combien de partages du groupe sont connectés.
    func connectedCount(_ g: ShareGroup) -> Int {
        g.members.filter { w in servers.first { $0.id == w.server }.flatMap { mountedShare($0, w.share) } != nil }.count
    }

    func connectGroup(_ g: ShareGroup) {
        message = nil
        Task {
            for w in g.members {
                guard let srv = servers.first(where: { $0.id == w.server }), mountedShare(srv, w.share) == nil else { continue }
                await connect(srv, w.share, interactive: true)
            }
        }
    }

    func disconnectGroup(_ g: ShareGroup) {
        for w in g.members {
            guard let srv = servers.first(where: { $0.id == w.server }), let m = mountedShare(srv, w.share) else { continue }
            disconnect(m)
        }
    }

    /// Reconnecte tout ce qui doit l'être, sans attendre la prochaine vérification.
    func connectAllWanted() {
        Task {
            for w in wanted {
                guard let srv = servers.first(where: { $0.id == w.server }), mountedShare(srv, w.share) == nil else { continue }
                await connect(srv, w.share, interactive: true)
            }
        }
    }

    // MARK: Export et import des réglages

    private static let exportedKeys = ["hide", "auto", "interval", "staleChecks", "notifyOff", "notifyOn",
                                       "onlyKnown", "allowVPN", "hotkey"]

    func makeExport() -> SettingsExport {
        var prefs: [String: String] = [:]
        for k in Store.exportedKeys {
            if let v = defaults.object(forKey: k) { prefs[k] = "\(v)" }
        }
        return SettingsExport(servers: servers.sorted { $0.name < $1.name },
                              wanted: wanted.sorted { $0.key < $1.key },
                              groups: groups, networks: knownNetworks, preferences: prefs)
    }

    /// Ajoute les réglages importés à ceux du Mac (rien n'est effacé).
    func applyImport(_ x: SettingsExport) {
        servers = mergeServers(servers, x.servers)
        wanted.formUnion(x.wanted)
        for g in x.groups where !groups.contains(where: { $0.id == g.id || $0.name.lowercased() == g.name.lowercased() }) {
            groups.append(g)
        }
        for n in x.networks where !knownNetworks.contains(where: { $0.id == n.id }) { knownNetworks.append(n) }
        let p = x.preferences
        func bool(_ k: String) -> Bool? { p[k].map { $0 == "1" || $0.lowercased() == "true" } }
        if let v = bool("hide") { hideFromDesktop = v }
        if let v = bool("auto") { autoReconnect = v }
        if let v = p["interval"].flatMap(Int.init) { checkInterval = v }
        if let v = p["staleChecks"].flatMap(Int.init) { staleChecks = v }
        if let v = bool("notifyOff") { notifyDisconnect = v }
        if let v = bool("notifyOn") { notifyReconnect = v }
        if let v = bool("allowVPN") { allowVPN = v }
        if let v = bool("onlyKnown") { onlyKnownNetworks = v }
        if let v = p["hotkey"], HotKeyChoice.all.contains(where: { $0.id == v }) { hotKey = v }
        save()
        for s in servers where listState[s.id] == nil { refreshShares(s) }
        reconnectSoon(2)
        log.notice("Réglages importés : \(x.servers.count) serveur(s), \(x.groups.count) groupe(s)")
    }

    // MARK: Historique et santé

    func record(_ kind: HistoryEvent.Kind, _ s: Server, _ share: String?) {
        history = appendEvent(HistoryEvent(kind: kind, server: s.id, serverName: s.name, share: share), to: history)
        saveHistory()
    }

    func saveHistory() {
        guard !Store.demo else { return }
        defaults.set(try? JSONEncoder().encode(history), forKey: "history")
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    /// Note si le serveur répond ; un changement est ajouté à l'historique
    /// (seulement pour les serveurs dont on garde des partages connectés).
    /// Un serveur n'est déclaré muet qu'après 2 vérifications ratées de suite
    /// (la première vérification après le démarrage ou le réveil du Mac échoue parfois pour rien).
    func noteReachable(_ s: Server, _ ok: Bool, started: Date = Date()) {
        if ok { healthMisses.answered(s.id) } else if !Store.demo {
            guard healthMisses.missed(s.id, started: started) >= 2 else { return }
        }
        let before = reachable[s.id]
        guard before != ok else { return }
        reachable[s.id] = ok
        guard before != nil, wanted.contains(where: { $0.server == s.id }) else { return }
        record(ok ? .serverUp : .serverDown, s, nil)
    }

    func health(_ s: Server) -> Health {
        let w = wanted.filter { $0.server == s.id }
        let mountedCount = w.filter { mountedShare(s, $0.share) != nil }.count
        return serverHealth(reachable: reachable[s.id], wanted: w.count, mountedWanted: mountedCount,
                            recentDrops: dropCount(history, server: s.id, since: Date().addingTimeInterval(-86_400)))
    }

    func drops(_ s: Server, days: Int) -> Int {
        dropCount(history, server: s.id, since: Date().addingTimeInterval(-Double(days) * 86_400))
    }

    func resetAll() {
        servers = []; wanted = []; shares = [:]; listState = [:]; aliases = [:]; selected = []; collapsed = []
        save()
        if !Store.demo { discovery.restart() }
        log.notice("Réinitialisation : serveurs et partages oubliés")
    }
}
