import XCTest
@testable import Rewind

@MainActor
final class RewindIdentityTests: XCTestCase {
    private var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    func testBundleUsesIndependentIdentityAndDeepLink() throws {
        let data = try Data(contentsOf: packageRoot.appendingPathComponent("Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, "io.github.durgaprasadmr.rewind")
        XCTAssertEqual(plist["CFBundleExecutable"] as? String, "Rewind")
        let types = try XCTUnwrap(plist["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(types.first?["CFBundleURLSchemes"] as? [String], ["rewind"])
        XCTAssertEqual(KeychainStore.service, "io.github.durgaprasadmr.rewind")
    }

    func testFirstRunAcceptsAStandardModelWithoutClaimingOwnership() throws {
        let model = try XCTUnwrap(Cookbook.catalog.first { $0.id == "llama3.2:3b" })
        XCTAssertEqual(ModelGate.recommendedLocal(model)?.id, model.id)
        let optional = try XCTUnwrap(Cookbook.catalog.first { $0.id == "gruxai.com/grux/grux-local:4b" })
        XCTAssertEqual(ModelGate.recommendedLocal(optional)?.id, "llama3.2:3b")
        let line = ModelGate.rewindLocalLine(model)
        XCTAssertTrue(line.contains("Ollama"))
        XCTAssertFalse(line.contains("trained for Rewind"))
    }
}
