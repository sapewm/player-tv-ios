import XCTest

/// v1.5: the player inside the film and episode pages, with real touches, against the local fake server (port 8099):
/// nothing plays before ▶; one touch on the video shows / hides the controls; ⏯ pauses (the time stops); the progress
/// bar moves the video (touch and slide); the options menu offers audio and subtitles; a double touch opens the full
/// screen at the same position and pause state (and does not also toggle the controls); closing it comes back to the
/// page at the new position. Film 5038 is a 6 min HLS film, episode 1 of « Brigade du Lagon » a 6 min HLS stream.
/// The CI reads the app log afterwards (« [Intégré] » and « [Geste] … vidéo intégrée » lines).
final class InlineUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    // MARK: helpers

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PTReset", "YES", "-PTDemoHost", "http://127.0.0.1:8099", "-PTLang", "fr",
                               "-PTAmbiance", "night", "-PTHideControls", "YES"] + extra
        app.launch()
        return app
    }

    /// Screenshot in the test result, and in the folder given by the CI (TEST_RUNNER_PT_SHOTS).
    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["PT_SHOTS"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func note(_ text: String) { print("INTEGRE-TEST : \(text)") }

    /// « 1:23 / 6:00 » → 83 (the position); nil when unreadable.
    private func seconds(_ label: String) -> Int? {
        guard let first = label.components(separatedBy: " / ").first else { return nil }
        let parts = first.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// A point of the inline video away from the buttons (the middle holds ⏯): left edge, half height.
    private func onVideo(_ app: XCUIApplication) -> XCUICoordinate {
        app.otherElements["inline-video"].coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5))
    }

    /// Shows the inline controls if they are hidden (one touch on the video), then reads the time.
    private func inlineTime(_ app: XCUIApplication) -> Int? {
        let time = app.staticTexts["inline-time"]
        if !time.exists {
            onVideo(app).tap()
            _ = time.waitForExistence(timeout: 3)
        }
        let v = time.exists ? seconds(time.label) : nil
        note("temps intégré : \(time.exists ? time.label : "illisible")")
        return v
    }

    private func fullTime(_ app: XCUIApplication) -> Int? {
        let time = app.staticTexts["player-time"]
        if !time.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = time.waitForExistence(timeout: 3)
        }
        let v = time.exists ? seconds(time.label) : nil
        note("temps plein écran : \(time.exists ? time.label : "illisible")")
        return v
    }

    /// Waits until the video plays past `at` seconds (the controls are shown when needed to read the time).
    private func waitPlaying(_ app: XCUIApplication, past at: Int, timeout: Int = 40) -> Bool {
        for _ in 0..<(timeout / 2) {
            if let t = inlineTime(app), t > at { return true }
            sleep(2)
        }
        return false
    }

    /// The whole inline sequence on the page now open; `kind` names the screenshots (film / episode).
    private func runInline(_ app: XCUIApplication, kind: String) {
        let play = app.buttons["page-play"]
        XCTAssertTrue(play.waitForExistence(timeout: 40), "\(kind) : bouton ▶ de la page")
        sleep(2)
        XCTAssertFalse(app.otherElements["inline-player"].exists, "\(kind) : rien ne se lance à l'ouverture de la page")
        shot("integre-\(kind)-1-page")
        play.tap()

        // 1. The video plays inside the page.
        let video = app.otherElements["inline-video"]
        XCTAssertTrue(video.waitForExistence(timeout: 20), "\(kind) : lecteur intégré affiché après ▶")
        XCTAssertTrue(waitPlaying(app, past: 2), "\(kind) : la vidéo avance dans la page")
        XCTAssertFalse(app.otherElements["player-gestures"].exists, "\(kind) : pas de plein écran au lancement")

        // 2. One touch: hide / show the controls (they also hide by themselves 4.5 s after a touch while playing).
        let playPause = app.buttons["inline-playpause"]
        var waited = 0
        while playPause.exists && waited < 12 { sleep(1); waited += 1 }
        XCTAssertFalse(playPause.exists, "\(kind) : commandes cachées toutes seules pendant la lecture")
        shot("integre-\(kind)-2-sans-commandes")
        onVideo(app).tap()
        XCTAssertTrue(playPause.waitForExistence(timeout: 3), "\(kind) : un toucher affiche les commandes")
        shot("integre-\(kind)-3-commandes")
        if playPause.exists {
            onVideo(app).tap()
            sleep(2)
            XCTAssertFalse(playPause.exists, "\(kind) : un deuxième toucher cache les commandes")
            onVideo(app).tap()
            _ = playPause.waitForExistence(timeout: 3)
        }

        // 3. ⏯ pauses: the time stops.
        XCTAssertEqual(playPause.label, "Pause", "\(kind) : en lecture, le bouton propose Pause")
        playPause.tap()
        sleep(1)
        XCTAssertEqual(playPause.label, "Lecture", "\(kind) : en pause, le bouton propose Lecture")
        let p1 = inlineTime(app)
        sleep(4)
        let p2 = inlineTime(app)
        XCTAssertNotNil(p1)
        XCTAssertEqual(p1, p2, "\(kind) : en pause, le temps ne bouge plus")
        shot("integre-\(kind)-4-pause")

        // 4. The progress bar: a touch at the middle (about 3:00 of 6:00), then a slide to 3/4 (about 4:30).
        let bar = app.otherElements["inline-seek"]
        XCTAssertTrue(bar.exists, "\(kind) : barre de progression")
        let before = inlineTime(app) ?? -1
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        let mid = inlineTime(app) ?? -1
        note("\(kind) : barre touchée au milieu : \(before) s → \(mid) s")
        XCTAssertTrue(mid >= 150 && mid <= 200, "\(kind) : un toucher au milieu de la barre va vers 3:00 (\(before) s → \(mid) s)")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        sleep(2)
        let late = inlineTime(app) ?? -1
        note("\(kind) : barre glissée jusqu'aux 3/4 : \(mid) s → \(late) s")
        XCTAssertTrue(late >= 240 && late <= 290, "\(kind) : glisser jusqu'aux 3/4 va vers 4:30 (\(mid) s → \(late) s)")
        XCTAssertEqual(playPause.label, "Lecture", "\(kind) : toujours en pause après le déplacement")
        shot("integre-\(kind)-5-deplacement")

        // 5. Options: audio and subtitles (the full-screen menus).
        let options = app.buttons["inline-options"]
        XCTAssertTrue(options.exists, "\(kind) : bouton des options")
        options.tap()
        let everything = app.descendants(matching: .any)
        let audio = everything["Audio"], subs = everything["Sous-titres"], off = app.buttons["Désactivé"]
        XCTAssertTrue(audio.waitForExistence(timeout: 4) || subs.exists, "\(kind) : le menu montre Audio / Sous-titres")
        XCTAssertTrue(off.exists || subs.exists, "\(kind) : choix des sous-titres (Désactivé)")
        shot("integre-\(kind)-6-options")
        // Close the menu with a touch outside it (the title bar: harmless if the menu is already closed).
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.065)).tap()
        sleep(1)

        // 6. Double touch: full screen at the same position, still paused, controls as they were (no single touch).
        if !playPause.exists { onVideo(app).tap(); _ = playPause.waitForExistence(timeout: 3) }
        let atDouble = inlineTime(app) ?? -1
        XCTAssertTrue(playPause.exists, "\(kind) : commandes affichées avant le double toucher")
        onVideo(app).doubleTap()
        let gestures = app.otherElements["player-gestures"]
        XCTAssertTrue(gestures.waitForExistence(timeout: 6), "\(kind) : double toucher = plein écran")
        sleep(2)
        let fullShownAtOnce = app.staticTexts["player-time"].exists
        XCTAssertTrue(fullShownAtOnce, "\(kind) : commandes toujours affichées (le toucher simple n'a pas été pris)")
        let inFull = fullTime(app) ?? -2
        XCTAssertEqual(inFull, atDouble, "\(kind) : le plein écran reprend à la même position")
        let fullPlay = app.buttons["player-playpause"]
        XCTAssertEqual(fullPlay.label, "Lecture", "\(kind) : toujours en pause en plein écran")
        shot("integre-\(kind)-7-plein-ecran")

        // 7. In full screen: move to 1/4 (about 1:30), then « Retour »: the page shows the video at that position.
        let fullBar = app.otherElements["seek-bar"]
        if fullBar.exists {
            fullBar.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            sleep(2)
        }
        let leaving = fullTime(app) ?? -3
        note("\(kind) : plein écran, barre touchée au quart : \(inFull) s → \(leaving) s")
        XCTAssertTrue(leaving >= 70 && leaving <= 110, "\(kind) : déplacement en plein écran vers 1:30 (\(leaving) s)")
        let back = app.buttons["Retour"]
        if !back.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(back.waitForExistence(timeout: 3), "\(kind) : bouton Retour du plein écran")
        back.tap()
        XCTAssertTrue(video.waitForExistence(timeout: 8), "\(kind) : retour au lecteur de la page")
        XCTAssertFalse(gestures.exists, "\(kind) : plein écran fermé")
        sleep(2)
        let returned = inlineTime(app) ?? -4
        XCTAssertEqual(returned, leaving, "\(kind) : la page reprend à la position du plein écran")
        XCTAssertEqual(playPause.label, "Lecture", "\(kind) : toujours en pause dans la page")
        shot("integre-\(kind)-8-retour-page")

        // 8. Play again in the page: the time moves on (the video view is back in the page).
        playPause.tap()
        sleep(5)
        let after = inlineTime(app) ?? -5
        XCTAssertGreaterThan(after, returned, "\(kind) : la lecture repart dans la page après le plein écran")
        shot("integre-\(kind)-9-lecture-reprise")
    }

    // MARK: tests

    /// Film 5038 (6 min HLS).
    func testFilmInline() {
        let app = launch(["-PTScreen", "movie", "-PTDemoItem", "mv:5038"])
        runInline(app, kind: "film")
        // ✕ stops the video; the page offers to resume where it stopped.
        let close = app.buttons["inline-close"]
        if !close.exists { onVideo(app).tap(); _ = close.waitForExistence(timeout: 3) }
        close.tap()
        sleep(1)
        XCTAssertFalse(app.otherElements["inline-player"].exists, "film : ✕ arrête la lecture dans la page")
        XCTAssertTrue(app.buttons["page-play"].label.hasPrefix("Reprendre à"), "film : la page propose de reprendre (\(app.buttons["page-play"].label))")
        shot("integre-film-10-arret")
    }

    /// Episode 1 of « Brigade du Lagon » (6 min HLS), then ⏭ in the page: episode 2 in the same player.
    func testEpisodeInline() {
        let app = launch(["-PTScreen", "seriesdetail"])
        runInline(app, kind: "episode")
        let title = app.staticTexts["inline-title"]
        let next = app.buttons["inline-next"]
        if !next.exists { onVideo(app).tap(); _ = next.waitForExistence(timeout: 3) }
        let firstTitle = title.exists ? title.label : ""
        XCTAssertTrue(next.exists && next.isEnabled, "épisode : bouton ⏭ dans la page")
        next.tap()
        sleep(3)
        if !title.exists { onVideo(app).tap(); _ = title.waitForExistence(timeout: 3) }
        note("épisode : ⏭ « \(firstTitle) » → « \(title.exists ? title.label : "?") »")
        XCTAssertNotEqual(title.label, firstTitle, "épisode : ⏭ passe à l'épisode suivant dans la page")
        XCTAssertTrue(app.otherElements["inline-player"].exists, "épisode : toujours dans la page")
        shot("integre-episode-10-suivant")
    }
}
