// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import Galene
import XCTest

@MainActor
final class NativeFullScreenReplacementTests: XCTestCase {
    private let button = CGRect(x: 254, y: 308, width: 16, height: 16)

    func testTheFamiliarKeyBelongsToGaleneOnlyWhileItIsFreeAndTheSwitchIsOn() throws {
        let fixture = try FloatingPointerDragTests.makeFixture(in: self)
        let controller = fixture.controller
        let key = WMController.nativeFullScreenKey
        let own = HotkeyBinding(id: "toggleFullscreen", command: .fullscreen(.managed), binding: .unassigned)
        XCTAssertEqual(key.displayString, "⌃⌘F")
        let added = controller.addingNativeFullScreenKey(to: [own])
        XCTAssertEqual(added.count, 2)
        XCTAssertEqual(added.last?.command, .fullscreen(.workspace))
        XCTAssertEqual(added.last?.binding, .chord(key))
        let taken = HotkeyBinding(id: "toggleFullscreen", command: .fullscreen(.managed), binding: key)
        XCTAssertEqual(controller.addingNativeFullScreenKey(to: [taken]), [taken])
        controller.settings.fullScreen.replacesNative = false
        XCTAssertEqual(controller.addingNativeFullScreenKey(to: [own]), [own])
    }

    func testTheGreenButtonFillsTheDisplayAndTheAppNeverSeesTheClick() async throws {
        let fixture = try makeButtonFixture()
        XCTAssertTrue(try press(at: button.center, fixture))
        XCTAssertFalse(covers(fixture))
        XCTAssertTrue(try send(.leftMouseUp, at: button.center, fixture))
        await settle()
        XCTAssertTrue(covers(fixture))
        XCTAssertFalse(try send(.leftMouseUp, at: button.center, fixture))
    }

    func testAPressThatIsPulledOffTheGreenButtonDoesNothing() async throws {
        let fixture = try makeButtonFixture()
        XCTAssertTrue(try press(at: button.center, fixture))
        XCTAssertTrue(try send(.leftMouseDragged, at: CGPoint(x: 400, y: 400), fixture))
        XCTAssertTrue(try send(.leftMouseUp, at: CGPoint(x: 400, y: 400), fixture))
        await settle()
        XCTAssertFalse(covers(fixture))
    }

    func testTheSecondClickOfADoubleClickDoesNotTakeItBack() async throws {
        let fixture = try makeButtonFixture()
        XCTAssertTrue(try press(at: button.center, fixture))
        XCTAssertTrue(try send(.leftMouseUp, at: button.center, fixture))
        await settle()
        XCTAssertTrue(try press(at: button.center, clicks: 2, fixture))
        XCTAssertTrue(try send(.leftMouseUp, at: button.center, fixture))
        await settle()
        XCTAssertTrue(covers(fixture))
    }

    func testItCannotBePulledOutOfFullScreenWithThePointer() async throws {
        let fixture = try makeButtonFixture()
        fixture.handler.pressedMouseButtonsProvider = { 1 }
        func target() -> MouseEventHandler.ModifierMouseTarget? {
            fixture.handler.modifierMouseTarget(
                .left, at: fixture.frame.center, modifiers: .maskAlternate, windowIdUnderPointer: fixture.token.windowId
            )
        }
        XCTAssertEqual(target()?.token, fixture.token)
        XCTAssertTrue(fixture.controller.toggleDisplayCover(of: fixture.token))
        XCTAssertNil(target())
    }

    func testAPressIsForgottenWhenMacOSAlreadyGaveItToTheApp() throws {
        let fixture = try makeButtonFixture()
        fixture.handler.pressedMouseButtonsProvider = { 0 }
        for forget in [
            { fixture.handler.inputTapThread.forgetHeldLeftPress() }, { fixture.handler.recoverAfterTapDisable() }
        ] {
            XCTAssertTrue(try press(at: button.center, fixture))
            forget()
            XCTAssertFalse(try send(.leftMouseUp, at: button.center, fixture))
        }
    }

    func testTheKeyLeavesTheWindowBehindAloneWhenAnotherAppIsInFront() throws {
        let fixture = try makeReturnFixture()
        let manager = fixture.controller.workspaceManager
        XCTAssertTrue(manager.confirmManagedFocus(
            fixture.token, in: fixture.base.source, activateWorkspaceOnMonitor: false
        ))
        fixture.controller.commandHandler.frontmostAppPidProvider = { getpid() }
        fixture.controller.commandHandler.frontmostFocusedWindowTokenProvider = {
            WindowToken(pid: getpid(), windowId: 77)
        }
        manager.recordExternalFocus()
        XCTAssertEqual(fixture.controller.toggleFullScreenInWorkspace(), .notFound)
        XCTAssertFalse(fixture.covers)
        XCTAssertTrue(manager.confirmManagedFocus(
            fixture.token, in: fixture.base.source, activateWorkspaceOnMonitor: false
        ))
        XCTAssertEqual(fixture.controller.toggleFullScreenInWorkspace(), .executed)
        XCTAssertTrue(fixture.covers)
    }

    func testEveryOtherClickGoesToTheApp() throws {
        let fixture = try makeButtonFixture()
        var questions = 0
        fixture.controller.settings.gestures.mouseMoveModifier = .off
        fixture.handler.syncTapFilterSnapshot()
        fixture.controller.fullScreenButtonFrame = { [button] _ in
            questions += 1
            return button
        }
        XCTAssertFalse(try press(at: button.center, flags: .maskAlternate, fixture))
        XCTAssertFalse(try press(at: CGPoint(x: 500, y: 450), fixture))
        XCTAssertFalse(try press(at: CGPoint(x: 500, y: 310), fixture))
        XCTAssertEqual(questions, 0)
        XCTAssertFalse(try press(at: CGPoint(x: 236, y: 316), fixture))
        XCTAssertEqual(questions, 1)
        fixture.controller.fullScreenButtonFrame = { _ in nil }
        XCTAssertFalse(try press(at: button.center, fixture))
        XCTAssertFalse(try send(.leftMouseUp, at: button.center, fixture))
    }

    func testTheGreenButtonStaysWithMacOSWhenTheSwitchIsOffOrTheWindowIsNotGalenes() throws {
        let fixture = try makeButtonFixture()
        XCTAssertFalse(try press(at: button.center, windowId: 4242, fixture))
        fixture.controller.settings.fullScreen.replacesNative = false
        fixture.handler.syncTapFilterSnapshot()
        XCTAssertFalse(fixture.handler.inputTapThread.filterSnapshot.replacesFullScreenButton)
        XCTAssertFalse(try press(at: button.center, fixture))
    }

    func testAnAppInFullScreenIsBroughtBackOnceAndThenCoversTheDisplay() async throws {
        let fixture = try makeReturnFixture()
        enter(fixture)
        await settle()
        XCTAssertEqual(fixture.asked.count, 1)
        leave(fixture)
        await settle()
        XCTAssertTrue(fixture.covers)
        XCTAssertEqual(fixture.asked.count, 1)
    }

    func testAnAppThatSwapsItsWindowOnTheWayInIsBroughtBackToo() async throws {
        let fixture = try makeReturnFixture()
        let manager = fixture.controller.workspaceManager
        let new = WindowToken(pid: fixture.token.pid, windowId: fixture.token.windowId + 1)
        enter(fixture)
        XCTAssertNotNil(manager.rekeyWindow(
            from: fixture.token, to: new, newAXRef: WindowAdmissionTestSupport.axRef(for: new)
        ))
        commit(space: 2, windowId: new.windowId, fixture)
        await settle()
        XCTAssertEqual(fixture.asked.count, 1)
        commit(space: 1, windowId: new.windowId, fixture)
        manager.restoreNativeFullscreenRecord(for: new)
        await settle()
        XCTAssertEqual(manager.entry(for: new).map { fixture.controller.coversDisplay($0) }, true)
    }

    func testItsOwnButtonAlsoTakesTheAppOutOfFullScreen() async throws {
        let fixture = try makeReturnFixture()
        for expected in [true, false] {
            enter(fixture)
            await settle()
            leave(fixture)
            await settle()
            XCTAssertEqual(fixture.covers, expected)
            fixture.clock.time += 5
        }
        XCTAssertEqual(fixture.asked.count, 2)
    }

    func testAnAppThatGoesRightInAgainIsLeftAlone() async throws {
        let fixture = try makeReturnFixture()
        enter(fixture)
        await settle()
        leave(fixture)
        await settle()
        fixture.clock.time += 1
        enter(fixture)
        await settle()
        XCTAssertEqual(fixture.asked.count, 1)
        leave(fixture)
        await settle()
        XCTAssertEqual(fixture.asked.count, 1)
    }

    func testAnAppThatKeepsTryingIsLeftAloneToo() async throws {
        let fixture = try makeReturnFixture()
        for _ in 0 ..< 10 {
            enter(fixture)
            await settle()
            leave(fixture)
            await settle()
            fixture.clock.time += 3
        }
        XCTAssertLessThanOrEqual(fixture.asked.count, 6)
        XCTAssertGreaterThanOrEqual(fixture.asked.count, NativeFullScreenReturn.returnsWithinRecent)
    }

    func testAnAppThatDoesNotComeOutIsAskedOnlyOnce() async throws {
        let fixture = try makeReturnFixture()
        enter(fixture)
        await settle()
        fixture.clock.time += 60
        XCTAssertTrue(fixture.controller.workspaceManager.markNativeFullscreenSuspended(fixture.token))
        await settle()
        XCTAssertEqual(fixture.asked.count, 1)
        leave(fixture)
        await settle()
        XCTAssertFalse(fixture.covers)
    }

    func testGalenesOwnActionForMacOSFullScreenIsNotCaught() async throws {
        let fixture = try makeReturnFixture()
        let manager = fixture.controller.workspaceManager
        XCTAssertTrue(manager.requestNativeFullscreenEnter(fixture.token, in: fixture.base.source))
        enter(fixture)
        await settle()
        XCTAssertTrue(fixture.asked.isEmpty)
    }

    func testWebContentAndASwitchedOffSettingAreLeftAlone() async throws {
        for change in [
            { (fixture: ReturnFixture) in fixture.controller.nativeFullScreenReturn.showsWebContent = { _ in true } },
            { (fixture: ReturnFixture) in fixture.controller.settings.fullScreen.bringsAppsBack = false }
        ] {
            let fixture = try makeReturnFixture()
            change(fixture)
            enter(fixture)
            await settle()
            XCTAssertTrue(fixture.asked.isEmpty)
            leave(fixture)
            await settle()
            XCTAssertFalse(fixture.covers)
        }
    }

    func testAWindowThatNeverReachesItsFullScreenSpaceIsLeftAlone() async throws {
        let fixture = try makeReturnFixture()
        XCTAssertTrue(fixture.controller.workspaceManager.markNativeFullscreenSuspended(fixture.token))
        await settle()
        XCTAssertTrue(fixture.asked.isEmpty)
        XCTAssertEqual(fixture.clock.pauses, NativeFullScreenReturn.stepsToArrive)
    }

    func testBrowsersAndElectronAppsShowWebContent() throws {
        let root = TestTemporaryDirectory.make(prefix: "WebContentApps")
        let electron = root.appending(path: "Notes.app")
        let plain = root.appending(path: "Player.app")
        for (app, framework) in [(electron, "Electron Framework.framework"), (plain, "Sparkle.framework")] {
            try FileManager.default.createDirectory(
                at: app.appending(path: "Contents/Frameworks/" + framework), withIntermediateDirectories: true
            )
        }
        XCTAssertTrue(WebContentApps.contains(electron, browsers: []))
        XCTAssertFalse(WebContentApps.contains(plain, browsers: [electron]))
        XCTAssertTrue(WebContentApps.contains(plain, browsers: [plain]))
    }

    private func makeButtonFixture() throws -> FloatingPointerDragTests.Fixture {
        let fixture = try FloatingPointerDragTests.makeFixture(in: self)
        let bounds = CGRect(x: 200, y: 300, width: 400, height: 300)
        let id = fixture.token.windowId
        fixture.handler.inputTapThread.windowBoundsProvider = { $0 == id || $0 == 4242 ? bounds : nil }
        fixture.controller.fullScreenButtonFrame = { [button] _ in button }
        fixture.controller.axManager.confirmFrameWrite(for: id, frame: fixture.frame)
        fixture.handler.syncTapFilterSnapshot()
        return fixture
    }

    private func covers(_ fixture: FloatingPointerDragTests.Fixture) -> Bool {
        fixture.base.manager.floatingState(for: fixture.token)?.coversDisplay == true
    }

    private func press(
        at point: CGPoint, clicks: Int64 = 1, flags: CGEventFlags = [], windowId: Int? = nil,
        _ fixture: FloatingPointerDragTests.Fixture
    ) throws -> Bool {
        try send(.leftMouseDown, at: point, clicks: clicks, flags: flags, windowId: windowId, fixture)
    }

    private func send(
        _ type: CGEventType, at point: CGPoint, clicks: Int64 = 1, flags: CGEventFlags = [], windowId: Int? = nil,
        _ fixture: FloatingPointerDragTests.Fixture
    ) throws -> Bool {
        let event = try XCTUnwrap(CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left
        ))
        event.flags = flags
        event.setIntegerValueField(.mouseEventClickState, value: clicks)
        event.setIntegerValueField(
            .mouseEventWindowUnderMousePointerThatCanHandleThisEvent,
            value: Int64(windowId ?? fixture.token.windowId)
        )
        return MouseEventHandler.processTapCallback(type: type, event: event)
    }

    private func settle() async {
        for _ in 0 ..< 200 { await Task.yield() }
    }

    @MainActor
    private final class Asked {
        var count = 0
        var isEmpty: Bool {
            count == 0
        }
    }

    @MainActor
    private final class Clock {
        var time: TimeInterval = 1000
        var pauses = 0
    }

    @MainActor
    private struct ReturnFixture {
        let base: CrossDisplayDragTests.Fixture
        let token: WindowToken
        let asked: Asked
        let clock: Clock

        var controller: WMController {
            base.controller
        }

        var covers: Bool {
            controller.workspaceManager.entry(for: token).map { controller.coversDisplay($0) } == true
        }
    }

    private func makeReturnFixture() throws -> ReturnFixture {
        let base = try CrossDisplayDragTests().makeFixture([.dwindle, .dwindle], sourceOrientation: .horizontal)
        let token = CrossDisplayDragTests().addWindow(41_900, to: base.source, pid: 965_944, base)
        let asked = Asked()
        let clock = Clock()
        let controller = base.controller
        controller.hasStartedServices = true
        controller.settings.fullScreen.bringsAppsBack = true
        controller.layoutRefreshController.layoutState.hasCompletedInitialRefresh = true
        controller.commandHandler.nativeFullscreenSetter = { _, fullscreen in
            XCTAssertFalse(fullscreen)
            asked.count += 1
            return true
        }
        controller.nativeFullScreenReturn.showsWebContent = { _ in false }
        controller.nativeFullScreenReturn.now = { clock.time }
        controller.nativeFullScreenReturn.sleep = { _ in
            clock.pauses += 1
            await Task.yield()
            try Task.checkCancellation()
        }
        addTeardownBlock { @MainActor in
            controller.nativeFullScreenReturn.stop()
            controller.hasStartedServices = false
            base.handler.cleanup()
            controller.layoutRefreshController.resetState()
            controller.axManager.cleanup()
            controller.surfaceReconciler.cleanup()
        }
        return ReturnFixture(base: base, token: token, asked: asked, clock: clock)
    }

    private func enter(_ fixture: ReturnFixture) {
        commit(space: 2, fixture)
        fixture.controller.workspaceManager.markNativeFullscreenSuspended(fixture.token)
    }

    private func leave(_ fixture: ReturnFixture) {
        commit(space: 1, fixture)
        fixture.controller.workspaceManager.restoreNativeFullscreenRecord(for: fixture.token)
    }

    private func commit(space: UInt64, windowId: Int? = nil, _ fixture: ReturnFixture) {
        fixture.controller.workspaceManager.commitSpaceTopology(SpaceTopology(
            displays: [.init(displayIdentifier: "test-display", spaceIds: [1, 2], currentSpaceId: space)],
            activeSpaceId: space, fullscreenSpaceIds: [2], windowSpace: [windowId ?? fixture.token.windowId: space]
        ))
    }
}
