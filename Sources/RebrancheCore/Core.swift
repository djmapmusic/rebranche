// RebrancheCore — logique pure, sans interface, couverte par les tests.
// Tout ce qui lit du texte venant du système (smbutil, table des montages)
// ou fabrique des adresses smb:// vit ici.

import Foundation

// MARK: - Noms d'hôtes

/// Normalise un nom d'hôte pour comparer « NAS.local. », « nas », « NAS._smb._tcp.local », « [fe80::1] ».
public func normHost(_ h: String) -> String {
    var s = h.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("[") && s.hasSuffix("]") { s = String(s.dropFirst().dropLast()) }
    while s.hasSuffix(".") { s.removeLast() }
    if s.hasSuffix("._smb._tcp.local") { s = String(s.dropLast("._smb._tcp.local".count)) }
    if s.hasSuffix(".local") { s = String(s.dropLast(".local".count)) }
    return s
}

/// Nettoie ce que l'utilisateur tape : « smb://moi@nas.local/Films » → « nas.local ».
public func cleanHost(_ h: String) -> String {
    var s = h.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.lowercased().hasPrefix("smb://") { s = String(s.dropFirst(6)) }
    while s.hasPrefix("/") { s.removeFirst() }
    if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
    if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
    if s.hasPrefix("[") && s.hasSuffix("]") { s = String(s.dropFirst().dropLast()) }
    while s.hasSuffix(".") { s.removeLast() }
    return s
}

public func isIPv6(_ host: String) -> Bool { host.contains(":") }

/// Hôte tel qu'il doit apparaître dans une adresse : IPv6 entre crochets.
public func urlHost(_ host: String) -> String {
    isIPv6(host) && !host.hasPrefix("[") ? "[\(host)]" : host
}

// MARK: - Modèles

public struct Server: Codable, Identifiable, Hashable, Sendable {
    public var name: String      // nom affiché
    public var host: String      // nom d'hôte ou IP utilisé pour se connecter
    public var manual: Bool      // ajouté à la main (sinon découvert par Bonjour)
    public var mac: String?      // adresse matérielle (pour le réveil Wake-on-LAN), apprise toute seule
    public var wake: Bool?       // réveiller ce serveur au besoin (Wake-on-LAN)
    public var id: String { normHost(host) }
    public init(name: String, host: String, manual: Bool, mac: String? = nil, wake: Bool? = nil) {
        self.name = name; self.host = host; self.manual = manual; self.mac = mac; self.wake = wake
    }
}

public struct Wanted: Codable, Hashable, Sendable {
    public var server: String    // Server.id
    public var share: String
    public var key: String { shareKey(server, share) }
    public init(server: String, share: String) { self.server = server; self.share = share }
}

public func shareKey(_ serverID: String, _ share: String) -> String {
    serverID + "/" + share.lowercased()
}

public struct MountedShare: Identifiable, Hashable, Sendable {
    public var host: String
    public var share: String
    public var path: String
    public var id: String { path }
    public init(host: String, share: String, path: String) {
        self.host = host; self.share = share; self.path = path
    }
}

// MARK: - Table des montages

/// Lit la source d'un montage smbfs : « //DOMAINE;moi@nas/Time%20Machine » → (« nas », « Time Machine »).
/// Montage fait par macOS pour ses propres besoins, dans un dossier caché
/// (ex. Time Machine : /Volumes/.timemachine/serveur/…). Rebranché l'ignore :
/// ce n'est pas le partage de l'utilisateur, et il apparaît et disparaît à chaque sauvegarde.
public func isSystemMount(path: String) -> Bool {
    path.split(separator: "/").contains { $0.hasPrefix(".") }
}

public func parseMountSource(_ from: String) -> (host: String, share: String)? {
    var s = from
    guard s.hasPrefix("//") else { return nil }
    s.removeFirst(2)
    guard let slash = s.firstIndex(of: "/") else { return nil }
    var hostPart = String(s[..<slash])
    var sharePart = String(s[s.index(after: slash)...])
    while sharePart.hasSuffix("/") { sharePart.removeLast() }
    if let at = hostPart.lastIndex(of: "@") { hostPart = String(hostPart[hostPart.index(after: at)...]) }
    if let colon = hostPart.lastIndex(of: ":"), !hostPart.hasPrefix("["),
       hostPart.filter({ $0 == ":" }).count == 1 {
        hostPart = String(hostPart[..<colon])            // nas:445 → nas
    }
    hostPart = cleanHost(hostPart)
    let share = sharePart.removingPercentEncoding ?? sharePart
    guard !hostPart.isEmpty, !share.isEmpty else { return nil }
    return (hostPart, share)
}

// MARK: - Adresses smb://

/// Construit smb://utilisateur@hôte/Partage, avec tous les caractères spéciaux encodés (#, ?, %, espaces, accents).
public func makeShareURL(host: String, user: String?, share: String) -> URL? {
    var allowedPath = CharacterSet.urlPathAllowed
    allowedPath.remove(charactersIn: "/?#%;")
    var allowedUser = CharacterSet.urlUserAllowed
    allowedUser.remove(charactersIn: "@:/?#%;")
    guard let encShare = share.addingPercentEncoding(withAllowedCharacters: allowedPath) else { return nil }
    var userPart = ""
    if let u = user, !u.isEmpty, let enc = u.addingPercentEncoding(withAllowedCharacters: allowedUser) {
        userPart = enc + "@"
    }
    return URL(string: "smb://\(userPart)\(urlHost(host))/\(encShare)")
}

/// Cible pour « smbutil view » : //utilisateur@hôte
public func smbutilTarget(host: String, user: String?) -> String {
    var allowedUser = CharacterSet.urlUserAllowed
    allowedUser.remove(charactersIn: "@:/?#%;")
    var t = urlHost(host)
    if let u = user, !u.isEmpty {
        t = (u.addingPercentEncoding(withAllowedCharacters: allowedUser) ?? u) + "@" + t
    }
    return "//" + t
}

// MARK: - Sortie de smbutil view

/// Extrait les partages « Disk » visibles (sans les partages cachés en $) de la sortie de `smbutil view`.
/// smbutil aligne les colonnes en octets : on lit donc la position de « Type » dans l'en-tête,
/// en octets, pour que les noms accentués ne décalent rien.
public func parseShareList(_ output: String) -> [String] {
    let lines = output.components(separatedBy: "\n")
    var typeCol: Int?
    var started = false
    var names: [String] = []
    let types: Set<String> = ["Disk", "Pipe", "Printer", "Device"]

    for line in lines {
        let bytes = Array(line.utf8)
        if !started {
            if line.hasPrefix("Share"), let r = line.range(of: "Type") {
                typeCol = line[..<r.lowerBound].utf8.count
            }
            if line.hasPrefix("---") { started = true }
            continue
        }
        if line.trimmingCharacters(in: .whitespaces).isEmpty { break }

        var name: String?, type: String?
        if let col = typeCol, bytes.count > col, bytes[col - 1] == UInt8(ascii: " ") {
            let rest = String(decoding: bytes[col...], as: UTF8.self)
            let t = rest.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
            if types.contains(t) {
                name = String(decoding: bytes[..<col], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                type = t
            }
        }
        if name == nil {   // nom plus long que la colonne : « Nom très long Disk Commentaire »
            let parts = line.components(separatedBy: " ").filter { !$0.isEmpty }
            if let i = parts.firstIndex(where: { types.contains($0) }), i > 0 {
                name = parts[..<i].joined(separator: " ")
                type = parts[i]
            }
        }
        if type == "Disk", let n = name, !n.isEmpty, !n.hasSuffix("$") { names.append(n) }
    }
    return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
}

public enum ListFailure: Equatable, Sendable {
    case needsLogin, unreachable
    case other(String)
}

/// Classe un échec de `smbutil view` à partir de son message.
public func classifySmbutilFailure(_ output: String) -> ListFailure {
    let low = output.lowercased()
    if ["authentication", "denied", "rejected", "password", "logon failure"].contains(where: low.contains) {
        return .needsLogin
    }
    if ["connection failed", "host is down", "timed out", "unreachable", "no route",
        "could not resolve", "nodename nor servname"].contains(where: low.contains) {
        return .unreachable
    }
    let last = output.split(separator: "\n").last.map(String.init)?
        .trimmingCharacters(in: .whitespaces) ?? ""
    return .other(last.isEmpty ? "Erreur inconnue" : last)
}


// MARK: - Réseau local : adresses matérielles, Wake-on-LAN, réseaux connus

/// « 0:11:32:a:bb:cc », « 00-11-32-0A-BB-CC » → 6 octets. nil si ce n'est pas une adresse valide.
public func parseMAC(_ s: String) -> [UInt8]? {
    let parts = s.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == ":" || $0 == "-" })
    guard parts.count == 6 else { return nil }
    var out: [UInt8] = []
    for p in parts {
        guard (1...2).contains(p.count), let b = UInt8(p, radix: 16) else { return nil }
        out.append(b)
    }
    if out.allSatisfy({ $0 == 0 }) || out.allSatisfy({ $0 == 0xFF }) { return nil }
    return out
}

/// 6 octets → « 00:11:32:0a:bb:cc ».
public func formatMAC(_ b: [UInt8]) -> String {
    b.map { String(format: "%02x", $0) }.joined(separator: ":")
}

/// Adresse normalisée (« 00:11:32:0a:bb:cc »), ou nil.
public func normalizeMAC(_ s: String) -> String? { parseMAC(s).map(formatMAC) }

/// Paquet magique Wake-on-LAN : 6 × 0xFF puis l'adresse matérielle répétée 16 fois (102 octets).
public func magicPacket(mac: [UInt8]) -> [UInt8] {
    precondition(mac.count == 6)
    return [UInt8](repeating: 0xFF, count: 6) + Array([[UInt8]](repeating: mac, count: 16).joined())
}

/// Sortie de « arp -n 192.168.1.20 » → adresse matérielle normalisée (nil si inconnue ou incomplète).
public func parseArpOutput(_ out: String) -> String? {
    for line in out.split(separator: "\n") {
        guard let at = line.range(of: " at ") else { continue }
        let rest = line[at.upperBound...]
        let token = rest.split(separator: " ").first.map(String.init) ?? ""
        if let m = normalizeMAC(token) { return m }
    }
    return nil
}

/// Sortie de « route -n get default » → adresse IP de la passerelle (le routeur).
public func parseDefaultGateway(_ out: String) -> String? {
    for line in out.split(separator: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("gateway:") {
            let v = t.dropFirst("gateway:".count).trimmingCharacters(in: .whitespaces)
            return v.isEmpty ? nil : v
        }
    }
    return nil
}

/// Un réseau connu, reconnu par l'adresse matérielle de son routeur (aucune permission requise,
/// fonctionne en Wi-Fi comme par câble).
public struct NetworkPlace: Codable, Hashable, Identifiable, Sendable {
    public var routerMAC: String
    public var name: String
    public var id: String { routerMAC }
    public init(routerMAC: String, name: String) { self.routerMAC = routerMAC; self.name = name }
}

/// La reconnexion automatique est-elle permise sur le réseau actuel ?
public func reconnectAllowed(onlyKnown: Bool, known: [NetworkPlace], currentRouterMAC: String?,
                             vpnActive: Bool, allowVPN: Bool) -> Bool {
    guard onlyKnown else { return true }
    if vpnActive && allowVPN { return true }
    guard let cur = currentRouterMAC else { return false }
    return known.contains { $0.routerMAC == cur }
}

// MARK: - Historique et santé des serveurs

/// Un événement de l'historique (gardé sur le Mac seulement).
public struct HistoryEvent: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case lost          // un partage géré a disparu sans qu'on le demande
        case restored      // reconnecté automatiquement
        case silent        // démonté parce que le serveur ne répondait plus
        case serverDown    // le serveur ne répond plus
        case serverUp      // le serveur répond de nouveau
        case wake          // signal de réveil envoyé
        case failed        // reconnexion ratée alors que le serveur répond (au plus une fois l'heure par partage)
    }
    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var server: String        // Server.id
    public var serverName: String
    public var share: String?
    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind, server: String, serverName: String, share: String? = nil) {
        self.id = id; self.date = date; self.kind = kind
        self.server = server; self.serverName = serverName; self.share = share
    }
}

/// Ajoute un événement en tête (le plus récent d'abord) et garde au plus `limit` événements.
public func appendEvent(_ e: HistoryEvent, to list: [HistoryEvent], limit: Int = 300) -> [HistoryEvent] {
    Array(([e] + list).prefix(limit))
}

/// Voyant de santé d'un serveur.
public enum Health: String, Sendable {
    case good       // vert : il répond et tous ses partages voulus sont connectés
    case unstable   // orange : il répond, mais un partage manque ou il a décroché souvent récemment
    case down       // rouge : il ne répond pas
    case unknown    // gris : pas encore vérifié, ou rien à surveiller
}

/// Nombre de pertes de connexion d'un serveur depuis `since`. Une même panne (plusieurs partages perdus
/// et le serveur muet, à quelques minutes d'intervalle) ne compte qu'une fois.
public func dropCount(_ events: [HistoryEvent], server: String, since: Date, window: TimeInterval = 300) -> Int {
    let dates = events.filter { $0.server == server && $0.date >= since && ($0.kind == .lost || $0.kind == .serverDown) }
        .map(\.date).sorted()
    var n = 0
    var last: Date?
    for d in dates {
        if last == nil || d.timeIntervalSince(last!) > window { n += 1 }
        last = d
    }
    return n
}

/// Calcule le voyant d'un serveur.
/// - reachable : dernier résultat connu (nil = pas encore vérifié)
/// - wanted / mountedWanted : partages à garder connectés, et combien le sont
/// - recentDrops : pertes de connexion des dernières 24 h
public func serverHealth(reachable: Bool?, wanted: Int, mountedWanted: Int, recentDrops: Int) -> Health {
    guard let r = reachable else { return wanted > 0 && mountedWanted == wanted ? .good : .unknown }
    if !r { return .down }
    if mountedWanted < wanted || recentDrops >= 3 { return .unstable }
    return .good
}

// MARK: - Groupes de partages

/// Un groupe de partages qu'on connecte ou déconnecte d'un coup (ex. « Studio » : Projets + Musique).
public struct ShareGroup: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var members: [Wanted]
    public init(id: UUID = UUID(), name: String, members: [Wanted]) {
        self.id = id; self.name = name; self.members = members
    }
}

/// Retrouve un groupe par son nom (sans tenir compte des majuscules ni des espaces autour).
public func findGroup(_ name: String, in groups: [ShareGroup]) -> ShareGroup? {
    let n = name.trimmingCharacters(in: .whitespaces).lowercased()
    return groups.first { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == n }
}

/// Membres uniques, dans l'ordre (un même partage n'apparaît qu'une fois).
public func uniqueMembers(_ m: [Wanted]) -> [Wanted] {
    var seen = Set<String>()
    return m.filter { seen.insert($0.key).inserted }
}

// MARK: - Export et import des réglages

/// Fichier d'export : serveurs, partages à garder connectés, groupes, réseaux et préférences.
/// Aucun mot de passe : ils restent dans le trousseau de macOS.
public struct SettingsExport: Codable, Sendable {
    public static let currentFormat = 1
    public var format: Int
    public var app: String
    public var exportedAt: Date
    public var servers: [Server]
    public var wanted: [Wanted]
    public var groups: [ShareGroup]
    public var networks: [NetworkPlace]
    public var preferences: [String: String]

    public init(servers: [Server], wanted: [Wanted], groups: [ShareGroup], networks: [NetworkPlace],
                preferences: [String: String], exportedAt: Date = Date()) {
        format = Self.currentFormat; app = "Rebranche"; self.exportedAt = exportedAt
        self.servers = servers; self.wanted = wanted; self.groups = groups
        self.networks = networks; self.preferences = preferences
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(self)
    }

    public enum ImportError: Error, Equatable { case notRebranche, newerFormat(Int) }

    public static func decode(_ data: Data) throws -> SettingsExport {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let x = try d.decode(SettingsExport.self, from: data)
        guard x.app == "Rebranche" else { throw ImportError.notRebranche }
        guard x.format <= currentFormat else { throw ImportError.newerFormat(x.format) }
        return x
    }
}

/// Fusionne des serveurs importés avec ceux déjà connus (même Server.id : on garde l'existant,
/// en complétant l'adresse matérielle et le réveil s'ils manquaient).
public func mergeServers(_ current: [Server], _ incoming: [Server]) -> [Server] {
    var out = current
    for s in incoming {
        if let i = out.firstIndex(where: { $0.id == s.id }) {
            if out[i].mac == nil { out[i].mac = s.mac }
            if out[i].wake == nil { out[i].wake = s.wake }
        } else {
            out.append(s)
        }
    }
    return out
}

// MARK: - Serveur muet : compter les vérifications ratées sans se tromper

/// Compte les vérifications ratées de suite. Une vérification ratée ne compte pas si :
/// - elle a commencé avant le réveil du Mac, ou juste après (le réseau n'est pas encore revenu) ;
/// - une autre vient tout juste d'être comptée (plusieurs vérifications lancées en même temps).
public struct SilenceTracker: Sendable {
    public var grace: TimeInterval       // délai après le réveil
    public var spacing: TimeInterval     // écart minimal entre deux échecs comptés
    private var wokeAt: Date?
    private var misses: [String: (count: Int, last: Date)] = [:]

    public init(grace: TimeInterval = 45, spacing: TimeInterval = 20) {
        self.grace = grace; self.spacing = spacing
    }

    /// Le Mac vient de se réveiller : on repart de zéro.
    public mutating func macWoke(at now: Date) { wokeAt = now; misses = [:] }

    /// Le serveur a répondu.
    public mutating func answered(_ server: String) { misses[server] = nil }

    /// Le serveur n'a pas répondu à une vérification commencée à `started`. Renvoie le nombre d'échecs de suite.
    public mutating func missed(_ server: String, started: Date) -> Int {
        let cur = misses[server]
        if let w = wokeAt, started < w.addingTimeInterval(grace) { return cur?.count ?? 0 }
        if let c = cur, started.timeIntervalSince(c.last) < spacing { return c.count }
        let n = (cur?.count ?? 0) + 1
        misses[server] = (n, started)
        return n
    }
}


// MARK: - Veille du Mac

/// Suit la mise en veille. macOS annonce « va dormir », mais n'envoie pas toujours « réveillé » :
/// si la veille est annulée au dernier moment, l'annonce du réveil ne vient jamais.
/// On se fie donc aussi au temps « éveillé » (qui ne compte pas pendant la vraie veille) :
/// après `hold` secondes éveillées depuis l'annonce, le Mac est forcément réveillé.
public struct SleepState: Sendable {
    public var hold: TimeInterval
    private var since: TimeInterval?     // temps éveillé (ProcessInfo.systemUptime) à l'annonce de la veille

    public init(hold: TimeInterval = 30) { self.hold = hold }

    public mutating func willSleep(uptime: TimeInterval) { since = uptime }
    public mutating func didWake() { since = nil }

    /// Le Mac est-il en train de s'endormir (ou vient-il tout juste de se réveiller) ?
    public func isAsleep(uptime: TimeInterval) -> Bool {
        guard let s = since else { return false }
        return uptime - s < hold
    }

    /// Vrai une seule fois quand l'annonce du réveil a manqué : il faut alors faire comme au réveil.
    public mutating func missedWake(uptime: TimeInterval) -> Bool {
        guard let s = since, uptime - s >= hold else { return false }
        since = nil
        return true
    }
}

/// Faut-il ajouter « reconnexion ratée » à l'historique ? Au plus une fois par `window` secondes et par partage.
public func shouldRecordFailure(_ events: [HistoryEvent], server: String, share: String, now: Date,
                                window: TimeInterval = 3600) -> Bool {
    !events.contains { $0.kind == .failed && $0.server == server && $0.share == share
        && now.timeIntervalSince($0.date) < window }
}
