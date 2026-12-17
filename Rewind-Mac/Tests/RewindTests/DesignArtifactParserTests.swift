import XCTest
@testable import Rewind

// Unit tests for DesignArtifactParser: the streaming extractor that pulls
// <rewind-artifact path="site/..."> ... </rewind-artifact> blocks out of model text
// deltas. Focus areas: chunk boundaries that split tags mid-stream, multiple
// files in one stream, traversal-path rejection, and clean passthrough.
final class DesignArtifactParserTests: XCTestCase {

    // MARK: - Harness

    private func run(_ chunks: [String]) -> [DesignArtifactEvent] {
        let parser = DesignArtifactParser()
        var out: [DesignArtifactEvent] = []
        for chunk in chunks { out += parser.parse(chunk) }
        out += parser.finish()
        return out
    }

    private func passthrough(_ events: [DesignArtifactEvent]) -> String {
        events.compactMap {
            if case .passthroughText(let t) = $0 { return t } else { return nil }
        }.joined()
    }

    private func completedFiles(_ events: [DesignArtifactEvent]) -> [(path: String, text: String)] {
        events.compactMap {
            if case .fileCompleted(let p, let f) = $0 { return (p, f) } else { return nil }
        }
    }

    private func startedPaths(_ events: [DesignArtifactEvent]) -> [String] {
        events.compactMap {
            if case .fileStarted(let p) = $0 { return p } else { return nil }
        }
    }

    private func chunkedFullText(_ events: [DesignArtifactEvent], path: String) -> String {
        events.compactMap {
            if case .fileChunk(let p, let t) = $0, p == path { return t } else { return nil }
        }.joined()
    }

    // MARK: - Passthrough only

    func testPlainTextIsAllPassthrough() {
        let events = run(["Here is some ", "plain prose with no artifacts."])
        XCTAssertEqual(passthrough(events), "Here is some plain prose with no artifacts.")
        XCTAssertTrue(completedFiles(events).isEmpty)
    }

    func testLiteralLessThanStaysPassthrough() {
        // A "<" that never becomes an artifact tag must survive as prose.
        let events = run(["price < $50 and a < b"])
        XCTAssertEqual(passthrough(events), "price < $50 and a < b")
        XCTAssertTrue(completedFiles(events).isEmpty)
    }

    // MARK: - Single clean file

    func testSingleFileWholeChunk() {
        let stream = "Building it.\n<rewind-artifact path=\"site/index.html\"><h1>Hi</h1></rewind-artifact>\nDone."
        let events = run([stream])
        XCTAssertEqual(startedPaths(events), ["site/index.html"])
        let files = completedFiles(events)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.path, "site/index.html")
        XCTAssertEqual(files.first?.text, "<h1>Hi</h1>")
        // Prose before and after the block survives.
        XCTAssertEqual(passthrough(events), "Building it.\n\nDone.")
        // fileChunk pieces reassemble to the same content.
        XCTAssertEqual(chunkedFullText(events, path: "site/index.html"), "<h1>Hi</h1>")
    }

    // MARK: - Chunk boundaries

    func testOneCharacterAtATime() {
        // The most brutal chunking: every single character is its own delta.
        // Tags, path, and content are all split at every boundary.
        let stream = "pre <rewind-artifact path=\"site/app.js\">console.log(1);</rewind-artifact> post"
        let chunks = stream.map { String($0) }
        let events = run(chunks)
        let files = completedFiles(events)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.path, "site/app.js")
        XCTAssertEqual(files.first?.text, "console.log(1);")
        XCTAssertEqual(passthrough(events), "pre  post")
    }

    func testCloseTagSplitAcrossChunks() {
        // The close tag is split as "</rewind-" | "artifact>". The parser must
        // hold the partial back and never emit it as content.
        let events = run([
            "<rewind-artifact path=\"site/index.html\">body</rewind-",
            "artifact>tail"
        ])
        let files = completedFiles(events)
        XCTAssertEqual(files.first?.path, "site/index.html")
        XCTAssertEqual(files.first?.text, "body")
        XCTAssertEqual(passthrough(events), "tail")
    }

    func testOpenTagSplitAcrossChunks() {
        let events = run([
            "<rewind-art",
            "ifact path=\"site/styles",
            ".css\">.a{color:red}</rewind-artifact>"
        ])
        let files = completedFiles(events)
        XCTAssertEqual(files.first?.path, "site/styles.css")
        XCTAssertEqual(files.first?.text, ".a{color:red}")
    }

    // MARK: - Multiple files

    func testMultipleFilesBackToBack() {
        let stream = "<rewind-artifact path=\"site/index.html\">A</rewind-artifact>"
            + "middle"
            + "<rewind-artifact path=\"site/app.js\">B</rewind-artifact>"
        let events = run([stream])
        let files = completedFiles(events)
        XCTAssertEqual(files.count, 2)
        XCTAssertEqual(files[0].path, "site/index.html")
        XCTAssertEqual(files[0].text, "A")
        XCTAssertEqual(files[1].path, "site/app.js")
        XCTAssertEqual(files[1].text, "B")
        XCTAssertEqual(passthrough(events), "middle")
    }

    // MARK: - Traversal / bad path rejection

    func testTraversalPathRejected() {
        let events = run(["<rewind-artifact path=\"site/../secret.txt\">STEAL</rewind-artifact>"])
        // No file events, and the swallowed content never leaks into passthrough.
        XCTAssertTrue(completedFiles(events).isEmpty)
        XCTAssertTrue(startedPaths(events).isEmpty)
        XCTAssertFalse(passthrough(events).contains("STEAL"))
    }

    func testAbsoluteAndOutsideSitePathsRejected() {
        let abs = run(["<rewind-artifact path=\"/etc/passwd\">X</rewind-artifact>"])
        XCTAssertTrue(completedFiles(abs).isEmpty)

        let outside = run(["<rewind-artifact path=\"assets/x.js\">X</rewind-artifact>"])
        XCTAssertTrue(completedFiles(outside).isEmpty)

        // A valid path following a rejected one still works (state recovers).
        let mixed = run([
            "<rewind-artifact path=\"../evil\">NO</rewind-artifact>",
            "<rewind-artifact path=\"site/ok.html\">YES</rewind-artifact>"
        ])
        let files = completedFiles(mixed)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.path, "site/ok.html")
        XCTAssertEqual(files.first?.text, "YES")
    }

    func testValidatePathRules() {
        XCTAssertEqual(DesignArtifactParser.validate(path: "site/index.html"), "site/index.html")
        XCTAssertEqual(DesignArtifactParser.validate(path: "site/css/app.css"), "site/css/app.css")
        XCTAssertNil(DesignArtifactParser.validate(path: "site/../x"))
        XCTAssertNil(DesignArtifactParser.validate(path: "/site/x"))
        XCTAssertNil(DesignArtifactParser.validate(path: "notsite/x"))
        XCTAssertNil(DesignArtifactParser.validate(path: "site/"))
        XCTAssertNil(DesignArtifactParser.validate(path: "site//x"))
        XCTAssertNil(DesignArtifactParser.validate(path: ""))
    }

    // MARK: - Truncated stream

    func testUnterminatedArtifactSalvagesContent() {
        // Stream ends before the close tag. finish() should salvage the bytes
        // as a completed file so a truncated-but-usable draft still lands.
        let events = run(["<rewind-artifact path=\"site/index.html\">partial content"])
        let files = completedFiles(events)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.text, "partial content")
    }
}
