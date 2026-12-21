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
}
