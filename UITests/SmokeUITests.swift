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
