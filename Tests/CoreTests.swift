import XCTest
@testable import PlayerTV

/// Parsers, log cleaning, resume rule and favourites. All data is invented.
final class M3UTests: XCTestCase {
    func testParsesGroupsLogosAndTitles() {
        let text = """
        #EXTM3U
        #EXTINF:-1 tvg-logo="http://127.0.0.1:8099/img/logo/1.png" group-title="Infos",Lagon Info
        http://127.0.0.1:8099/live/demo/demo/1.ts
        #EXTINF:-1 tvg-name="Sans titre" group-title="Sport, et plus",
        http://127.0.0.1:8099/live/demo/demo/2.ts
        #EXTINF:-1,Chaîne sans groupe
        http://127.0.0.1:8099/live/demo/demo/3.m3u8
        """
        let cat = M3U.parse(text)
        XCTAssertEqual(cat.items.count, 3)
        XCTAssertEqual(cat.items[0].name, "Lagon Info")
        XCTAssertEqual(cat.items[0].categoryName, "Infos")
        XCTAssertEqual(cat.items[0].logo, "http://127.0.0.1:8099/img/logo/1.png")
        XCTAssertEqual(cat.items[1].name, "Sans titre")
        XCTAssertEqual(cat.items[1].categoryName, "Sport, et plus")
        XCTAssertEqual(cat.items[2].categoryName, "Autres")
        XCTAssertEqual(cat.items[2].ext, "m3u8")
        XCTAssertEqual(cat.categories.map(\.name), ["Infos", "Sport, et plus", "Autres"])
    }

    /// The Android bug: two entries with the same URL had the same id. Here every id is unique and stable.
    func testDuplicateUrlsGetUniqueStableIds() {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title="A",Un
        http://127.0.0.1:8099/live/demo/demo/9.ts
        #EXTINF:-1 group-title="B",Deux
        http://127.0.0.1:8099/live/demo/demo/9.ts
        #EXTINF:-1 group-title="C",Trois
        http://127.0.0.1:8099/live/demo/demo/9.ts
        """
        let a = M3U.parse(text), b = M3U.parse(text)
        XCTAssertEqual(Set(a.items.map(\.id)).count, 3)
        XCTAssertEqual(a.items.map(\.id), b.items.map(\.id))
        XCTAssertTrue(a.items[1].id.hasSuffix("-2"))
        XCTAssertTrue(a.items[2].id.hasSuffix("-3"))
    }
}

final class XtreamTests: XCTestCase {
    private let cfg = SourceConfig(type: .xtream, name: "Démo", host: "http://127.0.0.1:8099", username: "demo", password: "demo")

    /// Servers send ids as numbers or strings, null categories, missing extensions: all must be accepted.
    func testLenientStreams() throws {
        let cats = #"[{"category_id":"1","category_name":"Infos"},{"category_id":2,"category_name":"Sport"}]"#.data(using: .utf8)!
        let streams = #"""
        [{"stream_id":101,"name":"Lagon Info","stream_icon":"","category_id":"1","added":"1700000000"},
         {"stream_id":"102","name":"Arena Démo","stream_icon":null,"category_id":2,"added":null},
         {"stream_id":103,"name":"Sans catégorie","category_id":null}]
        """#.data(using: .utf8)!
        let cat = try Xtream.liveCatalog(cfg, cats: cats, streams: streams)
        XCTAssertEqual(cat.items.map(\.id), ["xt:101", "xt:102", "xt:103"])
        XCTAssertEqual(cat.items[1].categoryName, "Sport")
        XCTAssertEqual(cat.items[0].added, 1_700_000_000)
        XCTAssertTrue(cat.items[0].url.hasSuffix("/live/demo/demo/101.m3u8"))
    }

    func testMovieExtensionFromServer() throws {
        let cats = #"[{"category_id":"10","category_name":"Action"}]"#.data(using: .utf8)!
        let streams = #"[{"stream_id":5001,"name":"Film","category_id":"10","container_extension":"mkv"}]"#.data(using: .utf8)!
        let cat = try Xtream.movieCatalog(cfg, cats: cats, streams: streams)
        XCTAssertEqual(cat.items.first?.ext, "mkv")
        XCTAssertTrue(cat.items.first?.url.hasSuffix("/movie/demo/demo/5001.mkv") ?? false)
    }

    func testEpisodesInNaturalOrder() {
        var eps: [String] = []
        for n in [10, 2, 1] {
            eps.append(#"{"id":"\#(n)","episode_num":\#(n),"title":"Épisode \#(n)","container_extension":"mp4"}"#)
        }
        let json = #"{"info":{"plot":"Résumé"},"episodes":{"2":[{"id":"201","episode_num":1,"title":"A"}],"1":[\#(eps.joined(separator: ","))]}}"#
        let info = Xtream.seriesInfo(cfg, json.data(using: .utf8)!)
        XCTAssertEqual(info.plot, "Résumé")
        XCTAssertEqual(info.episodes.map(\.id), ["1", "2", "10", "201"])
        XCTAssertEqual(info.episodes.last?.season, 2)
    }

    func testAccount() {
        let ok = Xtream.account(#"{"user_info":{"auth":1,"status":"Active","exp_date":"1900000000","max_connections":"1","active_cons":0}}"#.data(using: .utf8)!)
        XCTAssertTrue(ok.ok)
        XCTAssertEqual(ok.info.maxConnections, "1")
        XCTAssertNotNil(ok.info.expiry)
        XCTAssertFalse(Xtream.account(#"{"user_info":{"auth":0}}"#.data(using: .utf8)!).ok)
        XCTAssertFalse(Xtream.account(Data("<html>".utf8)).ok)
    }
}

final class LogTests: XCTestCase {
    func testSanitizeRemovesAddressesAndCredentials() {
        let line = "GET http://example.invalid:8080/live/someone/secret-demo/1.ts from 192.0.2.10:5000 by a.b@example.invalid user=someone"
        let clean = AppLog.sanitize(line, secrets: ["someone", "secret-demo"])
        XCTAssertFalse(clean.contains("example.invalid"))
        XCTAssertFalse(clean.contains("192.0.2.10"))
        XCTAssertFalse(clean.contains("someone"))
        XCTAssertFalse(clean.contains("secret-demo"))
        XCTAssertFalse(clean.contains("a.b@"))
    }
}

final class RulesTests: XCTestCase {
    func testResumeOnlyAwayFromStartAndEnd() {
        func p(_ pos: Int64, _ dur: Int64) -> PlaybackProgress { PlaybackProgress(id: "mv:1", pos: pos, dur: dur, updated: 0) }
        XCTAssertNil(AppModel.resumeSeconds(nil))
        XCTAssertNil(AppModel.resumeSeconds(p(5_000, 600_000)))         // 5 s: start again
        XCTAssertEqual(AppModel.resumeSeconds(p(120_000, 600_000)), 120)
        XCTAssertNil(AppModel.resumeSeconds(p(595_000, 600_000)))       // last 10 s: finished
        XCTAssertNil(AppModel.resumeSeconds(p(20_000, 0)))
    }

    func testFavouriteKindFromId() {
        XCTAssertEqual(FavItem.kind(of: "ep:1"), .episode)
        XCTAssertEqual(FavItem.kind(of: "sr:1"), .series)
        XCTAssertEqual(FavItem.kind(of: "mv:1"), .movie)
        XCTAssertEqual(FavItem.kind(of: "xt:1"), .live)
    }

    @MainActor func testFavouriteToggle() {
        let model = AppModel()
        let f = FavItem(id: "mv:test-\(UUID().uuidString)", name: "Film de test", url: "", kind: .movie)
        XCTAssertFalse(model.isFav(f.id))
        model.toggleFav(f)
        XCTAssertTrue(model.isFav(f.id))
        XCTAssertEqual(model.favorites.first?.id, f.id)
        model.removeFav(f.id)
        XCTAssertFalse(model.isFav(f.id))
    }

    func testNaturalOrderAndFolding() {
        XCTAssertTrue(NaturalOrder.compare("Épisode 2", "Épisode 10"))
        XCTAssertEqual(Fold.fold("Été À Noël"), Fold.fold("ete a noel"))
    }
}
