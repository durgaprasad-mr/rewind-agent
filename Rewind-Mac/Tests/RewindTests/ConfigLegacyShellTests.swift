import XCTest
@testable import Rewind

/// `legacyShell` keeps the 240pt sidebar for one release. A fresh install and
/// an install that predates the key both get the panel, so the decode fallback
/// and the init default AGREE here, unlike `developerSurfacesUnlocked`.
final class ConfigLegacyShellTests: XCTestCase {
    func test_aFreshConfigUsesThePanel() {
        XCTAssertFalse(RewindConfig.default.legacyShell)
    }

    func test_aConfigWrittenBeforeTheKeyExistedUsesThePanel() throws {
        var full = try JSONSerialization.jsonObject(with: JSONEncoder().encode(RewindConfig.default)) as! [String: Any]
        full.removeValue(forKey: "legacyShell")
        let data = try JSONSerialization.data(withJSONObject: full)
        XCTAssertFalse(try JSONDecoder().decode(RewindConfig.self, from: data).legacyShell)
    }

    func test_theKeyRoundTrips() throws {
        var c = RewindConfig.default
        c.legacyShell = true
        let back = try JSONDecoder().decode(RewindConfig.self, from: JSONEncoder().encode(c))
        XCTAssertTrue(back.legacyShell)
    }
}
