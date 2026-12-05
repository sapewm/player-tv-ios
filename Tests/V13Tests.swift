import AVFoundation
import MobileVLCKit
import UIKit
import XCTest
@testable import PlayerTV

/// v1.3: downloads (names, sizes, one-language rewrite, speed limit and Range resume against the fake server),
/// guide, trailer, categories and PIN, reconnection, picture format, gesture edges.
final class DownloadRulesTests: XCTestCase {
    func testFileNames() {
        XCTAssertEqual(DownloadManager.movieFileName("Le Film: Partie 1", ext: "MKV"), "Le Film Partie 1.mkv")
        XCTAssertEqual(DownloadManager.movieFileName("Sans extension", ext: ""), "Sans extension.mp4")
        XCTAssertEqual(DownloadManager.episodeFileName(series: "Brigade du Lagon", season: 1, number: "2", title: "Le Retour", ext: "mp4"),
                       "Brigade du Lagon - S01E02 - Le Retour.mp4")
        XCTAssertEqual(DownloadManager.episodeFileName(series: "A/B", season: 12, number: "3", title: "", ext: "mkv"),
                       "A B - S12E03.mkv")
    }

    func testEntriesFromCatalogue() {
        let m = MediaItem(id: "mv:5001", name: "Le Dernier Convoi", url: "http://127.0.0.1:8099/movie/demo/demo/5001.mp4", kind: .movie)
        let e = DownloadManager.entry(movie: m)
        XCTAssertEqual(e.fileName, "Le Dernier Convoi.mp4")
        XCTAssertEqual(e.ext, "mp4")
        let sr = Series(id: "8001", name: "Brigade du Lagon")
        let eps = [Episode(id: "800111", title: "S1E1 · Pilote", url: "http://127.0.0.1:8099/series/demo/demo/800111.mkv",
                           season: 1, ext: "mkv", num: "1", rawTitle: "Pilote")]
        let list = DownloadManager.entries(series: sr, episodes: eps)
        XCTAssertEqual(list.first?.id, "ep:800111")
        XCTAssertEqual(list.first?.fileName, "Brigade du Lagon - S01E01 - Pilote.mkv")
        XCTAssertEqual(list.first?.seriesId, "8001")
    }

    func testSizesAndSpace() {
        XCTAssertEqual(DownloadManager.totalFromContentRange("bytes 0-99/1234"), 1234)
        XCTAssertNil(DownloadManager.totalFromContentRange("bytes */*"))
        XCTAssertNil(DownloadManager.totalFromContentRange(nil))
        XCTAssertEqual(DownloadManager.estimate(bytes: 3_000_000, limit: 1), 3)
        XCTAssertNil(DownloadManager.estimate(bytes: 3_000_000, limit: 0), "illimitée : pas d'estimation")
        XCTAssertEqual(DownloadManager.spaceNeeded(100, ext: "mp4"), 200, "un mp4 peut être réécrit : deux fois la place")
        XCTAssertEqual(DownloadManager.spaceNeeded(100, ext: "mkv"), 100)
        let t = Tx(lang: "fr")
        XCTAssertEqual(t.mbps(1), "1 Mo/s")
        XCTAssertEqual(Tx(lang: "en").mbps(3), "3 MB/s")
        XCTAssertEqual(t.size(12_300_000), "12,3 Mo")
        XCTAssertEqual(t.duration(4 * 3600 + 5 * 60), "4 h 05")
    }

    func testLanguageCodes() {
        XCTAssertTrue(DownloadManager.languageMatches(code: "fra", tag: nil, want: "fr"))
        XCTAssertTrue(DownloadManager.languageMatches(code: nil, tag: "fr-FR", want: "fr"))
        XCTAssertTrue(DownloadManager.languageMatches(code: "eng", tag: nil, want: "en"))
        XCTAssertFalse(DownloadManager.languageMatches(code: "eng", tag: nil, want: "fr"))
        XCTAssertFalse(DownloadManager.languageMatches(code: "fra", tag: nil, want: ""))
    }

    /// lang.mp4 has two audio tracks (fra, eng): the rewrite keeps only the French one, without re-encoding.
    func testKeepOneAudioLanguage() async throws {
        let src = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "lang", withExtension: "mp4"))
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lang-\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: src, to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let before = try await AVURLAsset(url: tmp).loadTracks(withMediaType: .audio)
        XCTAssertEqual(before.count, 2)
        let r = await DownloadManager.keepOneAudio(tmp, lang: "fr")
        guard case .rewritten(let out, let note) = r else { return XCTFail("pas réécrit : \(r)") }
        defer { try? FileManager.default.removeItem(at: out) }
        print("Réécriture : \(note)")
        let asset = AVURLAsset(url: out)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(audio.count, 1, "une seule langue audio")
        XCTAssertEqual(video.count, 1)
        let code = try await audio[0].load(.languageCode)
        XCTAssertTrue(DownloadManager.languageMatches(code: code, tag: nil, want: "fr"), "langue gardée : \(code ?? "?")")
        let d = try await asset.load(.duration).seconds
        XCTAssertGreaterThan(d, 5)
        // Auto (no language chosen): the file's default track is kept (the first enabled one, French here).
        let auto = await DownloadManager.keepOneAudio(tmp, lang: "")
        guard case .rewritten(let out2, let note2) = auto else { return XCTFail("Auto : pas réécrit : \(auto)") }
        defer { try? FileManager.default.removeItem(at: out2) }
        print("Réécriture (Auto) : \(note2)")
        let audio2 = try await AVURLAsset(url: out2).loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio2.count, 1, "Auto : une seule langue audio")
        // A language the file does not have: kept whole.
        if case .rewritten = await DownloadManager.keepOneAudio(tmp, lang: "de") { XCTFail("pas d'allemand : fichier entier") }
    }
}

/// Speed limit and Range resume, against tools/fake_xtream.py on port 8099 (started by the CI before the tests).
final class ThrottleTests: XCTestCase {
    private let base = "http://127.0.0.1:8099"

    private func serverUp() async -> Bool {
        guard let url = URL(string: base + "/__stats") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        return ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode == 200
    }

    func testSpeedLimitAndRangeResume() async throws {
        guard await serverUp() else { throw XCTSkip("faux serveur absent sur 8099") }
        let url = try XCTUnwrap(URL(string: base + "/movie/demo/demo/5003.mp4"))
        let part = FileManager.default.temporaryDirectory.appendingPathComponent("throttle-\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: part) }

        // 1) 1 Mo/s for 5 s: about 5 to 6 Mo (pieces of 2 s), not the whole 12 Mo file.
        let rate = 1_000_000.0
        let f1 = ThrottledFetcher(url: url, offset: 0, part: part, rate: rate, allowExpensive: true)
        let gotResponse = expectation(description: "réponse")
        let box = Box()
        f1.onResponse = { status, total, isRange in box.status = status; box.total = total; box.range = isRange; gotResponse.fulfill() }
        f1.onProgress = { n in box.received = n }
        f1.onFinish = { err, _ in box.finished = true; box.error = err }
        let t0 = Date()
        f1.start()
        await fulfillment(of: [gotResponse], timeout: 10)
        try await Task.sleep(nanoseconds: 5_000_000_000)
        f1.stop()
        try await Task.sleep(nanoseconds: 300_000_000)
        let secs = Date().timeIntervalSince(t0)
        let size1 = DownloadManager.fileSize(part)
        let measured = Double(size1) / secs
        print(String(format: "Débit limité à 1 Mo/s : %lld octets en %.2f s = %.2f Mo/s (total annoncé %lld)", size1, secs, measured / 1e6, box.total))
        XCTAssertEqual(box.status, 206, "demandé par morceaux (HTTP Range)")
        XCTAssertFalse(box.range, "départ à 0 : pas une reprise")
        XCTAssertGreaterThan(box.total, 10_000_000, "fichier rembourré à 12 Mo par le faux serveur")
        XCTAssertFalse(box.finished, "arrêté avant la fin")
        XCTAssertGreaterThan(measured, rate * 0.6)
        XCTAssertLessThan(measured, rate * 1.35, "la limite de débit est tenue")

        // 2) Resume with Range from where it stopped, unlimited: the file is complete and identical in size.
        let f2 = ThrottledFetcher(url: url, offset: size1, part: part, rate: 500_000_000, allowExpensive: true)
        let done = expectation(description: "fin")
        let box2 = Box()
        f2.onResponse = { status, total, isRange in box2.status = status; box2.total = total; box2.range = isRange }
        f2.onFinish = { err, _ in box2.error = err; done.fulfill() }
        f2.start()
        await fulfillment(of: [done], timeout: 60)
        XCTAssertNil(box2.error)
        XCTAssertEqual(box2.status, 206, "reprise HTTP Range")
        XCTAssertTrue(box2.range)
        XCTAssertEqual(box2.total, box.total)
        XCTAssertEqual(DownloadManager.fileSize(part), box.total, "fichier complet après la reprise")
    }

    private final class Box: @unchecked Sendable {
        var status = 0, total: Int64 = 0, range = false, received: Int64 = 0, finished = false
        var error: String?
    }
}

final class GuideAndTrailerTests: XCTestCase {
    func testShortEPGInBase64() {
        let t1 = Data("Journal de 20 h".utf8).base64EncodedString()
        let t2 = Data("Météo".utf8).base64EncodedString()
        let json = """
        {"epg_listings":[
          {"title":"\(t2)","start_timestamp":"1700001800","stop_timestamp":"1700003600"},
          {"title":"\(t1)","start_timestamp":"1700000000","stop_timestamp":"1700001800"},
          {"title":"","start_timestamp":"1700003600","stop_timestamp":"1700005400"}
        ]}
        """
        let list = Xtream.shortEPG(Data(json.utf8))
        XCTAssertEqual(list.map(\.title), ["Journal de 20 h", "Météo"], "titres décodés, triés, vides ignorés")
        XCTAssertEqual(list[0].start.timeIntervalSince1970, 1_700_000_000)
        let dated = Xtream.shortEPG(Data(#"{"epg_listings":[{"title":"Direct","start":"2026-12-05 10:00:00","end":"2026-12-05 10:30:00"}]}"#.utf8))
        XCTAssertEqual(dated.first?.title, "Direct")
        XCTAssertEqual(dated.first.map { $0.end.timeIntervalSince($0.start) }, 1800)
    }

    func testTrailerAddress() {
        XCTAssertEqual(Xtream.trailerURL("aqz-KE-bpKQ")?.host, "www.youtube.com")
        XCTAssertEqual(Xtream.trailerURL("aqz-KE-bpKQ")?.query, "v=aqz-KE-bpKQ")
        XCTAssertNil(Xtream.trailerURL(""))
        let info = Xtream.vodInfo(Data(#"{"info":{"plot":"Un résumé","youtube_trailer":"aqz-KE-bpKQ"}}"#.utf8))
        XCTAssertEqual(info.plot, "Un résumé")
        XCTAssertEqual(info.trailer, "aqz-KE-bpKQ")
        XCTAssertNil(Xtream.vodInfo(Data(#"{"info":{"plot":"x","youtube_trailer":""}}"#.utf8)).trailer, "pas de bouton sans bande-annonce")
    }
}

final class CategoryAndPinTests: XCTestCase {
    func testAdultNames() {
        XCTAssertTrue(AppModel.isAdult("XXX Films"))
        XCTAssertTrue(AppModel.isAdult("Adulte +18"))
        XCTAssertTrue(AppModel.isAdult("For Adults"))
        XCTAssertFalse(AppModel.isAdult("Documentaires"))
    }

    func testPinHash() {
        XCTAssertEqual(AppModel.pinHash("1234"), AppModel.pinHash("1234"))
        XCTAssertNotEqual(AppModel.pinHash("1234"), AppModel.pinHash("4321"))
        XCTAssertFalse(AppModel.pinHash("1234").contains("1234"), "le code n'est pas gardé en clair")
    }

    func testHiddenCategoriesLeaveTheLists() {
        let items = [MediaItem(id: "mv:1", name: "A", url: "", categoryId: "10", kind: .movie),
                     MediaItem(id: "mv:2", name: "B", url: "", categoryId: "12", kind: .movie)]
        let cat = Catalog(categories: [Category(id: "10", name: "Action"), Category(id: "12", name: "XXX")], items: items)
        XCTAssertEqual(ItemsScreen.filter(cat, sel: .all, query: "", sort: 0, recent: [], favs: [], excluded: ["12"]).map(\.id), ["mv:1"])
        XCTAssertEqual(ItemsScreen.filter(cat, sel: .all, query: "b", sort: 0, recent: [], favs: [], excluded: ["12"]).count, 0, "ni dans la recherche")
        XCTAssertEqual(ItemsScreen.filter(cat, sel: .all, query: "", sort: 0, recent: [], favs: []).count, 2)
    }
}

final class PlayerRulesTests: XCTestCase {
    @MainActor func testReconnectionIsCapped() {
        XCTAssertEqual(PlayerController.maxReconnects, 5)
        XCTAssertEqual(PlayerController.reconnectDelays, [2, 5, 10, 30, 30])
    }

    @MainActor func testPictureFormats() {
        let box = CGRect(x: 0, y: 0, width: 1600, height: 900)   // 16:9 screen
        let fourThree = CGSize(width: 640, height: 480)
        XCTAssertEqual(VideoContainer.frame(for: "fit", video: fourThree, in: box), box)
        let fill = VideoContainer.frame(for: "fill", video: fourThree, in: box)
        XCTAssertEqual(fill.width, 1600, accuracy: 0.5)
        XCTAssertEqual(fill.height, 1200, accuracy: 0.5, "remplir : l'image dépasse en haut et en bas")
        let forced = VideoContainer.frame(for: "4:3", video: CGSize(width: 1920, height: 1080), in: box)
        XCTAssertEqual(forced.width / forced.height, 4.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(forced.height, 900, accuracy: 0.5)
        let wide = VideoContainer.frame(for: "16:9", video: fourThree, in: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        XCTAssertEqual(wide.height, 562.5, accuracy: 0.5)
        XCTAssertGreaterThan(VideoContainer.frame(for: "zoom", video: CGSize(width: 1600, height: 900), in: box).width, 1600)
    }

    @MainActor func testNoGestureStartsOnTheEdges() {
        let size = CGSize(width: 800, height: 400)
        XCTAssertTrue(GestureView.onEdge(CGPoint(x: 10, y: 200), in: size))
        XCTAssertTrue(GestureView.onEdge(CGPoint(x: 790, y: 200), in: size))
        XCTAssertTrue(GestureView.onEdge(CGPoint(x: 400, y: 20), in: size))
        XCTAssertTrue(GestureView.onEdge(CGPoint(x: 400, y: 380), in: size))
        XCTAssertFalse(GestureView.onEdge(CGPoint(x: 400, y: 200), in: size))
    }
}

/// The VLC player accepts the subtitle-style options (an unknown option must not stop the playback).
final class VLCZOptionsTests: XCTestCase {   // runs after VLCPlaybackTests
    @MainActor func testPlayerWithSubtitleOptionsPlays() throws {
        for size in 0...3 {
            XCTAssertFalse(Engines.vlcOptions(size: size, background: 2).isEmpty)
        }
        XCTAssertTrue(Engines.make(vlc: true, subtitles: (3, 2)).supportsSubtitleDelay, "VLC : décalage des sous-titres disponible")
        XCTAssertFalse(Engines.make(vlc: false).supportsSubtitleDelay, "AVPlayer : pas de décalage")
        // The same media options as VLCEngine.start, on a player released at the end (as in VLCPlaybackTests).
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample", withExtension: "mkv"))
        let player = VLCMediaPlayer()
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        player.drawable = view
        let media = VLCMedia(url: url)
        for o in Engines.vlcOptions(size: 3, background: 2) { media.addOption(":" + o.dropFirst(2)) }
        player.media = media
        player.play()
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline && player.time.intValue < 1500 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let ms = player.time.intValue
        player.stop()
        XCTAssertGreaterThan(ms, 1000, "lecture avec les options de style des sous-titres")
    }
}
