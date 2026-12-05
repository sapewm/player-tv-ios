import XCTest

/// Touches the screen like a user, against the local fake server (tools/fake_xtream.py, port 8099):
/// connect, open a channel, hide and show the player controls with a touch, leave the player.
final class SmokeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testConnectPlayAndLeave() {
        let app = XCUIApplication()
        app.launchArguments = ["-PTReset", "YES", "-PTDemoFill", "http://127.0.0.1:8099", "-PTLang", "fr", "-PTAmbiance", "night"]
        app.launch()

        let connect = app.buttons["Connecter"]
        XCTAssertTrue(connect.waitForExistence(timeout: 20), "écran de connexion")
        connect.tap()

        let channel = app.staticTexts["Encre Actu 24"]
        XCTAssertTrue(channel.waitForExistence(timeout: 40), "liste des chaînes après la connexion")
        channel.tap()

        let back = app.buttons["Retour"]
        XCTAssertTrue(back.waitForExistence(timeout: 15), "lecteur ouvert avec ses commandes")
        sleep(8)   // playing: the controls hide after 4.5 s
        let video = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        if back.exists {
            video.tap()
            sleep(2)
            XCTAssertFalse(back.exists, "un toucher sur la vidéo cache les commandes")
        }
        video.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "un toucher sur la vidéo affiche les commandes")
        back.tap()
        XCTAssertTrue(channel.waitForExistence(timeout: 10), "retour à la liste des chaînes")
        XCTAssertFalse(app.buttons["Retour"].exists, "lecteur fermé")
    }
}

/// v1.3: the player gestures with real touches. Each gesture writes a « [Geste] » line in the app log, which the CI
/// reads afterwards (simctl get_app_container) as the proof that the touch reached the right action.
final class GestureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func launch(_ screen: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PTDemoHost", "http://127.0.0.1:8099", "-PTScreen", screen, "-PTLang", "fr",
                               "-PTAmbiance", "night", "-PTHideControls", "YES"] + extra
        app.launch()
        return app
    }

    private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Episode (6 min HLS stream, so the video does not end during the test): hold right (x2), hold left
    /// (rewind), slide right side (brightness), left side (volume), pinch, edge, padlock. The « [Geste] » lines of
    /// the app log prove which action each touch reached; x2 / rewind with VLC are in the film log of run 5.
    func testFilmGestures() {
        let app = launch("seriesplayer")
        let gestures = app.otherElements["player-gestures"]
        XCTAssertTrue(gestures.waitForExistence(timeout: 40), "lecteur ouvert")
        sleep(8)   // playing, controls hidden (-PTHideControls)
        func still(_ step: String) { XCTAssertTrue(gestures.exists, "lecteur toujours ouvert après : \(step)") }
        at(app, 0.8, 0.5).press(forDuration: 2.5)
        sleep(1); still("maintien à droite")
        at(app, 0.2, 0.5).press(forDuration: 2.5)
        sleep(1); still("maintien à gauche")
        at(app, 0.8, 0.7).press(forDuration: 0.05, thenDragTo: at(app, 0.8, 0.3))
        sleep(1); still("glisser à droite")
        at(app, 0.2, 0.7).press(forDuration: 0.05, thenDragTo: at(app, 0.2, 0.3))
        sleep(1); still("glisser à gauche")
        // The same two slides through the gesture view's own coordinates, slowly (the log says which variant
        // reached the app: XCUITest coordinates in landscape are not always those of the screen).
        let g = { (x: CGFloat, y: CGFloat) in gestures.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        g(0.8, 0.7).press(forDuration: 0.05, thenDragTo: g(0.8, 0.3), withVelocity: .slow, thenHoldForDuration: 0)
        sleep(1); still("glisser à droite (2)")
        g(0.2, 0.7).press(forDuration: 0.05, thenDragTo: g(0.2, 0.3), withVelocity: .slow, thenHoldForDuration: 0)
        sleep(1); still("glisser à gauche (2)")
        gestures.pinch(withScale: 2.0, velocity: 1.5)
        sleep(1); still("pincer (écarter)")
        gestures.pinch(withScale: 0.4, velocity: -1.5)
        sleep(1); still("pincer (resserrer)")
        // Edge: a hold that starts on the left edge does nothing (no rewind line expected for it in the log).
        at(app, 0.005, 0.5).press(forDuration: 1.5)
        sleep(1); still("bord gauche")
        // Padlock: controls, lock, a touch does nothing, long press on the padlock unlocks.
        let lock = app.buttons["lock"]
        if !lock.exists { at(app, 0.5, 0.5).tap() }
        if !lock.waitForExistence(timeout: 3) { at(app, 0.5, 0.5).tap() }
        XCTAssertTrue(lock.waitForExistence(timeout: 5), "bouton cadenas")
        guard lock.exists else { print(app.debugDescription); return }
        lock.tap()
        let unlock = app.otherElements["unlock"].exists ? app.otherElements["unlock"] : app.buttons["unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5), "écran verrouillé")
        at(app, 0.5, 0.5).tap()
        sleep(1)
        XCTAssertFalse(app.buttons["lock"].exists, "verrouillé : un toucher n'affiche pas les commandes")
        unlock.press(forDuration: 1.5)
        sleep(1)
        XCTAssertFalse(unlock.exists, "appui long sur le cadenas : déverrouillé")
    }

    /// Live: slide left = next channel (banner), then « Chaîne précédente ».
    func testLiveZapping() {
        let app = launch("player")
        let gestures = app.otherElements["player-gestures"]
        XCTAssertTrue(gestures.waitForExistence(timeout: 40), "lecteur ouvert")
        sleep(8)
        at(app, 0.75, 0.5).press(forDuration: 0.05, thenDragTo: at(app, 0.25, 0.5))
        XCTAssertTrue(app.staticTexts["zap-banner"].waitForExistence(timeout: 4) || app.otherElements["zap-banner"].exists,
                      "bandeau de la chaîne suivante")
        sleep(4)
        at(app, 0.5, 0.15).tap()
        let prev = app.buttons["prev-channel"]
        XCTAssertTrue(prev.waitForExistence(timeout: 5), "bouton Chaîne précédente")
        prev.tap()
        sleep(3)
        // A hold on a live channel: no x2.
        at(app, 0.8, 0.5).press(forDuration: 1.5)
        sleep(1)
    }
}
