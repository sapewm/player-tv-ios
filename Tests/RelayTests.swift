import XCTest
@testable import PlayerTV

/// v1.4: remote activation. The vectors come from the reference implementation (tools/relay/vectors.json, made by
/// « node tools/relay/relay.mjs vectors »): keys, box id, sealed body, opening, normalisation of what is typed.
final class RelayTests: XCTestCase {
    private struct Case {
        let code, display, boxId, encKey, macKey, iv, json, body: String
    }

    private var vectors: [String: Any] = [:]
    private var cases: [Case] = []

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "vectors", withExtension: "json"), "vectors.json dans les ressources des tests")
        vectors = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let list = try XCTUnwrap(vectors["cases"] as? [[String: String]])
        cases = list.map {
            Case(code: $0["code"]!, display: $0["display"]!, boxId: $0["boxId"]!, encKey: $0["encKey"]!,
                 macKey: $0["macKey"]!, iv: $0["iv"]!, json: $0["json"]!, body: $0["body"]!)
        }
        XCTAssertEqual(cases.count, 2)
    }

    private func bytes(_ hex: String) -> Data {
        var d = Data()
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            d.append(UInt8(hex[i..<j], radix: 16)!)
            i = j
        }
        return d
    }

    func testParameters() {
        XCTAssertEqual(vectors["alphabet"] as? String, String(RelayCrypto.alphabet))
        XCTAssertEqual(vectors["salt"] as? String, RelayCrypto.salt)
        XCTAssertEqual((vectors["iterations"] as? NSNumber)?.uint32Value, RelayCrypto.iterations)
    }

    func testKeysAndBoxId() {
        for c in cases {
            let k = RelayCrypto.keys(c.code)
            XCTAssertEqual(k.id, c.boxId, "identifiant de boîte de \(c.code)")
            XCTAssertEqual(RelayCrypto.hex(k.enc), c.encKey, "clé AES de \(c.code)")
            XCTAssertEqual(RelayCrypto.hex(k.mac), c.macKey, "clé HMAC de \(c.code)")
            XCTAssertEqual(k.id.count, 64)
            XCTAssertEqual(k.id, k.id.lowercased())
            XCTAssertEqual(RelayCrypto.display(c.code), c.display)
        }
    }

    /// Same JSON bytes and same IV as the reference: the body must be the same, character for character.
    func testSealMatchesReference() throws {
        for c in cases {
            let body = RelayCrypto.seal(RelayCrypto.keys(c.code), json: Data(c.json.utf8), iv: bytes(c.iv))
            XCTAssertEqual(body, c.body, "corps scellé pour \(c.code)")
        }
    }

    func testOpenReferenceBodies() throws {
        for c in cases {
            let plain = try RelayCrypto.open(RelayCrypto.keys(c.code), body: c.body)
            XCTAssertEqual(plain, Data(c.json.utf8), "JSON ouvert pour \(c.code)")
            // Spaces or a line end around the body (as a relay could send) do not matter.
            XCTAssertEqual(try RelayCrypto.open(RelayCrypto.keys(c.code), body: "  \(c.body)\n"), Data(c.json.utf8))
        }
        let p0 = try RelayProfile.parse(Data(cases[0].json.utf8))
        XCTAssertEqual(p0.type, .xtream)
        XCTAssertEqual(p0.name, "Maison")
        XCTAssertEqual(p0.config.host, "http://10.0.2.2:8766")
        XCTAssertEqual(p0.config.username, "test")
        XCTAssertEqual(p0.config.password, "test")
        XCTAssertEqual(p0.sent, 1_764_950_400)
        let p1 = try RelayProfile.parse(Data(cases[1].json.utf8))
        XCTAssertEqual(p1.type, .m3u)
        XCTAssertEqual(p1.name, "Liste é ع")
        XCTAssertEqual(p1.config.m3uUrl, "http://10.0.2.2:8766/get.php?username=test&password=test&type=m3u_plus")
    }

    /// A body sealed for another code is refused by the HMAC, before any decryption.
    func testWrongCodeOrAlteredBodyRefused() throws {
        let c = cases[0]
        XCTAssertThrowsError(try RelayCrypto.open(RelayCrypto.keys("K7P29XQN"), body: c.body)) {
            XCTAssertEqual($0 as? RelayCrypto.Failure, .mac)
        }
        XCTAssertThrowsError(try RelayCrypto.open(RelayCrypto.keys(cases[1].code), body: c.body)) {
            XCTAssertEqual($0 as? RelayCrypto.Failure, .mac)
        }
        var raw = [UInt8](try XCTUnwrap(Data(base64Encoded: c.body)))
        raw[20] ^= 0x01   // one bit of the cipher text
        XCTAssertThrowsError(try RelayCrypto.open(RelayCrypto.keys(c.code), body: Data(raw).base64EncodedString())) {
            XCTAssertEqual($0 as? RelayCrypto.Failure, .mac)
        }
        raw[20] ^= 0x01
        raw[0] = 2   // unknown version
        XCTAssertThrowsError(try RelayCrypto.open(RelayCrypto.keys(c.code), body: Data(raw).base64EncodedString())) {
            XCTAssertEqual($0 as? RelayCrypto.Failure, .format)
        }
        XCTAssertThrowsError(try RelayCrypto.open(RelayCrypto.keys(c.code), body: "pas du base64 !")) {
            XCTAssertEqual($0 as? RelayCrypto.Failure, .format)
        }
        XCTAssertThrowsError(try RelayCrypto.open(RelayCrypto.keys(c.code), body: "AQID")) {
            XCTAssertEqual($0 as? RelayCrypto.Failure, .format, "trop court")
        }
    }

    func testNormalize() throws {
        let table = try XCTUnwrap(vectors["normalize"] as? [[Any]])
        XCTAssertEqual(table.count, 5)
        for row in table {
            let typed = try XCTUnwrap(row[0] as? String)
            let want = row[1] as? String   // NSNull → nil
            XCTAssertEqual(RelayCrypto.normalize(typed), want, "saisie « \(typed) »")
        }
        XCTAssertEqual(RelayCrypto.normalize("k7p2_9xq.m"), "K7P29XQM")
        XCTAssertNil(RelayCrypto.normalize("K7P2-9XQM1"))
        XCTAssertNil(RelayCrypto.normalize(""))
    }

    func testNewCode() {
        var seen = Set<String>()
        for _ in 0..<200 {
            let c = RelayCrypto.newCode()
            XCTAssertEqual(c.count, 8)
            XCTAssertTrue(c.allSatisfy { RelayCrypto.alphabet.contains($0) }, c)
            XCTAssertEqual(RelayCrypto.normalize(c), c)
            XCTAssertEqual(RelayCrypto.normalize(RelayCrypto.display(c)), c)
            seen.insert(c)
        }
        XCTAssertGreaterThan(seen.count, 195, "40 bits aléatoires : pas de répétition attendue")
    }

    /// A sealed body built here opens with the same code, whatever the IV.
    func testRoundTripWithRandomIV() throws {
        let k = RelayCrypto.keys("ABCDEFGH")
        let json = Data(#"{"v":1,"type":"xtream","name":"Salon","host":"127.0.0.1:8099","user":"demo","pass":"demo","extra":[1,2]}"#.utf8)
        var iv = Data(count: 16)
        for i in 0..<16 { iv[i] = UInt8.random(in: 0...255) }
        let body = try XCTUnwrap(RelayCrypto.seal(k, json: json, iv: iv))
        let p = try RelayProfile.parse(try RelayCrypto.open(k, body: body))
        XCTAssertEqual(p.name, "Salon")
        XCTAssertEqual(p.config.host, "http://127.0.0.1:8099", "même règle d'adresse que la saisie manuelle")
        XCTAssertNotEqual(RelayCrypto.fingerprint(body), RelayCrypto.fingerprint(try XCTUnwrap(RelayCrypto.seal(k, json: json, iv: Data(count: 16)))))
        XCTAssertEqual(RelayCrypto.fingerprint(body), RelayCrypto.fingerprint(body + "\n"))
    }

    func testProfileJSONRules() {
        XCTAssertThrowsError(try RelayProfile.parse(Data("pas du json".utf8)))
        XCTAssertThrowsError(try RelayProfile.parse(Data(#"{"v":1,"type":"autre"}"#.utf8)))
        XCTAssertThrowsError(try RelayProfile.parse(Data(#"{"v":1,"type":"xtream","host":"h","user":"u"}"#.utf8)), "mot de passe manquant")
        XCTAssertThrowsError(try RelayProfile.parse(Data(#"{"v":1,"type":"m3u","url":""}"#.utf8)))
        XCTAssertNoThrow(try RelayProfile.parse(Data(#"{"type":"m3u","url":"http://127.0.0.1:8099/get.php","inconnu":true}"#.utf8)))
    }

    func testSchedule() {
        let hour: TimeInterval = 3600
        XCTAssertEqual(RelaySchedule.delay(elapsed: 0, errors: 0, limit: hour), 10)
        XCTAssertEqual(RelaySchedule.delay(elapsed: 599, errors: 0, limit: hour), 10)
        XCTAssertEqual(RelaySchedule.delay(elapsed: 600, errors: 0, limit: hour), 60, "toutes les 60 s après 10 min")
        XCTAssertEqual(RelaySchedule.delay(elapsed: 3599, errors: 0, limit: hour), 60)
        XCTAssertNil(RelaySchedule.delay(elapsed: 3600, errors: 0, limit: hour), "arrêt au bout d'1 h")
        XCTAssertEqual([1, 2, 3, 4, 9].map { RelaySchedule.delay(elapsed: 5, errors: $0, limit: hour) }, [10, 20, 40, 60, 60],
                       "erreurs réseau : 10, 20, 40 puis 60 s au plus")
        XCTAssertNil(RelaySchedule.delay(elapsed: 180, errors: 0, limit: RelaySchedule.receiveLimit), "« Recevoir un profil » : 3 min")
    }

    func testSeenBodies() {
        let saved = UserDefaults.standard.data(forKey: RelaySeen.key)
        defer { UserDefaults.standard.set(saved, forKey: RelaySeen.key) }
        UserDefaults.standard.removeObject(forKey: RelaySeen.key)
        RelaySeen.remember("a", .unreadable)
        RelaySeen.remember("b", .refused)
        XCTAssertEqual(RelaySeen.outcome("a"), .unreadable)
        XCTAssertEqual(RelaySeen.outcome("b"), .refused)
        XCTAssertNil(RelaySeen.outcome("c"))
        for i in 0..<20 { RelaySeen.remember("h\(i)", .failed) }
        XCTAssertEqual(RelaySeen.all().count, RelaySeen.max)
        XCTAssertEqual(RelaySeen.outcome("h19"), .failed)
        XCTAssertNil(RelaySeen.outcome("a"), "les plus anciennes empreintes sortent")
    }
}
