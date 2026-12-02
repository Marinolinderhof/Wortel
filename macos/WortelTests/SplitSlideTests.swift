import XCTest

/// A double-click zooms one split and the next one puts the same splits back,
/// and only that change asks for the pane slide. The shares and the decision
/// are the ones the app uses (`WorkspaceTabs.doubleClick`, `SplitSlide.slides`).
final class SplitSlideTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)

    /// Main, one split to its right, and one under that: three leaves.
    private func three() -> (tabs: WorkspaceTabs, right: TabRegion, down: TabRegion, rightTab: SideTab) {
        var tabs = WorkspaceTabs()
        let rightTab = SideTab.terminal(UUID())
        let downTab = SideTab.terminal(UUID())
        let right = tabs.split(.main, on: .right, placing: rightTab)!
        let down = tabs.split(right, on: .down, placing: downTab)!
        return (tabs, right, down, rightTab)
    }

    /// One leaf's share of the whole, both ways, as `SplitLayout.share` reports it.
    private struct Share: Equatable {
        var leaf: SplitLayout.Leaf
        var row: Double?
        var column: Double?
    }

    private func shares(of layout: SplitLayout) -> [Share] {
        layout.leaves.map { Share(leaf: $0, row: layout.share(of: $0, along: .row),
                                  column: layout.share(of: $0, along: .column)) }
    }

    /// Zooming the split a tab sits in keeps the other leaves and their
    /// shares. The next double-click is the same toggle and puts that tree back.
    func testADoubleClickZoomsOneSplitAndTheNextRestoresIt() {
        var made = three()
        var tabs = made.tabs
        XCTAssertEqual(tabs.layout.leaves.count, 3)
        let saved = tabs.layout
        let before = shares(of: saved)

        tabs.doubleClick(made.rightTab, in: made.right)
        XCTAssertEqual(tabs.zoomed, made.right)
        XCTAssertEqual(tabs.layout, saved)
        XCTAssertEqual(shares(of: tabs.layout), before)
        XCTAssertTrue(tabs.isShowing(made.right))
        XCTAssertFalse(tabs.isShowing(.main))
        XCTAssertFalse(tabs.isShowing(made.down))
        XCTAssertTrue(tabs.layout.contains(made.down.leaf))

        tabs.doubleClick(made.rightTab, in: made.right)
        XCTAssertNil(tabs.zoomed)
        XCTAssertEqual(tabs.layout, saved)
        XCTAssertEqual(shares(of: tabs.layout), before)
        XCTAssertTrue(tabs.isShowing(.main))
        XCTAssertTrue(tabs.isShowing(made.right))
        XCTAssertTrue(tabs.isShowing(made.down))
    }

    /// The italic preview tab is kept. A double-click on it zooms nothing.
    func testAPreviewTabDoubleClickDoesNotZoom() {
        var made = three()
        var tabs = made.tabs
        let file = SideTab.file("/repo/Home2.swift")
        tabs.place(file, in: made.right, at: .max)
        tabs.peek = file
        let saved = tabs.layout

        tabs.doubleClick(file, in: made.right)
        XCTAssertNil(tabs.zoomed)
        XCTAssertNil(tabs.peek)
        XCTAssertEqual(tabs.layout, saved)

        tabs.doubleClick(made.rightTab, in: made.right)
        XCTAssertEqual(tabs.zoomed, made.right)
    }

    /// A zoom on or off, alone, slides. A session switch, an equalize, and a
    /// split made or closed do not. Opening the side column by hand still does.
    func testOnlyAZoomToggleAsksForTheSlide() {
        let made = three()
        let layout = made.tabs.layout
        let right = made.right.leaf

        XCTAssertTrue(slide(layout, layout, zoomedBefore: nil, zoomed: right))
        XCTAssertTrue(slide(layout, layout, zoomedBefore: right, zoomed: nil))
        XCTAssertFalse(slide(layout, layout, zoomedBefore: nil, zoomed: right, sameSession: false),
                       "a session switch")

        var uneven = layout
        XCTAssertTrue(uneven.resize(right, to: 220, in: bounds))
        XCTAssertNotEqual(uneven, layout)
        var equalized = uneven
        equalized.equalize()
        XCTAssertNotEqual(equalized, uneven)
        XCTAssertFalse(slide(uneven, equalized), "an equalize")

        var madeSplit = layout
        let extra = SplitLayout.Leaf.pane(UUID())
        XCTAssertTrue(madeSplit.insert(extra, beside: .main, on: .down))
        XCTAssertFalse(slide(layout, madeSplit), "a split made")
        XCTAssertFalse(slide(layout, madeSplit, zoomedBefore: right, zoomed: nil),
                       "a split made that also ends a zoom")

        var closed = layout
        XCTAssertTrue(closed.remove(right))
        XCTAssertFalse(slide(layout, closed), "a split closed")

        var withSide = layout
        XCTAssertTrue(withSide.insert(.side, beside: .main, on: .right))
        XCTAssertTrue(slide(layout, withSide, animatesSide: true), "the side column opened by hand")
        XCTAssertFalse(slide(withSide, layout, animatesSide: false), "the side column closed with its last tab")
        XCTAssertFalse(slide(layout, withSide, zoomedBefore: right, zoomed: right, animatesSide: true),
                       "a zoom stays, and a split is made behind it")
    }

    private func slide(
        _ before: SplitLayout, _ after: SplitLayout,
        zoomedBefore: SplitLayout.Leaf? = nil, zoomed: SplitLayout.Leaf? = nil,
        sameSession: Bool = true, animatesSide: Bool = false, animatesBottom: Bool = false
    ) -> Bool {
        SplitSlide.slides(
            sameSession: sameSession,
            layoutBefore: before, layout: after,
            hiddenBefore: [], hidden: [],
            zoomedBefore: zoomedBefore, zoomed: zoomed,
            animatesSide: animatesSide, animatesBottom: animatesBottom)
    }
}
