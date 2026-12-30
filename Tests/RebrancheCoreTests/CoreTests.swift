import XCTest
@testable import RebrancheCore

final class HostTests: XCTestCase {
    func testNormHostVariants() {
        for h in ["NAS", "nas.local", "NAS.local.", "nas._smb._tcp.local", "NAS._smb._tcp.local."] {
            XCTAssertEqual(normHost(h), "nas", h)
        }
        XCTAssertEqual(normHost("192.168.1.20"), "192.168.1.20")
        XCTAssertEqual(normHost("[FE80::1]"), "fe80::1")
    }

    func testCleanHost() {
        XCTAssertEqual(cleanHost("  smb://moi@nas.local/Films "), "nas.local")
        XCTAssertEqual(cleanHost("//nas/"), "nas")
        XCTAssertEqual(cleanHost("192.168.1.20"), "192.168.1.20")
        XCTAssertEqual(cleanHost("smb://[fe80::1]/x"), "fe80::1")
        XCTAssertEqual(cleanHost("nas.local."), "nas.local")
    }

    func testUrlHost() {
        XCTAssertEqual(urlHost("nas.local"), "nas.local")
        XCTAssertEqual(urlHost("fe80::1"), "[fe80::1]")
        XCTAssertEqual(urlHost("[fe80::1]"), "[fe80::1]")
    }
}

final class MountSourceTests: XCTestCase {
    func testSimple() {
        let r = parseMountSource("//moi@nas/Time%20Machine")
        XCTAssertEqual(r?.host, "nas"); XCTAssertEqual(r?.share, "Time Machine")
    }
    func testDomainUserAndPort() {
        let r = parseMountSource("//WORKGROUP;moi@nas.local:445/Films/")
        XCTAssertEqual(r?.host, "nas.local"); XCTAssertEqual(r?.share, "Films")
    }
    func testNoUserAndIP() {
        let r = parseMountSource("//192.168.1.20/Musique%20%C3%A9t%C3%A9")
        XCTAssertEqual(r?.host, "192.168.1.20"); XCTAssertEqual(r?.share, "Musique été")
    }
    func testSpecialChars() {
        XCTAssertEqual(parseMountSource("//nas/Films%20%231")?.share, "Films #1")
        XCTAssertEqual(parseMountSource("//nas/50%25")?.share, "50%")
    }
    func testInvalid() {
        XCTAssertNil(parseMountSource("/dev/disk3s1"))
        XCTAssertNil(parseMountSource("//nas"))
    }
}

final class URLTests: XCTestCase {
    func testBasic() {
        XCTAssertEqual(makeShareURL(host: "nas.local", user: "moi", share: "Time Machine")?.absoluteString,
                       "smb://moi@nas.local/Time%20Machine")
        XCTAssertEqual(makeShareURL(host: "nas", user: nil, share: "Films")?.absoluteString, "smb://nas/Films")
    }
    func testSpecialChars() {
        XCTAssertEqual(makeShareURL(host: "nas", user: nil, share: "Films #1?")?.absoluteString,
                       "smb://nas/Films%20%231%3F")
        XCTAssertEqual(makeShareURL(host: "nas", user: nil, share: "50%")?.absoluteString, "smb://nas/50%25")
        XCTAssertEqual(makeShareURL(host: "nas", user: nil, share: "Été")?.absoluteString, "smb://nas/%C3%89t%C3%A9")
        XCTAssertEqual(makeShareURL(host: "nas", user: "a@b.ca", share: "x")?.absoluteString, "smb://a%40b.ca@nas/x")
    }
    func testIPv6() {
        XCTAssertEqual(makeShareURL(host: "fe80::1", user: nil, share: "x")?.absoluteString, "smb://[fe80::1]/x")
    }
    func testRoundTripWithMountSource() {
        for share in ["Films #1", "50%", "Musique été", "A;B", "Q?"] {
            let url = makeShareURL(host: "nas", user: "moi", share: share)!
            let from = "//" + url.absoluteString.dropFirst("smb://".count)
            XCTAssertEqual(parseMountSource(String(from))?.share, share)
        }
    }
    func testSmbutilTarget() {
        XCTAssertEqual(smbutilTarget(host: "nas.local", user: nil), "//nas.local")
        XCTAssertEqual(smbutilTarget(host: "nas.local", user: "moi"), "//moi@nas.local")
        XCTAssertEqual(smbutilTarget(host: "fe80::1", user: nil), "//[fe80::1]")
    }
}

final class ShareListTests: XCTestCase {
    func pad(_ s: String, _ n: Int = 48) -> String {
        s + String(repeating: " ", count: max(1, n - s.utf8.count))   // smbutil aligne en octets
    }

    func testTypicalOutput() {
        let out = """
        \(pad("Share"))Type    Comments
        -------------------------------
        \(pad("Time Machine"))Disk    Backup Mac
        \(pad("IPC$"))Pipe    IPC Service ()
        \(pad("Partage"))Disk    
        \(pad("Musique été"))Disk    Dossier Disk de musique
        \(pad("Imprimante"))Printer 
        \(pad("ADMIN$"))Disk    Remote Admin
        \(pad("Drive NAS"))Disk    Le dossier du Drive

        6 shares listed
        """
        XCTAssertEqual(parseShareList(out), ["Drive NAS", "Musique été", "Partage", "Time Machine"])
    }

    func testLongNameOverflowsColumn() {
        let long = "Un nom de partage vraiment beaucoup trop long pour la colonne"
        let out = "\(pad("Share"))Type    Comments\n------\n\(long) Disk    commentaire\n"
        XCTAssertEqual(parseShareList(out), [long])
    }

    func testEmpty() {
        XCTAssertEqual(parseShareList(""), [])
        XCTAssertEqual(parseShareList("\(pad("Share"))Type    Comments\n------\n\n0 shares listed"), [])
    }

    func testFailureClassification() {
        XCTAssertEqual(classifySmbutilFailure("smbutil: server rejected the authentication: Authentication error"), .needsLogin)
        XCTAssertEqual(classifySmbutilFailure("smbutil: server connection failed: Unknown error: -1"), .unreachable)
        XCTAssertEqual(classifySmbutilFailure("smbutil: Host is down"), .unreachable)
        XCTAssertEqual(classifySmbutilFailure("smbutil: something odd\n"), .other("smbutil: something odd"))
    }

    // MARK: Réseau local

    func testParseMAC() {
        XCTAssertEqual(parseMAC("0:11:32:a:bb:cc"), [0x00, 0x11, 0x32, 0x0a, 0xbb, 0xcc])
        XCTAssertEqual(normalizeMAC("00-11-32-0A-BB-CC"), "00:11:32:0a:bb:cc")
        XCTAssertNil(parseMAC("00:11:32:0a:bb"))          // 5 octets
        XCTAssertNil(parseMAC("00:11:32:0a:bb:zz"))
        XCTAssertNil(parseMAC("ff:ff:ff:ff:ff:ff"))       // diffusion, pas un appareil
        XCTAssertNil(parseMAC("(incomplete)"))
    }

    func testMagicPacket() {
        let mac: [UInt8] = [0x00, 0x11, 0x32, 0x0a, 0xbb, 0xcc]
        let p = magicPacket(mac: mac)
        XCTAssertEqual(p.count, 102)
        XCTAssertEqual(Array(p[0..<6]), [UInt8](repeating: 0xFF, count: 6))
        XCTAssertEqual(Array(p[6..<12]), mac)
        XCTAssertEqual(Array(p[96..<102]), mac)
    }

    func testParseArp() {
        XCTAssertEqual(parseArpOutput("? (192.168.1.20) at 0:11:32:a:bb:cc on en0 ifscope [ethernet]\n"), "00:11:32:0a:bb:cc")
        XCTAssertNil(parseArpOutput("? (192.168.1.21) at (incomplete) on en0 ifscope [ethernet]"))
        XCTAssertNil(parseArpOutput("192.168.1.99 (192.168.1.99) -- no entry"))
    }

    func testParseGateway() {
        let out = "   route to: default\ndestination: default\n       mask: default\n    gateway: 192.168.1.1\n  interface: en0\n"
        XCTAssertEqual(parseDefaultGateway(out), "192.168.1.1")
        XCTAssertNil(parseDefaultGateway("route: writing to routing socket: not in table"))
    }

    func testReconnectAllowed() {
        let home = NetworkPlace(routerMAC: "00:11:22:33:44:55", name: "Maison")
        XCTAssertTrue(reconnectAllowed(onlyKnown: false, known: [], currentRouterMAC: nil, vpnActive: false, allowVPN: false))
        XCTAssertTrue(reconnectAllowed(onlyKnown: true, known: [home], currentRouterMAC: "00:11:22:33:44:55", vpnActive: false, allowVPN: false))
        XCTAssertFalse(reconnectAllowed(onlyKnown: true, known: [home], currentRouterMAC: "aa:bb:cc:dd:ee:ff", vpnActive: false, allowVPN: false))
        XCTAssertTrue(reconnectAllowed(onlyKnown: true, known: [home], currentRouterMAC: "aa:bb:cc:dd:ee:ff", vpnActive: true, allowVPN: true))
        XCTAssertFalse(reconnectAllowed(onlyKnown: true, known: [home], currentRouterMAC: nil, vpnActive: true, allowVPN: false))
    }

    func testServerDecodesWithoutNewFields() throws {
        let old = #"{"name":"NAS","host":"nas.local","manual":false}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(Server.self, from: old)
        XCTAssertNil(s.mac); XCTAssertNil(s.wake)
    }

    // MARK: Historique et santé

    func testAppendEventKeepsNewestFirstAndLimit() {
        var list: [HistoryEvent] = []
        for n in 0..<5 { list = appendEvent(HistoryEvent(kind: .lost, server: "nas", serverName: "NAS", share: "S\(n)"), to: list, limit: 3) }
        XCTAssertEqual(list.map(\.share), ["S4", "S3", "S2"])
    }

    func testDropCount() {
        let now = Date()
        let ev = [
            HistoryEvent(date: now, kind: .lost, server: "a", serverName: "A"),
            HistoryEvent(date: now, kind: .restored, server: "a", serverName: "A"),
            HistoryEvent(date: now, kind: .serverDown, server: "a", serverName: "A"),
            HistoryEvent(date: now.addingTimeInterval(-90_000), kind: .lost, server: "a", serverName: "A"),
            HistoryEvent(date: now, kind: .lost, server: "b", serverName: "B"),
        ]
        // Partage perdu + serveur muet au même moment : une seule panne.
        XCTAssertEqual(dropCount(ev, server: "a", since: now.addingTimeInterval(-86_400)), 1)
        let two = ev + [HistoryEvent(date: now.addingTimeInterval(-3_600), kind: .lost, server: "a", serverName: "A")]
        XCTAssertEqual(dropCount(two, server: "a", since: now.addingTimeInterval(-86_400)), 2)
    }

    func testHealth() {
        XCTAssertEqual(serverHealth(reachable: true, wanted: 2, mountedWanted: 2, recentDrops: 0), .good)
        XCTAssertEqual(serverHealth(reachable: true, wanted: 2, mountedWanted: 1, recentDrops: 0), .unstable)
        XCTAssertEqual(serverHealth(reachable: true, wanted: 1, mountedWanted: 1, recentDrops: 3), .unstable)
        XCTAssertEqual(serverHealth(reachable: false, wanted: 1, mountedWanted: 0, recentDrops: 0), .down)
        XCTAssertEqual(serverHealth(reachable: nil, wanted: 0, mountedWanted: 0, recentDrops: 0), .unknown)
        XCTAssertEqual(serverHealth(reachable: nil, wanted: 1, mountedWanted: 1, recentDrops: 0), .good)
        XCTAssertEqual(serverHealth(reachable: true, wanted: 0, mountedWanted: 0, recentDrops: 0), .good)
    }

    // MARK: Groupes, export et import

    func testFindGroupAndUniqueMembers() {
        let g = ShareGroup(name: "Studio ", members: [])
        XCTAssertEqual(findGroup("studio", in: [g])?.id, g.id)
        XCTAssertNil(findGroup("Maison", in: [g]))
        let a = Wanted(server: "nas", share: "Musique"), b = Wanted(server: "nas", share: "musique")
        XCTAssertEqual(uniqueMembers([a, b, Wanted(server: "nas", share: "Photos")]).count, 2)
    }

    func testExportRoundTrip() throws {
        let x = SettingsExport(servers: [Server(name: "NAS", host: "nas.local", manual: true, mac: "00:11:22:33:44:55", wake: true)],
                               wanted: [Wanted(server: "nas.local", share: "Docs")],
                               groups: [ShareGroup(name: "Travail", members: [Wanted(server: "nas.local", share: "Docs")])],
                               networks: [NetworkPlace(routerMAC: "aa:bb:cc:dd:ee:ff", name: "Maison")],
                               preferences: ["auto": "1"])
        let y = try SettingsExport.decode(x.encoded())
        XCTAssertEqual(y.servers, x.servers)
        XCTAssertEqual(y.groups, x.groups)
        XCTAssertEqual(y.networks, x.networks)
        XCTAssertEqual(y.preferences, ["auto": "1"])
    }

    func testImportRejectsOtherFiles() {
        XCTAssertThrowsError(try SettingsExport.decode(#"{"hello":1}"#.data(using: .utf8)!))
        var x = SettingsExport(servers: [], wanted: [], groups: [], networks: [], preferences: [:])
        x.format = 99
        XCTAssertThrowsError(try SettingsExport.decode(x.encoded())) { e in
            XCTAssertEqual(e as? SettingsExport.ImportError, .newerFormat(99))
        }
    }

    func testMergeServers() {
        let cur = [Server(name: "NAS", host: "nas.local", manual: false)]
        let inc = [Server(name: "NAS bis", host: "NAS.local", manual: true, mac: "00:11:22:33:44:55"),
                   Server(name: "Autre", host: "autre.local", manual: true)]
        let m = mergeServers(cur, inc)
        XCTAssertEqual(m.count, 2)
        XCTAssertEqual(m[0].name, "NAS")
        XCTAssertEqual(m[0].mac, "00:11:22:33:44:55")
    }

    // MARK: Serveur muet

    /// Vérifications accumulées pendant la veille, qui échouent toutes ensemble au réveil.
    func testPileUpAfterWakeIsIgnored() {
        var t = SilenceTracker(grace: 45, spacing: 20)
        let wake = Date()
        t.macWoke(at: wake)
        for n in 0..<10 { XCTAssertEqual(t.missed("nas", started: wake.addingTimeInterval(Double(n) - 5)), 0) }
        XCTAssertEqual(t.missed("nas", started: wake.addingTimeInterval(44)), 0)
        XCTAssertEqual(t.missed("nas", started: wake.addingTimeInterval(60)), 1)
        XCTAssertEqual(t.missed("nas", started: wake.addingTimeInterval(120)), 2)
    }

    func testSimultaneousMissesCountOnce() {
        var t = SilenceTracker(grace: 45, spacing: 20)
        let d = Date()
        for _ in 0..<5 { XCTAssertEqual(t.missed("nas", started: d), 1) }
        XCTAssertEqual(t.missed("autre", started: d), 1)
        XCTAssertEqual(t.missed("nas", started: d.addingTimeInterval(60)), 2)
        t.answered("nas")
        XCTAssertEqual(t.missed("nas", started: d.addingTimeInterval(120)), 1)
    }

    // MARK: Veille annulée

    /// macOS annonce la veille, puis l'annule : le réveil n'est jamais annoncé.
    func testCancelledSleepDoesNotBlockForever() {
        var z = SleepState(hold: 30)
        z.willSleep(uptime: 1000)
        XCTAssertTrue(z.isAsleep(uptime: 1005))
        XCTAssertFalse(z.missedWake(uptime: 1010))
        XCTAssertFalse(z.isAsleep(uptime: 1031))
        XCTAssertTrue(z.missedWake(uptime: 1031))
        XCTAssertFalse(z.missedWake(uptime: 1040))     // une seule fois
    }

    /// Vraie veille : le temps éveillé ne compte pas pendant la veille, puis le réveil est annoncé.
    func testNormalSleepAndWake() {
        var z = SleepState(hold: 30)
        z.willSleep(uptime: 500)
        XCTAssertTrue(z.isAsleep(uptime: 502))          // juste après le réveil, avant l'annonce
        z.didWake()
        XCTAssertFalse(z.isAsleep(uptime: 503))
        XCTAssertFalse(z.missedWake(uptime: 600))
    }

    func testFailureRecordedAtMostHourly() {
        let now = Date()
        var ev: [HistoryEvent] = []
        XCTAssertTrue(shouldRecordFailure(ev, server: "nas", share: "Musique", now: now))
        ev.append(HistoryEvent(date: now, kind: .failed, server: "nas", serverName: "NAS", share: "Musique"))
        XCTAssertFalse(shouldRecordFailure(ev, server: "nas", share: "Musique", now: now.addingTimeInterval(600)))
        XCTAssertTrue(shouldRecordFailure(ev, server: "nas", share: "Photos", now: now.addingTimeInterval(600)))
        XCTAssertTrue(shouldRecordFailure(ev, server: "nas", share: "Musique", now: now.addingTimeInterval(3700)))
    }

    func testTimeMachineMountsAreIgnored() {
        XCTAssertTrue(isSystemMount(path: "/Volumes/.timemachine/nas/1E35-90/Time Machine"))
        XCTAssertFalse(isSystemMount(path: "/Volumes/Time Machine"))
        XCTAssertFalse(isSystemMount(path: "/Volumes/Zima-Storage-1"))
    }
}
