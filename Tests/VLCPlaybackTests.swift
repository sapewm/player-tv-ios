import XCTest
import UIKit
import MobileVLCKit
@testable import PlayerTV

/// Plays the bundled clips through VLCKit: raw MPEG-TS (Xtream live) and MKV (many Xtream films) must decode.
final class VLCPlaybackTests: XCTestCase {
    private func play(_ ext: String) throws -> (Int32, CGSize) {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: ext))
        let player = VLCMediaPlayer()
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        player.drawable = view
        player.media = VLCMedia(url: url)
        player.play()
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline && player.time.intValue < 1500 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let result = (player.time.intValue, player.videoSize)
        player.stop()
        print("VLC \(ext): time=\(result.0) ms size=\(result.1)")
        return result
    }

    func testVersion() {
        XCTAssertFalse((Engines.vlcVersion ?? "").isEmpty)
        print("VLCKit version: \(Engines.vlcVersion ?? "?")")
    }

    func testTransportStreamPlays() throws {
        let (time, _) = try play("ts")
        XCTAssertGreaterThan(time, 1000)
    }

    func testMatroskaPlays() throws {
        let (time, _) = try play("mkv")
        XCTAssertGreaterThan(time, 1000)
    }
}
