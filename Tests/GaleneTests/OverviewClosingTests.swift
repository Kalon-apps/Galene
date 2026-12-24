// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import Galene
import XCTest

@MainActor
final class OverviewClosingTests: XCTestCase {
    private func makeOpenFixture(stills: Bool = false) async throws -> OverviewCameraFixture {
        let fixture = try OverviewCameraFixture(stills: stills)
        await fixture.openCompletely()
        guard case .open = fixture.overview.state else { throw CancellationError() }
        return fixture
    }

    func testTheRealWindowsHaveTheInputAsSoonAsClosingStarts() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        var changes = 0
        fixture.overview.onVisibilityChanged = { changes += 1 }
        let target = fixture.handles[0][1]
        fixture.overview.input.selectAndActivateWindow(target)
        fixture.handOver()

        guard case .closing = fixture.overview.state else { return XCTFail("The picture is still moving") }
        XCTAssertFalse(fixture.overview.state.takesInput)
        XCTAssertEqual(changes, 1)
        XCTAssertTrue(fixture.focused.elementsEqual([target], by: ===))
        XCTAssertTrue(fixture.panel.ignoresMouseEvents)
        XCTAssertFalse(OwnedWindowRegistry.shared.contains(point: CGPoint(x: 800, y: 450)))
        XCTAssertEqual(
            fixture.overview.input.handleHotkeyCommand(.focus(.left)), .inactive
        )
        fixture.finishAnimation()
        fixture.handOver()
        XCTAssertFalse(fixture.overview.isOpen)
        XCTAssertEqual(fixture.focused.count, 1)
    }

    func testKeysTypedWhileTheAppBecomesActiveReachItInOrder() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.overview.selectWindow(fixture.handles[1][0])
        XCTAssertTrue(try fixture.key(kVK_Return, characters: "\r"))
        fixture.handOver()
        for code in [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C] {
            XCTAssertTrue(try fixture.key(code))
            XCTAssertTrue(try fixture.key(code, down: false))
        }
        XCTAssertTrue(fixture.sentKeys.isEmpty)
        XCTAssertEqual(fixture.overview.input.searchQuery, "")
        fixture.notificationCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
        XCTAssertEqual(fixture.sentKeys.map(\.code), [0, 0, 11, 11, 8, 8])
        XCTAssertEqual(fixture.sentKeys.map(\.isDown), [true, false, true, false, true, false])
        XCTAssertEqual(Set(fixture.sentKeys.map(\.pid)), [fixture.handles[1][0].pid])
        XCTAssertTrue(try fixture.key(kVK_ANSI_D))
        XCTAssertEqual(fixture.sentKeys.last?.code, 2)
        guard case .closing = fixture.overview.state else { return XCTFail("Resigning ended the movement") }
    }

    func testTheKeyThatClosedTheOverviewIsNotTypedIntoTheWindow() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.overview.selectWindow(fixture.handles[0][0])
        try fixture.key(kVK_Return, characters: "\r")
        try fixture.key(kVK_Return, characters: "\r")
        try fixture.key(kVK_Return, down: false, characters: "\r")
        try fixture.key(kVK_Return, characters: "\r")
        fixture.notificationCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
        fixture.finishAnimation()
        XCTAssertEqual(fixture.sentKeys.map(\.code), [Int64(kVK_Return)])
    }

    func testKeysAreSentEvenIfTheAppNeverBecomesActive() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.overview.input.selectAndActivateWindow(fixture.handles[0][1])
        try fixture.key(kVK_ANSI_A)
        fixture.finishAnimation()
        for _ in 0 ..< 40 { await fixture.timePasses() }
        XCTAssertTrue(fixture.sentKeys.isEmpty, "Another window of the app could still have the keyboard")
        for _ in 0 ..< 100 { await fixture.timePasses() }
        XCTAssertEqual(fixture.sentKeys.map(\.pid), [fixture.handles[0][1].pid])
    }

    func testAClickWaitsUntilTheWindowsOfTheOtherWorkspaceStand() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        XCTAssertTrue(try fixture.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200)))
        XCTAssertTrue(try fixture.mouse(.leftMouseUp, at: CGPoint(x: 301, y: 200)))
        await fixture.timePasses()
        XCTAssertTrue(fixture.sentClicks.isEmpty)
        fixture.windowsAreInPlace = true
        await fixture.timePasses()
        XCTAssertEqual(fixture.sentClicks.map(\.type), [.leftMouseDown, .leftMouseUp])
        XCTAssertEqual(fixture.sentClicks.map(\.location.x), [300, 301])
        XCTAssertEqual(fixture.sentClicks.map(\.overviewTookClicks), [false, false])
        XCTAssertTrue(fixture.panel.ignoresMouseEvents)
    }

    func testWindowsThatNeverSettleAreNotWaitedForForever() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        for _ in 0 ... 32 {
            await fixture.timePasses()
        }
        XCTAssertTrue(fixture.panel.ignoresMouseEvents)
    }

    func testTheSecondHalfOfADoubleClickDoesNotReachAnotherWindow() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        guard case .closing = fixture.overview.state else { return XCTFail("The click chose a window") }
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 10, y: 10))
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 10, y: 10), clickCount: 2)
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 10, y: 10), clickCount: 2)
        XCTAssertTrue(fixture.sentClicks.isEmpty)
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 700, y: 300))
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 700, y: 300))
        XCTAssertEqual(fixture.sentClicks.map(\.location.x), [700, 700])
        XCTAssertEqual(fixture.sentClicks.map(\.overviewTookClicks), [false, false])
    }

    func testTheCoverStaysUntilTheWindowsStand() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        XCTAssertTrue(fixture.layers.holdsCover)
        fixture.finishAnimation()
        for _ in 0 ..< 3 { await fixture.timePasses() }
        XCTAssertTrue(fixture.overview.isOpen)
        XCTAssertNil(fixture.layers.root.animation(forKey: OverviewLayerRenderer.fadeKey))
        fixture.windowsAreInPlace = true
        await fixture.timePasses()
        XCTAssertNotNil(fixture.layers.root.animation(forKey: OverviewLayerRenderer.fadeKey))
        XCTAssertTrue(fixture.overview.isOpen)
        await fixture.timePasses()
        XCTAssertFalse(fixture.overview.isOpen)
    }

    func testOpeningAgainWhileClosingTakesTheInputBack() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        fixture.handOver()
        XCTAssertEqual(fixture.focused.count, 1)
        fixture.overview.toggle()
        guard case .opening = fixture.overview.state else { return XCTFail("The movement turns round") }
        fixture.windowsAreInPlace = true
        for _ in 0 ..< 3 { await fixture.timePasses() }
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        XCTAssertFalse(fixture.layers.holdsCover)
        XCTAssertEqual(fixture.activations, 2)
        fixture.notificationCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
        guard case .opening = fixture.overview.state else { return XCTFail("An old event closed it again") }
        XCTAssertEqual(fixture.activations, 3)
        fixture.finishAnimation()
        XCTAssertTrue(try fixture.key(kVK_ANSI_A, characters: "a"))
        XCTAssertEqual(fixture.overview.input.searchQuery, "a")
        XCTAssertTrue(fixture.sentKeys.isEmpty)
    }

    func testKeysGoToGaleneWhenItWasInFrontBefore() async throws {
        let fixture = try OverviewCameraFixture(stills: false)
        defer { fixture.end() }
        fixture.frontmost = 1
        await fixture.openCompletely()
        fixture.overview.dismiss(reason: .cancel, animated: true)
        try fixture.key(kVK_ANSI_A)
        await fixture.timePasses()
        XCTAssertTrue(fixture.sentKeys.isEmpty, "The overview itself would get it")
        fixture.finishAnimation()
        await fixture.timePasses()
        XCTAssertEqual(fixture.sentKeys.map(\.pid), [1])
    }

    func testADragKeepsItsWayAndAnUnfinishedPressIsHandedOn() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100))
        try fixture.mouse(.leftMouseDragged, at: CGPoint(x: 150, y: 120))
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 200, y: 140))
        XCTAssertEqual(fixture.sentClicks.map(\.type), [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        XCTAssertEqual(fixture.sentClicks.map(\.location.x), [100, 150, 200])
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 300), clickCount: 2)
        try fixture.mouse(.leftMouseDragged, at: CGPoint(x: 310, y: 300))
        XCTAssertEqual(fixture.sentClicks.count, 3)
        fixture.finishAnimation()
        XCTAssertEqual(fixture.sentClicks.map(\.type).suffix(2), [.leftMouseDown, .leftMouseDragged])
    }

    func testScrollingWhileClosingMovesNothingInTheOverview() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        let before = fixture.overview.projection.layoutsByMonitor[fixture.monitor.id]?.scrollOffset
        fixture.overview.input.adjustScrollOffset(by: -200, on: fixture.monitor.id)
        XCTAssertEqual(fixture.overview.projection.layoutsByMonitor[fixture.monitor.id]?.scrollOffset, before)
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        XCTAssertTrue(try fixture.scroll())
        XCTAssertTrue(fixture.panel.ignoresMouseEvents, "The rest of the scrolling belongs to the window")
    }

    func testAGestureOutOfTheOpenOverviewGetsSharpPicturesAndKeepsTheLiveOnes() async throws {
        let fixture = try await makeOpenFixture(stills: true)
        defer { fixture.end() }
        try await fixture.previews.waitForStarts(4)
        fixture.previews.completeAllStarts()
        await fixture.pictures.deliverAll()
        let asked = fixture.pictures.asked.count
        XCTAssertTrue(fixture.overview.beginInteractiveTransition())
        await fixture.pictures.deliverAll()
        XCTAssertEqual(
            Set(fixture.pictures.asked.dropFirst(asked)), ["4000 screen", "4001 screen", "wallpaper"]
        )
        XCTAssertNotNil(fixture.layers.sharpWallpaper)
        XCTAssertNotNil(fixture.layers.windowLayers[fixture.handles[0][0]]?.still)
        XCTAssertTrue(fixture.previews.streams.allSatisfy { $0.stopCount == 0 })
    }

    func testAClickHeldBackDoesNotLandOnTheOverviewThatOpensAgain() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200))
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 200))
        try fixture.key(kVK_ANSI_A)
        fixture.overview.toggle()
        for _ in 0 ..< 130 { await fixture.timePasses() }
        XCTAssertTrue(fixture.sentClicks.isEmpty)
        XCTAssertTrue(fixture.sentKeys.isEmpty)
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
    }

    func testClosingAsksForSharpPicturesOfTheChosenWorkspaceAndCapturesNothingAfterwards() async throws {
        let fixture = try await makeOpenFixture(stills: true)
        defer { fixture.end() }
        try await fixture.previews.waitForStarts(4)
        fixture.previews.completeAllStarts()
        let before = fixture.pictures.asked.count
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][1])
        await fixture.pictures.deliverNext()
        XCTAssertEqual(fixture.pictures.asked[before], "4101 screen")
        XCTAssertNotNil(fixture.layers.windowLayers[fixture.handles[1][1]]?.still)
        fixture.finishAnimation()
        XCTAssertFalse(fixture.overview.isOpen)
        let asked = fixture.pictures.asked.count
        await fixture.pictures.deliverAll()
        XCTAssertEqual(fixture.pictures.asked.count, asked)
        XCTAssertEqual(fixture.overview.stills?.isCapturing, false)
        try await fixture.previews.waitForStops(4)
        XCTAssertEqual(fixture.previews.streams.count, 4)
    }

    func testClosingReleasesEveryPicture() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        await fixture.openCompletely()
        try await fixture.previews.waitForStarts(4)
        fixture.previews.completeAllStarts()
        weak let layers: OverviewLayerRenderer? = fixture.layers
        fixture.previews.streams[0].output.offer(try makeOverviewPreviewFrame())
        for _ in 0 ..< 200 where fixture.capture.cachedByteCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertGreaterThan(fixture.capture.cachedByteCount, 0)
        fixture.overview.input.selectAndActivateWindow(fixture.handles[0][0])
        fixture.finishAnimation()
        XCTAssertFalse(fixture.overview.isOpen)
        XCTAssertEqual(fixture.capture.cachedByteCount, 0)
        try await fixture.previews.waitForStops(4)
        for _ in 0 ..< 200 where layers != nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertNil(layers)
    }
}

extension OverviewController {
    fileprivate func selectWindow(_ handle: WindowHandle) {
        projection.setSelectedWindowHandle(handle)
    }
}
