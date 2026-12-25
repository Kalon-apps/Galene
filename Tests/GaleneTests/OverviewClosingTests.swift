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

    func testAClickWhileTheWindowsStillMoveReachesNoneOfThem() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        XCTAssertTrue(try fixture.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200)))
        XCTAssertTrue(try fixture.mouse(.leftMouseUp, at: CGPoint(x: 301, y: 200)))
        await fixture.timePasses()
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        fixture.windowsAreInPlace = true
        await fixture.timePasses()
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

    func testTheRestOfTheClosingClickDoesNotReachAnotherWindow() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        guard case .closing = fixture.overview.state else { return XCTFail("The click chose a window") }
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 10, y: 10))
        for count: Int64 in 2 ... 4 {
            XCTAssertTrue(try fixture.mouse(.leftMouseDown, at: CGPoint(x: 11, y: 10), clickCount: count))
            XCTAssertTrue(try fixture.mouse(.leftMouseDragged, at: CGPoint(x: 90, y: 10), clickCount: count))
            XCTAssertTrue(try fixture.mouse(.leftMouseUp, at: CGPoint(x: 90, y: 10), clickCount: count))
            XCTAssertFalse(fixture.panel.ignoresMouseEvents)
        }
        fixture.finishAnimation()
    }

    func testAfterTheTimeOfADoubleClickEveryClickBelongsToTheWindows() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        for _ in 0 ..< 20 { await fixture.timePasses() }
        XCTAssertFalse(fixture.panel.ignoresMouseEvents, "The second press may still come")
        for _ in 0 ..< 45 { await fixture.timePasses() }
        XCTAssertTrue(fixture.panel.ignoresMouseEvents)
    }

    func testTheTimeOfAnOldClickDoesNotOpenTheNextOverviewToClicks() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        await fixture.timePasses()
        fixture.finishAnimation()
        XCTAssertFalse(fixture.overview.isOpen)
        await fixture.openCompletely()
        for _ in 0 ..< 70 { await fixture.timePasses() }
        XCTAssertFalse(fixture.panel.ignoresMouseEvents)
    }

    func testTheNextClickElsewhereBelongsToTheWindowThere() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.view.onWindowSelected?(fixture.handles[1][0])
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 10, y: 10))
        try fixture.mouse(.mouseMoved, at: CGPoint(x: 13, y: 12), clickCount: 0)
        try fixture.mouse(.mouseMoved, at: CGPoint(x: 60, y: 12), clickCount: 0)
        XCTAssertFalse(fixture.panel.ignoresMouseEvents, "The windows do not stand yet")
        fixture.windowsAreInPlace = true
        await fixture.timePasses()
        XCTAssertTrue(fixture.panel.ignoresMouseEvents)

        fixture.overview.toggle()
        fixture.finishAnimation()
        fixture.view.onWindowSelected?(fixture.handles[0][0])
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 10, y: 10))
        try fixture.mouse(.mouseMoved, at: CGPoint(x: 9, y: 12), clickCount: 0)
        try fixture.mouse(.mouseMoved, at: CGPoint(x: 13, y: 12), clickCount: 0)
        XCTAssertFalse(fixture.panel.ignoresMouseEvents, "A double click may tremble")
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 13, y: 12))
        XCTAssertTrue(fixture.panel.ignoresMouseEvents)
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
        XCTAssertNil(fixture.layers.surface.animation(forKey: OverviewLayerRenderer.fadeKey))
        fixture.windowsAreInPlace = true
        await fixture.timePasses()
        XCTAssertNotNil(fixture.layers.surface.animation(forKey: OverviewLayerRenderer.fadeKey))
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

    func testTheOverviewNeverBringsGaleneBackToTheFrontWhileItCloses() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        XCTAssertTrue(fixture.panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(fixture.panel.canBecomeKey)
        XCTAssertEqual(fixture.activations, 1)
        XCTAssertTrue(try fixture.key(kVK_ANSI_A))
        XCTAssertEqual(fixture.overview.input.searchQuery, "a")
        fixture.view.onWindowSelected?(fixture.handles[0][1])
        XCTAssertFalse(fixture.panel.canBecomeKey, "A press on it would take the keyboard from the window")
        fixture.overview.toggle()
        XCTAssertTrue(fixture.panel.canBecomeKey)
        XCTAssertEqual(fixture.activations, 2)
    }

    func testTheChosenWindowGetsTheKeyboardAgainIfGaleneIsInFrontAtTheEnd() async throws {
        for galeneIsInFront in [true, false] {
            let fixture = try await makeOpenFixture()
            defer { fixture.end() }
            let target = fixture.handles[0][1]
            fixture.view.onWindowSelected?(target)
            fixture.handOver()
            fixture.notificationCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
            fixture.frontmost = galeneIsInFront ? 1 : target.pid
            fixture.finishAnimation()
            XCTAssertFalse(fixture.overview.isOpen)
            fixture.handOver()
            XCTAssertEqual(fixture.focused.count, galeneIsInFront ? 2 : 1)
            XCTAssertTrue(fixture.focused.allSatisfy { $0 === target })
        }
    }

    func testTheAppFromBeforeIsBroughtBackAgainIfGaleneIsInFrontAtTheEnd() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.overview.dismiss(reason: .cancel, animated: true)
        fixture.handOver()
        fixture.frontmost = 1
        fixture.finishAnimation()
        fixture.handOver()
        XCTAssertEqual(fixture.reactivated, [4_000, 4_000])
    }

    func testAWindowOfTheChosenWorkspaceGetsTheKeyboardIfGaleneIsInFrontAtTheEnd() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        let window = fixture.handles[1][0]
        fixture.overview.activateWorkspace(fixture.workspaceIds[1])
        fixture.select(window)
        fixture.handOver()
        fixture.frontmost = 1
        fixture.finishAnimation()
        fixture.handOver()
        XCTAssertTrue(fixture.focused.elementsEqual([window], by: ===))
    }

    func testAnEmptyWorkspaceChosenOnOneDisplayDoesNotSendTheKeyboardToTheOther() async throws {
        let fixture = try OverviewCameraFixture(windowCounts: [2, 0], stills: false)
        defer { fixture.end() }
        let manager = fixture.controller.workspaceManager
        let frame = CGRect(x: 1600, y: 0, width: 1600, height: 900)
        let second = Monitor(
            id: .init(displayId: 99_101), displayId: 99_101, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Second"
        )
        manager.applyMonitorConfigurationChange([fixture.monitor, second])
        let other = try XCTUnwrap(manager.createDynamicWorkspace(named: "9", on: second.id))
        XCTAssertTrue(manager.setActiveWorkspace(other.id, on: second.id))
        let token = manager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(4_900), windowId: 4_900),
            pid: 4_900, windowId: 4_900, to: other.id
        )
        fixture.select(try XCTUnwrap(manager.handle(for: token)))
        await fixture.openCompletely()
        fixture.finishAnimation(on: second)
        fixture.overview.activateWorkspace(fixture.workspaceIds[1])
        guard case .closing = fixture.overview.state else { return XCTFail("The workspace was chosen") }
        fixture.handOver()
        fixture.frontmost = 1
        fixture.finishAnimation()
        fixture.finishAnimation(on: second)
        XCTAssertFalse(fixture.overview.isOpen)
        XCTAssertEqual(manager.selectedManagedToken, token)
        fixture.handOver()
        XCTAssertTrue(fixture.focused.isEmpty)
    }

    func testAWindowFocusedWhileClosingKeepsTheKeyboard() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.overview.input.selectAndActivateWindow(fixture.handles[0][1])
        fixture.handOver()
        fixture.select(fixture.handles[0][0])
        fixture.frontmost = 1
        fixture.finishAnimation()
        fixture.handOver()
        XCTAssertEqual(fixture.focused.count, 1)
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

    func testNothingFromTheClosingReachesTheOverviewThatOpensAgain() async throws {
        let fixture = try await makeOpenFixture()
        defer { fixture.end() }
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][0])
        try fixture.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 200))
        try fixture.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 200))
        try fixture.key(kVK_ANSI_A)
        fixture.overview.toggle()
        fixture.windowsAreInPlace = true
        for _ in 0 ..< 130 { await fixture.timePasses() }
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
