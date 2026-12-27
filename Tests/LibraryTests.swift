import MediaPlayer
import XCTest
@testable import Vinyl

final class LibraryTests: XCTestCase {
    func testSummaryFormatting() {
        XCTAssertEqual(LibraryFormat.summary(count: 1, seconds: 30), "1 song")
        XCTAssertEqual(LibraryFormat.summary(count: 10, seconds: 2_400), "10 songs · 40 min")
        XCTAssertEqual(LibraryFormat.summary(count: 20, seconds: 3_900), "20 songs · 1 hr 5 min")
    }

    func testClock() {
        XCTAssertEqual(LibraryFormat.clock(0), "0:00")
        XCTAssertEqual(LibraryFormat.clock(65.9), "1:05")
        XCTAssertEqual(LibraryFormat.clock(.nan), "0:00")
    }

    func testRepeatCycle() {
        XCTAssertEqual(LibraryFormat.nextRepeat(.none), .all)
        XCTAssertEqual(LibraryFormat.nextRepeat(.all), .one)
        XCTAssertEqual(LibraryFormat.nextRepeat(.one), .none)
    }

    func testSearchMatchingIgnoresCaseAndAccents() {
        XCTAssertTrue(LibraryFormat.matches("Beyoncé", "beyonce"))
        XCTAssertTrue(LibraryFormat.matches("Moonlit Floor", "FLOOR"))
        XCTAssertFalse(LibraryFormat.matches(nil, "x"))
    }

    func testCatalogDecoding() throws {
        let json = """
        {"resultCount":2,"results":[
          {"wrapperType":"track","trackId":42,"collectionId":7,"trackName":"Song","artistName":"Artist",
           "artworkUrl100":"https://x/y/100x100bb.jpg","trackTimeMillis":183000},
          {"wrapperType":"collection","collectionId":7,"collectionName":"Album","artistName":"Artist",
           "releaseDate":"2021-05-01T07:00:00Z"}]}
        """
        let items = try CatalogClient.decode(Data(json.utf8))
        XCTAssertEqual(items.count, 2)
        XCTAssertTrue(items[0].isTrack)
        XCTAssertEqual(items[0].duration, 183)
        XCTAssertEqual(items[0].artwork(pixels: 300)?.absoluteString, "https://x/y/300x300bb.jpg")
        XCTAssertEqual(items[1].title, "Album")
        XCTAssertEqual(items[1].year, "2021")
        XCTAssertNotEqual(items[0].id, items[1].id)
    }

    func testSnapshotPositionExtrapolation() {
        let now = Date()
        let snap = NowPlayingSnapshot(trackID: "am:1", title: "t", artist: "a", album: "b", albumKey: "k",
                                      source: "Apple Music", device: nil, isPlaying: true, position: 10,
                                      positionDate: now, duration: 100, artwork: nil, vinylStyle: nil, widgetSpin: nil)
        XCTAssertEqual(snap.position(at: now.addingTimeInterval(5)), 15, accuracy: 0.01)
        XCTAssertEqual(snap.position(at: now.addingTimeInterval(500)), 100, accuracy: 0.01)
        XCTAssertFalse(snap.isCurrent(at: now.addingTimeInterval(500)))
    }

    func testPlayerSnapshotCloseness() {
        let track = Track(id: "am:1", title: "t", artist: "a", album: "b", duration: 100, source: .appleMusic)
        let a = PlayerSnapshot(track: track, state: .paused, position: 5, positionDate: Date(), device: nil)
        var b = a; b.position = 5.4
        XCTAssertTrue(a.isClose(to: b))
        b.state = .playing
        XCTAssertFalse(a.isClose(to: b))
    }
}

final class SwipeTests: XCTestCase {
    func testSwipeProgressClamps() {
        XCTAssertEqual(SceneSwipe(offset: 0, width: 400).progress, 0)
        XCTAssertEqual(SceneSwipe(offset: -200, width: 400).progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(SceneSwipe(offset: 900, width: 400).progress, 1)
    }
}

final class CrateSortTests: XCTestCase {
    private func item(_ title: String, added: Double?, played: Double?) -> CrateItem {
        CrateItem(id: title, title: title, artist: "A", cover: .remote(nil), uri: nil,
                  added: added.map { Date(timeIntervalSince1970: $0) },
                  played: played.map { Date(timeIntervalSince1970: $0) })
    }

    func testAlphabetical() {
        let items = [item("b", added: 1, played: nil), item("A", added: 2, played: nil), item("c", added: 3, played: nil)]
        XCTAssertEqual(CrateSort.alphabetical.sorted(items).map(\.title), ["A", "b", "c"])
    }

    func testLastAddedNewestFirst() {
        let items = [item("old", added: 1, played: nil), item("new", added: 9, played: nil), item("none", added: nil, played: nil)]
        XCTAssertEqual(CrateSort.added.sorted(items).map(\.title), ["new", "old", "none"])
    }

    func testHistoryPlayedFirstThenUnplayedByLastAdded() {
        let items = [
            item("unplayedOld", added: 1, played: nil),
            item("playedEarly", added: 5, played: 10),
            item("unplayedNew", added: 8, played: nil),
            item("playedLate", added: 2, played: 20),
        ]
        XCTAssertEqual(CrateSort.history.sorted(items).map(\.title),
                       ["playedLate", "playedEarly", "unplayedNew", "unplayedOld"])
    }
}
