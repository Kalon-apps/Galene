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
}
