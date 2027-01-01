import AppKit
import XCTest
@testable import NotchNotes

final class PanelGeometryTests: XCTestCase {
    private let screen = NSRect(x: -1440, y: 100, width: 1440, height: 900)
    private let visible = NSRect(x: -1440, y: 140, width: 1440, height: 835)

    func testLargeWindowCentersAtItsPreferredSizeInsideTheVisibleDesktop() {
        let available = NSRect(x: -1800, y: 120, width: 1600, height: 1000)
        let frame = PanelGeometry.largeWindowFrame(visibleFrame: available)
        XCTAssertEqual(frame.size, NSSize(width: 960, height: 760))
        XCTAssertEqual(frame.midX, available.midX)
        XCTAssertEqual(frame.midY, available.midY)
        XCTAssertTrue(available.insetBy(dx: 40, dy: 40).contains(frame))
    }

    func testLargeWindowFitsSmallerDisplaysWithoutCoveringTheirVisibleBounds() {
        for available in [NSRect(x: 100, y: -700, width: 800, height: 600),
                          NSRect(x: -240, y: 40, width: 240, height: 210)] {
            let frame = PanelGeometry.largeWindowFrame(visibleFrame: available)
            XCTAssertTrue(available.contains(frame))
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
            XCTAssertEqual(frame.midX, available.midX, accuracy: 0.5)
            XCTAssertEqual(frame.midY, available.midY, accuracy: 0.5)
            XCTAssertLessThanOrEqual(frame.width, 960)
            XCTAssertLessThanOrEqual(frame.height, 760)
        }
    }

    func testDetachedWindowReturnsInsideChangedDesktopBoundsWithoutResettingItsSize() {
        let available = NSRect(x: -900, y: 80, width: 900, height: 700)
        let moved = NSRect(x: -1200, y: -200, width: 700, height: 500)
        let constrained = PanelGeometry.constrainedWindowFrame(moved, visibleFrame: available)
        XCTAssertEqual(constrained.size, moved.size)
        XCTAssertEqual(constrained.origin, available.origin)
        XCTAssertTrue(available.contains(constrained))
        let oversized = NSRect(x: -1600, y: 500, width: 1600, height: 1200)
        XCTAssertEqual(PanelGeometry.constrainedWindowFrame(oversized, visibleFrame: available), available)
        let alreadyInside = NSRect(x: -850, y: 150, width: 600, height: 400)
        XCTAssertEqual(PanelGeometry.constrainedWindowFrame(alreadyInside, visibleFrame: available), alreadyInside)
        let offscreenTopRight = NSRect(x: 300, y: 1000, width: 600, height: 400)
        let returned = PanelGeometry.constrainedWindowFrame(offscreenTopRight, visibleFrame: available)
        XCTAssertEqual(returned.size, offscreenTopRight.size)
        XCTAssertEqual(returned.maxX, available.maxX)
        XCTAssertEqual(returned.maxY, available.maxY)
        XCTAssertTrue(available.contains(returned))
    }

    func testInvalidDetachedWindowGeometryFallsBackToAFiniteCenteredWindow() {
        let available = NSRect(x: -1200, y: -700, width: 1200, height: 800)
        for invalid in [NSRect.zero,
                        NSRect(x: CGFloat.nan, y: 30, width: 600, height: 400),
                        NSRect(x: 100, y: 30, width: CGFloat.infinity, height: 400)] {
            let frame = PanelGeometry.constrainedWindowFrame(invalid, visibleFrame: available)
            XCTAssertTrue(available.contains(frame))
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
            XCTAssertEqual(frame.midX, available.midX, accuracy: 0.5)
            XCTAssertEqual(frame.midY, available.midY, accuracy: 0.5)
            XCTAssertLessThanOrEqual(frame.width, 960)
            XCTAssertLessThanOrEqual(frame.height, 760)
        }
        for invalidVisible in [NSRect.zero, NSRect(x: CGFloat.infinity, y: 0, width: 900, height: 700)] {
            let fallback = PanelGeometry.constrainedWindowFrame(available, visibleFrame: invalidVisible)
            XCTAssertTrue(fallback.minX.isFinite)
            XCTAssertTrue(fallback.minY.isFinite)
            XCTAssertGreaterThan(fallback.width, 0)
            XCTAssertGreaterThan(fallback.height, 0)
            XCTAssertTrue(NSRect(x: 0, y: 0, width: 1, height: 1).contains(fallback))
        }
    }

    func testExpandedAndCollapsedFramesAttachToEitherScreenEdge() {
        for edge in ScreenEdge.allCases {
            let expanded = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: visible,
                                                       edge: edge, size: PanelGeometry.defaultSize)
            XCTAssertEqual(expanded.size, NSSize(width: 380, height: 520))
            XCTAssertEqual(expanded.midY, visible.midY)
            let collapsed = PanelGeometry.collapsedFrame(screenFrame: screen, visibleFrame: visible, edge: edge)
            XCTAssertEqual(collapsed.size, NSSize(width: 16, height: 76))
            XCTAssertEqual(collapsed.midY, visible.midY)
            XCTAssertEqual(edge == .right ? expanded.maxX : expanded.minX,
                           edge == .right ? screen.maxX : screen.minX)
            XCTAssertEqual(edge == .right ? collapsed.maxX : collapsed.minX,
                           edge == .right ? screen.maxX : screen.minX)
        }
    }

    func testRequestedSizeAndCenterClampToVisibleDisplayWithVerticalMargins() {
        let maximum = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: visible,
                                                  edge: .right, size: NSSize(width: 9000, height: 9000), centerY: -500)
        XCTAssertEqual(maximum.width, visible.width)
        XCTAssertEqual(maximum.minY, visible.minY + 24)
        XCTAssertEqual(maximum.maxY, visible.maxY - 24)
        let minimum = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: visible,
                                                  edge: .left, size: .zero, centerY: 9000)
        XCTAssertEqual(minimum.size, PanelGeometry.minimumSize)
        XCTAssertEqual(minimum.maxY, visible.maxY - 24)
    }

    func testSmallDisplayRelaxesMinimumSizeAndMarginsWithoutLeavingScreen() {
        let smallScreen = NSRect(x: 120, y: -700, width: 240, height: 210)
        let expanded = PanelGeometry.expandedFrame(screenFrame: smallScreen, visibleFrame: smallScreen,
                                                   edge: .left, size: PanelGeometry.defaultSize)
        XCTAssertEqual(expanded, smallScreen)
        let resized = PanelGeometry.resizedFrame(from: expanded, delta: NSPoint(x: -900, y: 900),
                                                 edges: [.width, .bottom], screenFrame: smallScreen,
                                                 visibleFrame: smallScreen, edge: .left)
        XCTAssertEqual(resized, smallScreen)
    }

    func testSideDockConstrainsTheInnerEdgeWithoutDetachingFromTheDisplay() {
        let visibleWithSideDocks = [
            NSRect(x: screen.minX + 80, y: visible.minY, width: screen.width - 80, height: visible.height),
            NSRect(x: screen.minX, y: visible.minY, width: screen.width - 80, height: visible.height)
        ]
        for available in visibleWithSideDocks {
            for edge in ScreenEdge.allCases {
                let maximum = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: available,
                                                          edge: edge, size: NSSize(width: 9000, height: 520))
                if edge == .right {
                    XCTAssertEqual(maximum.maxX, screen.maxX)
                    XCTAssertEqual(maximum.minX, available.minX)
                } else {
                    XCTAssertEqual(maximum.minX, screen.minX)
                    XCTAssertEqual(maximum.maxX, available.maxX)
                }
                let original = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: available,
                                                           edge: edge, size: PanelGeometry.defaultSize)
                let dragged = PanelGeometry.resizedFrame(from: original,
                                                         delta: NSPoint(x: edge == .right ? -9000 : 9000, y: 0),
                                                         edges: .width, screenFrame: screen,
                                                         visibleFrame: available, edge: edge)
                XCTAssertEqual(dragged, maximum)
            }
        }
    }

    func testUnavailableVisibleAreaFallsBackToTheDisplayWithoutLosingItsOrigin() {
        for unavailable in [NSRect.zero,
                            NSRect(x: 3000, y: 3000, width: 900, height: 600),
                            NSRect(x: CGFloat.infinity, y: 0, width: 900, height: 600)] {
            let frame = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: unavailable,
                                                    edge: .left, size: PanelGeometry.defaultSize)
            XCTAssertEqual(frame.minX, screen.minX)
            XCTAssertEqual(frame.midY, screen.midY)
            XCTAssertEqual(frame.size, PanelGeometry.defaultSize)
            XCTAssertTrue(screen.contains(frame))
        }
        let fallback = PanelGeometry.expandedFrame(screenFrame: .zero, visibleFrame: visible,
                                                   edge: .right, size: PanelGeometry.defaultSize)
        XCTAssertEqual(fallback, NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    func testWidthDragKeepsAttachedEdgeAndVerticalPositionOnEitherSide() {
        for edge in ScreenEdge.allCases {
            let original = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: visible,
                                                       edge: edge, size: PanelGeometry.defaultSize, centerY: 600)
            let delta = NSPoint(x: edge == .right ? -75 : 75, y: 90)
            let resized = PanelGeometry.resizedFrame(from: original, delta: delta, edges: .width,
                                                     screenFrame: screen, visibleFrame: visible, edge: edge)
            XCTAssertEqual(resized.width, 455)
            XCTAssertEqual(resized.minY, original.minY)
            XCTAssertEqual(resized.height, original.height)
            XCTAssertEqual(edge == .right ? resized.maxX : resized.minX,
                           edge == .right ? original.maxX : original.minX)
        }
    }

    func testVerticalDragsPreserveOppositeBoundaryAndClampAtScreenAndMinimum() {
        let original = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: visible,
                                                   edge: .right, size: PanelGeometry.defaultSize)
        let top = PanelGeometry.resizedFrame(from: original, delta: NSPoint(x: 0, y: 10000), edges: .top,
                                             screenFrame: screen, visibleFrame: visible, edge: .right)
        XCTAssertEqual(top.minY, original.minY)
        XCTAssertEqual(top.maxY, visible.maxY - 24)
        let bottom = PanelGeometry.resizedFrame(from: original, delta: NSPoint(x: 0, y: 10000), edges: .bottom,
                                                screenFrame: screen, visibleFrame: visible, edge: .right)
        XCTAssertEqual(bottom.maxY, original.maxY)
        XCTAssertEqual(bottom.height, PanelGeometry.minimumSize.height)
        let corner = PanelGeometry.resizedFrame(from: original, delta: NSPoint(x: -80, y: -50),
                                                edges: [.width, .bottom], screenFrame: screen,
                                                visibleFrame: visible, edge: .right)
        XCTAssertEqual(corner.width, original.width + 80)
        XCTAssertEqual(corner.height, original.height + 50)
        XCTAssertEqual(corner.maxY, original.maxY)
        XCTAssertEqual(corner.maxX, original.maxX)
    }

    func testInvalidSavedValuesAndDragDeltasProduceFiniteFrames() {
        let original = PanelGeometry.expandedFrame(screenFrame: screen, visibleFrame: visible, edge: .right,
                                                   size: NSSize(width: CGFloat.nan, height: CGFloat.infinity), centerY: .nan)
        XCTAssertEqual(original.size, PanelGeometry.defaultSize)
        XCTAssertEqual(original.midY, visible.midY)
        let resized = PanelGeometry.resizedFrame(from: original, delta: NSPoint(x: CGFloat.nan, y: CGFloat.infinity),
                                                 edges: [.width, .top], screenFrame: screen,
                                                 visibleFrame: visible, edge: .right)
        XCTAssertEqual(resized, original)
    }

    func testResizeHitAreaFollowsVisibleContourAndMirrorsWithScreenEdge() {
        let bounds = NSRect(x: 10, y: 20, width: 380, height: 520)
        for edge in ScreenEdge.allCases {
            func hit(_ x: CGFloat, _ y: CGFloat) -> PanelResizeEdges {
                let mirroredX = edge == .right ? x : bounds.width - x
                return PanelGeometry.resizeEdges(at: NSPoint(x: bounds.minX + mirroredX, y: bounds.minY + y),
                                                  in: bounds, edge: edge)
            }
            XCTAssertEqual(hit(2, 260), .width)
            XCTAssertEqual(hit(190, 508), .top)
            XCTAssertEqual(hit(190, 12), .bottom)
            XCTAssertEqual(hit(7, 501), [.width, .top])
            XCTAssertEqual(hit(7, 19), [.width, .bottom])
            XCTAssertTrue(hit(190, 260).isEmpty)
            XCTAssertTrue(hit(379, 260).isEmpty)
            XCTAssertTrue(hit(1, 519).isEmpty)
            XCTAssertTrue(hit(190, 519).isEmpty)
            XCTAssertTrue(hit(-1, 260).isEmpty)
        }
        XCTAssertTrue(PanelGeometry.resizeEdges(at: NSPoint(x: CGFloat.nan, y: 12), in: bounds, edge: .right).isEmpty)
    }
}
