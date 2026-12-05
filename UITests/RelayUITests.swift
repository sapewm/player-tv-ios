import XCTest

/// v1.4: remote activation from end to end, with the local relay (tools/relay/local.mjs, port 8787) and the fake
/// Xtream server (port 8099). The test reads the code the app shows, then asks the fake server (GET /__relay) to run
/// the reference script tools/relay/send.mjs for that code: the XCUITest runner cannot start node itself.
/// The CI reads the app log afterwards (« Relais : … » lines) and checks /__boxes.
final class RelayUITests: XCTestCase {
    private let fake = "http://127.0.0.1:8099"
    private let relay = "http://127.0.0.1:8787"

    override func setUp() { continueAfterFailure = false }

    // MARK: helpers

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args + ["-PTLang", "fr", "-PTAmbiance", "night"]
        app.launch()
        return app
    }

    /// Synchronous GET (status, text). A failure is printed in full for the CI log.
    private func get(_ address: String, timeout: TimeInterval = 60) -> (Int, String) {
        var result = (0, "")
        let done = expectation(description: address)
        var req = URLRequest(url: URL(string: address)!)
        req.timeoutInterval = timeout
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error { print("RELAIS-TEST : échec de \(address) : \(error)") }
            result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data.map { String(decoding: $0, as: UTF8.self) } ?? "")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: timeout + 5)
        return result
    }

    /// Drops a profile in the box of `code` (send.mjs, through the fake server). kind: ok, bad, m3u, other, delete.
    @discardableResult
    private func send(_ code: String, _ kind: String, name: String = "Maison") -> String {
        let n = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        let (status, text) = get("\(fake)/__relay?code=\(code)&kind=\(kind)&name=\(n)")
        print("RELAIS-TEST : \(kind) pour \(code) → \(status) \(text.prefix(160))")
        XCTAssertEqual(status, 200, "aide /__relay du faux serveur")
        XCTAssertTrue(text.contains("\"rc\": 0"), "send.mjs a réussi : \(text)")
        return text
    }

    /// Box ids holding a body (relay test helper).
    private func boxes() -> String { get("\(relay)/__boxes").1.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func waitBoxesEmpty(_ seconds: Int = 10) -> String {
        var b = boxes()
        var n = 0
        while b != "[]" && n < seconds { sleep(1); b = boxes(); n += 1 }
        return b
    }

    /// Screenshot in the test result, and in the folder given by the CI (TEST_RUNNER_PT_SHOTS).
    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["PT_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            do { try s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png")) }
            catch { print("RELAIS-TEST : capture \(name) non écrite (\(error))") }
        }
    }

    /// The code shown (« K7P2-9XQM »).
    private func readCode(_ app: XCUIApplication) -> String {
        let el = app.descendants(matching: .any)["device-code"]
        XCTAssertTrue(el.waitForExistence(timeout: 30), "code de l'appareil affiché")
        let code = el.label
        print("RELAIS-TEST : code lu à l'écran : \(code)")
        XCTAssertNotNil(code.range(of: "^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$", options: .regularExpression), "format du code : \(code)")
        return code
    }

    // MARK: tests (run in this order)

    /// New app: code shown; profile sent for this code; within 20 s the profile is active and the channels listed;
    /// then the box is empty.
    func test1RemoteActivation() {
        XCTAssertEqual(get("\(relay)/v1/ping").1, "ok", "relais local joignable")
        let app = launch(["-PTReset", "YES"])
        let code = readCode(app)
        XCTAssertTrue(app.descendants(matching: .any)["relay-waiting"].waitForExistence(timeout: 5), "« En attente d'un profil… »")
        shot("relais-1-code-affiche")
        XCTAssertEqual(waitBoxesEmpty(3), "[]", "aucune boîte au départ")
        let start = Date()
        send(code, "ok", name: "Maison")
        let channel = app.staticTexts["Encre Actu 24"]
        XCTAssertTrue(channel.waitForExistence(timeout: 30), "profil actif et chaînes listées")
        let seconds = Date().timeIntervalSince(start)
        print(String(format: "RELAIS-TEST : profil actif, chaînes affichées %.1f s après l'envoi", seconds))
        shot("relais-2-profil-actif")
        XCTAssertLessThanOrEqual(seconds, 20, "profil actif en 20 s au plus")
        let b = waitBoxesEmpty()
        print("RELAIS-TEST : /__boxes après la réception : \(b)")
        XCTAssertEqual(b, "[]", "boîte vidée (DELETE) une fois le profil enregistré")
    }

    /// Wrong password: the form is filled in with what was received, with the usual error; the code stays.
    func test2WrongCredentialsFillTheForm() {
        let app = launch(["-PTReset", "YES"])
        let code = readCode(app)
        send(code, "bad", name: "Maison")
        let error = app.staticTexts["Identifiants refusés ou playlist vide."]
        XCTAssertTrue(error.waitForExistence(timeout: 30), "erreur habituelle affichée")
        let host = app.textFields.matching(NSPredicate(format: "value == %@", "http://127.0.0.1:8099")).firstMatch
        XCTAssertTrue(host.exists, "adresse du serveur pré-remplie")
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == %@", "demo")).firstMatch.exists, "utilisateur pré-rempli")
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == %@", "Maison")).firstMatch.exists, "nom pré-rempli")
        XCTAssertTrue(app.descendants(matching: .any)["device-code"].exists, "toujours sur l'écran de connexion")
        app.swipeDown()   // keyboard (if any) out of the way
        shot("relais-3-identifiants-faux-formulaire")
        sleep(12)   // one more poll: the same body is not handled again (log: a single « profil reçu »)
        send(code, "delete")
    }

    /// A body sealed with another code, in this device's box: ignored (log « profil illisible (HMAC) »).
    func test3OtherCodeIgnored() {
        let app = launch(["-PTReset", "YES"])
        let code = readCode(app)
        send(code, "other")
        sleep(22)   // two polls
        XCTAssertTrue(app.descendants(matching: .any)["device-code"].exists, "toujours sur l'écran de connexion")
        XCTAssertFalse(app.staticTexts["Identifiants refusés ou playlist vide."].exists, "rien d'affiché")
        XCTAssertFalse(app.staticTexts["Encre Actu 24"].exists, "aucun profil")
        shot("relais-4-autre-code-ignore")
        send(code, "delete")
    }

    /// Réglages → « Recevoir un profil »: a playlist accepted (Oui), then a server refused (Non).
    func test4ReceiveInSettingsYesThenNo() {
        let app = launch(["-PTReset", "YES", "-PTDemoHost", fake, "-PTScreen", "settings", "-PTSettingsAnchor", "relay"])
        let code = readCode(app)
        let receive = app.buttons["relay-receive"]
        XCTAssertTrue(receive.waitForExistence(timeout: 10), "bouton « Recevoir un profil »")
        receive.tap()
        XCTAssertTrue(app.buttons["relay-stop"].waitForExistence(timeout: 5), "compte à rebours et « Arrêter »")
        shot("relais-5-reglages-reception")
        send(code, "m3u", name: "Liste Bureau")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "confirmation demandée")
        XCTAssertTrue(alert.label.contains("Profil reçu") || alert.staticTexts.count > 0)
        let question = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Liste Bureau")).firstMatch
        XCTAssertTrue(question.exists, "« Ajouter le profil « Liste Bureau » (serveur …) et l'utiliser ? »")
        shot("relais-6-reglages-confirmation")
        alert.buttons["Oui"].tap()
        XCTAssertTrue(app.staticTexts["Liste Bureau"].waitForExistence(timeout: 20), "profil ajouté dans Mes serveurs")
        XCTAssertEqual(waitBoxesEmpty(), "[]", "boîte vidée après Oui")
        shot("relais-7-reglages-apres-oui")

        let again = app.buttons["relay-receive"]
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        again.tap()
        send(code, "ok", name: "Salon")
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "deuxième confirmation")
        alert.buttons["Non"].tap()
        sleep(2)
        XCTAssertFalse(app.staticTexts["Salon"].exists, "Non : rien n'est ajouté")
        XCTAssertTrue(app.staticTexts["Liste Bureau"].exists, "Non : rien ne change")
        XCTAssertEqual(waitBoxesEmpty(), "[]", "boîte vidée après Non")
        shot("relais-8-reglages-apres-non")
    }
}
