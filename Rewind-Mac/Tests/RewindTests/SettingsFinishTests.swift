import XCTest
@testable import Rewind

/// Audit 2026-10-13, item 6: Settings broke names mid-word at the 361pt pane
/// floor, said "Foundry" where the rest of the app says "Self-Upgrade", named a
/// model ("Haiku") in its copy, and drew its forms in a different grey.
final class SettingsFinishTests: XCTestCase {

    private var macRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func source(_ rel: String) throws -> String {
        try String(contentsOf: macRoot.appendingPathComponent(rel), encoding: .utf8)
    }

    func test_theNotificationCategoryIsSelfUpgrade() {
        XCTAssertEqual(TriageCategory.foundry.label, "Self-Upgrade")
        for c in TriageCategory.allCases {
            XCTAssertFalse(c.label.contains("Foundry"), c.label)
        }
    }

    func test_noModelNameInTheCopyPeopleReadWhenChoosingHowOftenRewindLooks() {
        for tier in RewindTier.allCases {
            for text in [tier.label, tier.architecture] {
                XCTAssertNil(text.range(of: "Haiku|Sonnet|Opus", options: .regularExpression), text)
            }
        }
    }

    func test_noModelNameInTheSettingsStrings() throws {
        for rel in ["Sources/Rewind/SettingsView.swift", "Sources/Rewind/Notifications/TriageMatrixView.swift"] {
            let lines = try source(rel).components(separatedBy: "\n").filter {
                let t = $0.trimmingCharacters(in: .whitespaces)
                return !t.hasPrefix("//") && t.contains("\"")
            }
            let hits = lines.filter { $0.contains("Haiku") }
            XCTAssertEqual(hits, [], "\(rel) names a model in a string")
        }
    }

    /// Names never wrap: the grid goes compact instead, and only when it must.
    func test_theNotificationGridNeverBreaksAName() throws {
        let grid = try source("Sources/Rewind/Notifications/TriageMatrixView.swift")
        XCTAssertTrue(grid.contains("ViewThatFits(in: .horizontal) {\n            wideGrid\n            compactGrid"),
                      "the grid lost its compact form")
        let label = try XCTUnwrap(grid.components(separatedBy: "private func categoryLabel(").dropFirst().first).prefix(400)
        XCTAssertTrue(label.contains(".lineLimit(1)") && label.contains(".fixedSize()"),
                      "a category name can wrap mid-word again")
    }

    func test_everySettingsFormWearsTheSharedBackground() throws {
        let files = ["Sources/Rewind/SettingsView.swift", "Sources/Rewind/Settings/TerminalSessionsSettingsView.swift",
                     "Sources/Rewind/DesignSystem/AppearanceSettingsView.swift",
                     "Sources/Rewind/Security/SecuritySettingsView.swift", "Sources/Rewind/Backup/BackupView.swift"]
        for rel in files {
            let text = try source(rel)
            let grouped = text.components(separatedBy: ".formStyle(.grouped)\n").count - 1
            let shared = text.components(separatedBy: ".formStyle(.grouped)\n").dropFirst()
                .filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix(".settingsPaneBackground()") }.count
            XCTAssertGreaterThan(grouped, 0, "\(rel) has no grouped form; the scan is reading the wrong file")
            XCTAssertEqual(shared, grouped, "\(rel) has a grouped form in its own grey")
        }
    }
}

/// Audit 2026-10-13, item 7: Notes, Documents, Labs and Tuning printed their
/// name twice in a pane, once in the pane bar and again 40pt below it.
final class PaneHeadingTests: XCTestCase {
    func test_aHeadingThatRepeatsThePaneBarIsHidden() {
        XCTAssertTrue(PaneHeading.repeats("Notes", paneTitles: ["Notes"]))
        XCTAssertTrue(PaneHeading.repeats("Tuning", paneTitles: ["tuning"]))
    }

    func test_aHeadingThatSaysSomethingElseStays() {
        XCTAssertFalse(PaneHeading.repeats("October 2026", paneTitles: PaneHeading.names(forKey: "calendar")))
        XCTAssertFalse(PaneHeading.repeats("Notes", paneTitles: []), "outside a pane the heading is the only title")
    }

    /// PR 35 review: the bar said "Mail" over a "Mailbox" header and says "Studio"
    /// over "Design Studio", so those printed twice as well. D212 item 4 made Mail
    /// one name everywhere, so its bar and header are the same word.
    func test_aBarsShortNameAndTheSurfacesFullNameAreTheSameTitle() {
        XCTAssertEqual(PaneHeading.names(forKey: "mailbox"), ["Mail"])
        XCTAssertEqual(PaneHeading.names(forKey: "designStudio"), ["Studio", "Design Studio"])
        XCTAssertTrue(PaneHeading.repeats("Mail", paneTitles: PaneHeading.names(forKey: "mailbox")))
        XCTAssertTrue(PaneHeading.repeats("Design Studio", paneTitles: PaneHeading.names(forKey: "designStudio")))
        XCTAssertFalse(PaneHeading.repeats("Launch site", paneTitles: PaneHeading.names(forKey: "designStudio")),
                       "a project's own name must still show")
    }

    func test_theFourSurfacesAskBeforeDrawingTheirHeading() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func src(_ rel: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
        }
        XCTAssertTrue(try src("Sources/Rewind/DesignSystem/RewindToolbar.swift").contains("PaneHeading.repeats(title, paneTitles: paneTitles)"),
                      "Notes and Documents draw their toolbar title under the pane bar's")
        XCTAssertTrue(try src("Sources/Rewind/Labs/LabsShelfView.swift").contains(#"PaneHeading.repeats("Labs", paneTitles: paneTitles)"#))
        XCTAssertTrue(try src("Sources/Rewind/Tuning/TuningView.swift").contains("PaneHeading.repeats(TuningCopy.title, paneTitles: paneTitles)"))
        XCTAssertTrue(try src("Sources/Rewind/Shell/CommandPanelRoot.swift").contains(".environment(\\.paneTitles, PaneHeading.names(forKey: key))"),
                      "the pane never tells its surface what its bar says")
    }
}

/// Audit 2026-10-13, item 8: the panel led with "Optimize Rewind" in the
/// largest type it draws, above the things that need you.
final class PanelOptimizeRowTests: XCTestCase {
    func test_collapsedOptimizeIsARowAtTheNowRowsWeight() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let card = try String(contentsOf: root.appendingPathComponent("Sources/Rewind/Optimize/OptimizeHubCard.swift"), encoding: .utf8)
        let header = try XCTUnwrap(card.components(separatedBy: "Text(OptimizeCopy.title)").dropFirst().first).prefix(80)
        XCTAssertTrue(header.contains(".font(RewindType.body)"), "the Optimize row is back in title type")
        XCTAssertTrue(card.contains(".padding(.vertical, hub.isExpanded ? RewindSpacing.l : RewindSpacing.s)"),
                      "the collapsed row lost the Now row's padding")
        let now = try String(contentsOf: root.appendingPathComponent("Sources/Rewind/Shell/CommandPanel/PanelNowList.swift"), encoding: .utf8)
        // Whatever the row's nesting, the title's own font is body.
        XCTAssertNotNil(now.range(of: #"Text\(item\.title\)\s*\.font\(RewindType\.body\)"#, options: .regularExpression),
                      "the Now rows changed weight; the Optimize row must match them")
    }
}
