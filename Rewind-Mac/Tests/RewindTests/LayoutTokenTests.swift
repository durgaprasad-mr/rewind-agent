import XCTest
import CoreGraphics
@testable import Rewind

/// Guards the width budget in `RewindLayout`, which is what stops a resized
/// window from clipping content off both edges. Settings shipped a hard
/// `.frame(width: 680)` inside a detail pane that can be 599pt, and because
/// SwiftUI centres an oversized child it bled off the left AND the right at
/// once: text cut mid-word, label columns over fields, a button below the
/// bottom edge.
///
/// These assertions are on the RELATIONSHIPS, not the numbers. `listColumnIdeal
/// == 280` would be a worthless test: it fails on a harmless retune and passes
/// on a fatal one. `listColumnMin + detailContentMin <= detailPaneFloor` fails
/// on exactly the edit that reintroduces the bug.
final class LayoutTokenTests: XCTestCase {

    // MARK: - The floor is derived, not typed

    /// If this ever has to be maintained by hand it will drift from the window
    /// it describes, and every budget below it inherits the lie.
    func testDetailPaneFloorIsDerivedFromTheWindowFloor() {
        XCTAssertEqual(RewindLayout.detailPaneFloor,
                       RewindLayout.windowFloorWidth - RewindLayout.navRail - RewindLayout.divider,
                       "detailPaneFloor must stay derived from the window floor, the nav rail and the divider")
    }

    /// The hairline is the whole difference between "600 fits" and "600 is one
    /// point too wide", so a budget that forgets it is off by exactly enough to
    /// clip. Assert it is counted rather than rounded away.
    func testTheDividerIsCountedAgainstThePane() {
        XCTAssertLessThan(RewindLayout.detailPaneFloor,
                          RewindLayout.windowFloorWidth - RewindLayout.navRail,
                          "the divider between rail and pane has to come out of the pane's budget")
    }

    // MARK: - The invariant that prevents clipping

    /// The one that matters. A list column at its floor, the scaffold's
    /// divider, and a detail pane still wide enough to read must all fit
    /// inside what the pane is handed at the smallest window we ship.
    func testListFloorPlusReadableDetailFitsThePaneFloor() {
        let demanded = RewindLayout.listColumnMin + RewindLayout.divider + RewindLayout.detailContentMin
        XCTAssertLessThanOrEqual(demanded, RewindLayout.detailPaneFloor,
                                 "a list+detail split would overflow its pane by \(demanded - RewindLayout.detailPaneFloor)pt at the window floor")
    }

    /// The same chain measured end to end against the window instead of the
    /// pane, so a change to the nav rail is caught by this file too. The rail
    /// is fixed on purpose, which makes it a hard subtraction: widening it
    /// takes its points straight out of the detail pane.
    func testTheWholeChainFitsTheWindowFloor() {
        let demanded = RewindLayout.navRail
            + RewindLayout.divider
            + RewindLayout.listColumnMin
            + RewindLayout.divider
            + RewindLayout.detailContentMin
        XCTAssertLessThanOrEqual(demanded, RewindLayout.windowFloorWidth,
                                 "rail + list floor + readable detail overflows the window floor by \(demanded - RewindLayout.windowFloorWidth)pt")
    }

    /// A ceiling wider than the pane it lives in is not a ceiling, and it would
    /// let the clamp hand a caller a width the pane cannot fit at the floor.
    ///
    /// Note this is deliberately weaker than the minimum tests above, because
    /// the ceiling is not where the safety comes from: a flexible column in an
    /// HStack is only ever handed its share of the pane, so at the floor it
    /// shrinks below its ceiling on its own. The minimums are the guarantee;
    /// the ceiling is an aesthetic bound that stops the index eating a wide
    /// window, and this only catches an absurd one.
    func testListCeilingFitsInsideThePaneFloor() {
        XCTAssertLessThanOrEqual(RewindLayout.listColumnMax + RewindLayout.divider,
                                 RewindLayout.detailPaneFloor,
                                 "a column ceiling this wide cannot fit its own pane at the window floor")
    }

    // MARK: - Triples are ordered

    func testListTripleIsOrdered() {
        XCTAssertLessThanOrEqual(RewindLayout.listColumnMin, RewindLayout.listColumnIdeal)
        XCTAssertLessThanOrEqual(RewindLayout.listColumnIdeal, RewindLayout.listColumnMax)
    }

    func testSheetTripleIsOrdered() {
        XCTAssertLessThanOrEqual(RewindLayout.sheetMin, RewindLayout.sheetIdeal)
        XCTAssertLessThanOrEqual(RewindLayout.sheetIdeal, RewindLayout.sheetMax)
    }

    // MARK: - Sheets fit the window they hang off

    /// A sheet is bounded by its window, so a ceiling above the window floor is
    /// a sheet that clips on a small display. The height half is the "button
    /// cut off the bottom" report: a sheet has no scroll of its own, so a row
    /// pushed below the edge is unreachable, not just ugly.
    func testSheetCeilingsFitTheWindowFloor() {
        XCTAssertLessThanOrEqual(RewindLayout.sheetMax, RewindLayout.windowFloorWidth)
        XCTAssertLessThanOrEqual(RewindLayout.sheetMaxHeight, RewindLayout.windowFloorHeight)
    }

    /// Room on both sides at the smallest window, so a sheet never renders edge
    /// to edge and stops reading as a sheet.
    func testSheetCeilingsLeaveBreathingRoom() {
        XCTAssertLessThan(RewindLayout.sheetMax, RewindLayout.windowFloorWidth - RewindSpacing.xl)
        XCTAssertLessThan(RewindLayout.sheetMaxHeight, RewindLayout.windowFloorHeight - RewindSpacing.xl)
    }

    // MARK: - The clamp

    func testClampHonoursAnythingInsideTheRange() {
        XCTAssertEqual(RewindLayout.listColumnWidth(RewindLayout.listColumnMin), RewindLayout.listColumnMin)
        XCTAssertEqual(RewindLayout.listColumnWidth(RewindLayout.listColumnMax), RewindLayout.listColumnMax)
        XCTAssertEqual(RewindLayout.listColumnWidth(RewindLayout.listColumnIdeal), RewindLayout.listColumnIdeal)
    }

    /// The 680pt-inside-a-599pt-pane shape, at column scale. A caller asking
    /// for more than the budget gets the budget, not the ask.
    func testClampRefusesToStarveTheDetailPane() {
        XCTAssertEqual(RewindLayout.listColumnWidth(500), RewindLayout.listColumnMax)
        XCTAssertEqual(RewindLayout.listColumnWidth(RewindLayout.windowFloorWidth), RewindLayout.listColumnMax)
    }

    func testClampRaisesAColumnTooNarrowToRead() {
        XCTAssertEqual(RewindLayout.listColumnWidth(0), RewindLayout.listColumnMin)
        XCTAssertEqual(RewindLayout.listColumnWidth(-40), RewindLayout.listColumnMin)
    }

    /// The five tabs already calling RewindListDetailScaffold pass these widths.
    /// Retuning the range so one of them silently moves is a visual change
    /// nobody asked for, and it would land on Contacts and Mailbox first.
    func testExistingCallerWidthsPassThroughUnchanged() {
        for width: CGFloat in [280, 320, 330] {
            XCTAssertEqual(RewindLayout.listColumnWidth(width), width,
                           "\(width)pt is a live call site; the range must not move it")
        }
    }

    // MARK: - The rail

    /// The rail is fixed because it is chrome, but fixed is only defensible
    /// while it stays a minority of the smallest window. If it ever crosses a
    /// third of the floor, the detail pane is the thing paying for it and the
    /// decision needs revisiting rather than silently absorbing.
    func testTheFixedRailStaysAMinorityOfTheWindowFloor() {
        XCTAssertLessThan(RewindLayout.navRail, RewindLayout.windowFloorWidth / 3,
                          "the fixed nav rail is now \(RewindLayout.navRail / RewindLayout.windowFloorWidth * 100)% of the window floor")
    }

    // MARK: - Command Panel (3.0 reskin)

    /// The panel is the resting form and a pane is the surface it opens, so
    /// a pane narrower than the panel would be the smaller of the two columns
    /// while holding the larger content.
    func testThePanelIsNarrowerThanThePaneItOpens() {
        XCTAssertLessThan(RewindLayout.panelWidth, RewindLayout.paneWidth,
                          "the panel (\(RewindLayout.panelWidth)pt) must stay narrower than the pane it opens (\(RewindLayout.paneWidth)pt)")
    }

    /// With a pane open the window floor is the panel plus a readable detail,
    /// so the pane's own width must clear that detail minimum or opening a
    /// surface lands it below the floor it is measured against.
    func testAPaneHoldsAReadableDetail() {
        XCTAssertGreaterThanOrEqual(RewindLayout.paneWidth, RewindLayout.detailContentMin,
                                    "a pane of \(RewindLayout.paneWidth)pt is narrower than a readable detail (\(RewindLayout.detailContentMin)pt)")
    }

    func testThePanelHeightFloorIsAtOrBelowItsIdeal() {
        XCTAssertLessThanOrEqual(RewindLayout.panelMinHeight, RewindLayout.panelIdealHeight)
    }

    /// The pane bar is chrome across the top of a pane. If it ever reached
    /// the panel's height floor there would be no room left for the surface.
    func testThePaneBarIsShorterThanThePanelFloor() {
        XCTAssertLessThan(RewindLayout.paneBarHeight, RewindLayout.panelMinHeight)
    }
}
