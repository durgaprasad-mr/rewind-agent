import XCTest
@testable import Rewind
import RewindSetupCore

/// Wave 28: `rewind next` sends a person with an expired Claude sign-in to
/// `rewind open agents`. The name must open a real surface, or the answer is a dead end.
@MainActor
final class SignInDoorTests: XCTestCase {
    func test_theCommandNextPrintsOpensARealSurface() throws {
        let command = ClaudeSignIn.nextAnswer(blocking: ["Agents"], list: { $0.joined() }).command
        let surface = try XCTUnwrap(command.split(separator: " ").last.map(String.init))
        XCTAssertTrue(command.hasPrefix("rewind open "))
        XCTAssertEqual(RewindControlTools.resolveSurface(surface)?.key, "agents")
    }
}
