import XCTest
@testable import RewindAgentCore

final class FactoryPrivacyTests: XCTestCase {

    func testCalendarWordInADiffIsAllowed() {
        let diff = "+++ b/Calendar/View.swift\n+let title = \"Calendar\"\n"
        XCTAssertEqual(FactoryPrivacy.check(diff: diff, scoreCommand: "bash factory/score.sh", env: [:]), .allow)
    }

    func testBannedPathIsRefused() {
        let diff = "+++ b/notes.md\n+see ~/.rewind/mail/inbox.json\n"
        let verdict = FactoryPrivacy.check(diff: diff, scoreCommand: "bash factory/score.sh", env: [:])
        guard case .refuse(let reason) = verdict else { return XCTFail("expected refuse") }
        XCTAssertEqual(reason, "banned-path")
        XCTAssertFalse(reason.contains("~/.rewind"))
    }

    func testLibraryCalendarsPathIsRefused() {
        let cmd = "cat ~/Library/Calendars/x.ics"
        guard case .refuse(let reason) = FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]) else {
            return XCTFail("expected refuse")
        }
        XCTAssertEqual(reason, "banned-path")
        XCTAssertFalse(reason.contains("Calendars"))
    }

    func testKeyShapedEnvIsRefused() {
        guard case .refuse(let reason) = FactoryPrivacy.check(diff: "", scoreCommand: "true", env: ["X": "sk-live-abc"]) else {
            return XCTFail("expected refuse")
        }
        XCTAssertEqual(reason, "key-shape")
        XCTAssertFalse(reason.contains("sk-"))
    }

    func testFactoryDirIsAllowed() {
        let diff = "+++ b/x\n+~/.rewind/factory/out\n"
        XCTAssertEqual(FactoryPrivacy.check(diff: diff, scoreCommand: "true", env: [:]), .allow)
    }

    /// One factory path on a line used to clear the whole line.
    func testFactoryPathBesidePrivatePathIsRefused() {
        let cmd = "cat ~/.rewind/factory/score.sh ~/.rewind/mail/inbox.json"
        XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .refuse("banned-path"))
    }

    func testTwoFactoryPathsOnOneLineAreAllowed() {
        let cmd = "cp ~/.rewind/factory/a.txt ~/.rewind/factory/b.txt"
        XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .allow)
    }

    /// The same tree spelled through the home variable or the home folder.
    func testExpandedRewindPathsAreRefused() {
        for cmd in ["cat $HOME/.rewind/mail/inbox.json",
                    "cat ${HOME}/.rewind/mail/inbox.json",
                    "cat /Users/someone/.rewind/mail/inbox.json",
                    "tar czf out.tgz ~/.rewind"] {
            XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .refuse("banned-path"), cmd)
        }
    }

    /// Any `..` in a blob that names the support tree is refused, however the
    /// path is spelled or split.
    func testTraversalNearTheSupportTreeIsRefused() {
        for cmd in ["cat ~/.rewind/factory/../mail/inbox.json",
                    "cd ~/.rewind/factory && cat ../mail/inbox.json",
                    "cat ~/.rewind/factory\\\n/../mail/inbox.json",
                    "cat ~/.rewind/factory\\\r\n/../mail/inbox.json",
                    "cd ~/.rewind/factory;cd ..;cat mail/inbox.json",
                    "cd ~/.rewind/factory && cd .. && cat mail/x",
                    "(cd ~/.rewind/factory; cd ..)"] {
            XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]),
                           .refuse("rewind-path-traversal"), cmd)
        }
    }

    func testTraversalWithoutTheSupportTreeIsAllowed() {
        let diff = "+++ b/Sources/A.swift\n+let up = \"../shared\"\n"
        XCTAssertEqual(FactoryPrivacy.check(diff: diff, scoreCommand: "bash factory/score.sh", env: [:]), .allow)
    }

    func testFactoryPathWithoutTraversalIsAllowed() {
        let diff = "+++ b/notes.md\n+out goes to ~/.rewind/factory/x\n"
        XCTAssertEqual(FactoryPrivacy.check(diff: diff, scoreCommand: "bash factory/score.sh", env: [:]), .allow)
    }

    /// `~name` is that person's home, and a quote may close the variable
    /// before the path goes on.
    func testTildeUserAndQuotedHomeAreRefused() {
        for cmd in ["cat ~someone/.rewind/mail/inbox.json",
                    "cat \"$HOME\"/.rewind/mail/inbox.json",
                    "cat \"${HOME}\"/.rewind/mail/inbox.json"] {
            XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .refuse("banned-path"), cmd)
        }
    }

    /// Quoting changes how the shell reads a word, not the path it names.
    func testQuotedAndEscapedSpellingsAreRefused() {
        for cmd in ["cat '/Users/someone'/.rewind/mail",
                    "cat '~someone'/.rewind/mail",
                    "cat \"$HOME\"'/.rewind/mail'",
                    "cat /Users/some\\ one/.rewind/mail",
                    "cat $'/Users/someone'/.rewind/mail",
                    "cat ~/.rewind/factory/a;cat ~/.rewind/mail",
                    "cat {~/.rewind/factory/a,~/.rewind/mail}"] {
            XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .refuse("banned-path"), cmd)
        }
        let diff = "+++ b/run.sh\n+~/.rewind/mail/inbox.json\n"
        XCTAssertEqual(FactoryPrivacy.check(diff: diff, scoreCommand: "true", env: [:]), .refuse("banned-path"))
    }

    /// A `~` in the middle of a word is not a home folder.
    func testTildeInsideAWordIsAllowed() {
        for cmd in ["curl example.com/~a/.rewind", "cat notes~/.rewind", "ls '/Users/someone'/.rewind/factory/out"] {
            XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .allow, cmd)
        }
    }

    func testExpandedFactoryPathsAreAllowed() {
        for cmd in ["ls $HOME/.rewind/factory/out", "ls /Users/someone/.rewind/factory/out", "ls ~/.rewind/factory",
                    "ls ~someone/.rewind/factory/out", "ls \"$HOME\"/.rewind/factory/out"] {
            XCTAssertEqual(FactoryPrivacy.check(diff: "", scoreCommand: cmd, env: [:]), .allow, cmd)
        }
    }
}
