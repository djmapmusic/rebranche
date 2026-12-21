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
    public var id: String { normHost(host) }
    public init(name: String, host: String, manual: Bool) {
        self.name = name; self.host = host; self.manual = manual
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
