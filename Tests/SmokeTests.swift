import XCTest
@testable import PlayerTV

final class SmokeTests: XCTestCase {
    func testVersionIsReadable() {
        XCTAssertFalse(AppInfo.version.isEmpty)
    }
}
