// Rebranché — réseau local : adresse matérielle des serveurs, réseau actuel (routeur), VPN, réveil Wake-on-LAN.
// Aucune permission spéciale : on lit la table ARP et la route par défaut, comme le ferait « arp » et « route ».

import Foundation
import Darwin
import RebrancheCore

/// Lance un petit outil système et renvoie sa sortie (vide en cas d'échec).
private func run(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

/// Adresse matérielle d'un appareil du réseau local (d'après la table ARP), ou nil.
/// La table est lue directement dans l'app (sysctl) : macOS la cache aux outils lancés par une app,
/// mais la montre à l'app elle-même quand elle a l'accès au réseau local.
func hardwareAddress(ofIPv4 ip: String) -> String? {
    var target = in_addr()
    guard inet_pton(AF_INET, ip, &target) == 1 else { return nil }
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO]
    var len = 0
    guard sysctl(&mib, u_int(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return nil }
    var buf = [UInt8](repeating: 0, count: len)
    guard sysctl(&mib, u_int(mib.count), &buf, &len, nil, 0) == 0 else { return nil }
    let hdr = MemoryLayout<rt_msghdr>.size
    var off = 0
    while off + hdr <= len {
        let msglen = Int(buf[off]) | Int(buf[off + 1]) << 8          // rtm_msglen (petit-boutiste)
        guard msglen > 0, off + msglen <= len else { break }
        defer { off += msglen }
        // 1er sockaddr : l'adresse IPv4 (sockaddr_inarp : longueur, famille, port, adresse)
        let sa = off + hdr
        guard sa + 8 <= off + msglen, buf[sa + 1] == UInt8(AF_INET) else { continue }
        let addr = UInt32(buf[sa + 4]) | UInt32(buf[sa + 5]) << 8 | UInt32(buf[sa + 6]) << 16 | UInt32(buf[sa + 7]) << 24
        guard addr == target.s_addr else { continue }
        // 2e sockaddr (aligné sur 4 octets) : sockaddr_dl avec l'adresse matérielle
        let l1 = max(Int(buf[sa]), 4)
        let dl = sa + ((l1 + 3) & ~3)
        guard dl + 8 <= off + msglen, buf[dl + 1] == UInt8(AF_LINK) else { continue }
        let nlen = Int(buf[dl + 5]), alen = Int(buf[dl + 6])
        let start = dl + 8 + nlen
        guard alen == 6, start + 6 <= off + msglen else { continue }
        return normalizeMAC(formatMAC(Array(buf[start..<start + 6])))
    }
    return nil
}

/// Adresse matérielle d'un serveur : on cherche parmi ses adresses IPv4.
func hardwareAddress(ofServer host: String) -> String? {
    for ip in resolveAddresses(host) where !isIPv6(ip) {
        if let m = hardwareAddress(ofIPv4: ip) { return m }
    }
    return nil
}

/// Le réseau où se trouve le Mac en ce moment, reconnu par son routeur.
struct CurrentNetwork: Equatable, Sendable {
    var routerIP: String?
    var routerMAC: String?
    var vpnActive: Bool
}

func detectCurrentNetwork() -> CurrentNetwork {
    let gw = parseDefaultGateway(run("/sbin/route", ["-n", "get", "default"]))
    let mac = gw.flatMap { isIPv6($0) ? nil : hardwareAddress(ofIPv4: $0) }
    return CurrentNetwork(routerIP: gw, routerMAC: mac, vpnActive: vpnInterfaceActive())
}

/// Un VPN est-il actif ? (interface utun/ipsec/ppp en marche avec une adresse IPv4.
/// Les interfaces système d'Apple, comme iCloud, n'ont qu'une adresse IPv6.)
func vpnInterfaceActive() -> Bool {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return false }
    defer { freeifaddrs(first) }
    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let ifa = p {
        defer { p = ifa.pointee.ifa_next }
        let name = String(cString: ifa.pointee.ifa_name)
        guard ["utun", "ipsec", "ppp"].contains(where: { name.hasPrefix($0) }),
              ifa.pointee.ifa_flags & UInt32(IFF_UP) != 0,
              let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
        return true
    }
    return false
}

/// Adresses de diffusion des réseaux locaux du Mac (ex. 192.168.1.255), plus 255.255.255.255.
private func broadcastAddresses() -> [in_addr] {
    var out: [in_addr] = [in_addr(s_addr: INADDR_BROADCAST)]
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return out }
    defer { freeifaddrs(first) }
    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let ifa = p {
        defer { p = ifa.pointee.ifa_next }
        let flags = ifa.pointee.ifa_flags
        guard flags & UInt32(IFF_BROADCAST) != 0, flags & UInt32(IFF_UP) != 0,
              let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET),
              let b = ifa.pointee.ifa_dstaddr else { continue }
        let sin = b.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        if !out.contains(where: { $0.s_addr == sin.sin_addr.s_addr }) { out.append(sin.sin_addr) }
    }
    return out
}

/// Envoie le « paquet magique » Wake-on-LAN (ports 9 et 7, sur tous les réseaux locaux).
/// Renvoie vrai si au moins un envoi a réussi.
@discardableResult
func sendWakeOnLAN(mac: String) -> Bool {
    guard let bytes = parseMAC(mac) else { return false }
    let packet = magicPacket(mac: bytes)
    let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))
    var sent = false
    for dest in broadcastAddresses() {
        for port: UInt16 in [9, 7] {
            var sa = sockaddr_in()
            sa.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            sa.sin_family = sa_family_t(AF_INET)
            sa.sin_port = port.bigEndian
            sa.sin_addr = dest
            let n = packet.withUnsafeBytes { buf in
                withUnsafePointer(to: &sa) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if n == packet.count { sent = true }
        }
    }
    return sent
}
