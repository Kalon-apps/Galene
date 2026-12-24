// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import Galene
import XCTest

@MainActor
final class FloatingPointerDragTests: XCTestCase {
    func testTheModifierMovesAFloatingWindowOnceForEveryScreenRefresh() throws {
        let fixture = try makeFixture()
        let tap = fixture.handler.inputTapThread
        let start = fixture.frame.center
        XCTAssertNil(tap.evaluateTap(type: .leftMouseDown, event: try fixture.event(.leftMouseDown, at: start)))
        for travel in [20, 60, 100] {
            let point = CGPoint(x: start.x + CGFloat(travel), y: start.y - 30)
            XCTAssertNil(tap.evaluateTap(type: .leftMouseDragged, event: try fixture.event(.leftMouseDragged, at: point)))
        }
        fixture.controller.eventIntake.drainNow()
        XCTAssertTrue(fixture.handler.state.isMoving)
        XCTAssertEqual(fixture.storedFrame, fixture.frame)

        fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId + 7)
        XCTAssertEqual(fixture.storedFrame, fixture.frame)
        fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
        XCTAssertEqual(fixture.storedFrame, fixture.frame.offsetBy(dx: 100, dy: -30))

        let end = CGPoint(x: start.x + 120, y: start.y - 40)
        XCTAssertNil(tap.evaluateTap(type: .leftMouseUp, event: try fixture.event(.leftMouseUp, at: end)))
        fixture.controller.eventIntake.drainNow()
        XCTAssertEqual(fixture.storedFrame, fixture.frame.offsetBy(dx: 120, dy: -40))
        XCTAssertFalse(fixture.handler.state.isMoving)
        XCTAssertNil(fixture.handler.state.floatingDrag)
        XCTAssertNil(fixture.controller.layoutRefreshController.layoutState.modifierResizeDisplayId)
        XCTAssertNil(tap.filterSnapshot.activeCapture)
    }

    func testAClickOnAFloatingWindowReachesTheApp() throws {
        let fixture = try makeFixture()
        let tap = fixture.handler.inputTapThread
        let down = try fixture.event(.leftMouseDown, at: fixture.frame.center)
        let up = try fixture.event(.leftMouseUp, at: fixture.frame.center)
        var returned: [CGEvent] = []
        XCTAssertNil(tap.evaluateTap(type: .leftMouseDown, event: down) { returned.append($0) })
        XCTAssertTrue(tap.evaluateTap(type: .leftMouseUp, event: up) { returned.append($0) } === up)
        XCTAssertEqual(returned.map(\.location), [down.location])
        fixture.controller.eventIntake.drainNow()
        XCTAssertNil(fixture.handler.state.floatingDrag)
        XCTAssertEqual(fixture.storedFrame, fixture.frame)
    }

    func testAFloatingWindowJoinsTheDisplayItIsDroppedOn() throws {
        let fixture = try makeFixture()
        let other = fixture.base.monitors[1]
        let start = fixture.frame.center
        XCTAssertTrue(fixture.beginMove(at: start))
        fixture.handler.handleModifierMouseMove(at: other.frame.center, released: true)

        let entry = try XCTUnwrap(fixture.base.manager.entry(for: fixture.token))
        XCTAssertEqual(fixture.base.manager.monitorIdShowingWorkspace(entry.workspaceId), other.id)
        XCTAssertEqual(fixture.storedFrame?.center, other.frame.center)
    }

    func testTheTopOfAMovedWindowStaysBelowTheMenuBar() throws {
        let fixture = try makeFixture()
        let start = fixture.frame.center
        XCTAssertTrue(fixture.beginMove(at: start))
        fixture.handler.handleModifierMouseMove(
            at: CGPoint(x: start.x, y: fixture.monitor.frame.maxY - 1), released: true
        )
        XCTAssertEqual(fixture.storedFrame?.maxY, fixture.monitor.visibleFrame.maxY)
        XCTAssertEqual(fixture.storedFrame?.size, fixture.frame.size)
    }

    func testAFloatingDragEndsWhenItsWindowOrItsWorkspaceGoesAway() throws {
        for ending in ["window", "suppressed", "tiled", "screens"] {
            let fixture = try makeFixture()
            let start = fixture.frame.center
            XCTAssertTrue(fixture.beginMove(at: start))
            fixture.handler.handleModifierMouseMove(at: CGPoint(x: start.x + 50, y: start.y), released: false)
            switch ending {
            case "window": fixture.handler.discardNativeTitleBarDrag(for: fixture.token)
            case "suppressed": fixture.controller.isLockScreenActive = true
            case "tiled": XCTAssertTrue(fixture.base.manager.setWindowMode(.tiling, for: fixture.token))
            default:
                fixture.base.manager.applyMonitorConfigurationChange(Array(fixture.base.monitors.prefix(1)))
            }
            fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
            XCTAssertNil(fixture.handler.state.floatingDrag, ending)
            XCTAssertFalse(fixture.handler.state.isMoving, ending)
            XCTAssertNil(fixture.controller.layoutRefreshController.layoutState.modifierResizeDisplayId, ending)
        }
    }

    func testResizedEdgesFollowThePointerAndTheOppositeOnesStay() {
        let start = CGRect(x: 100, y: 100, width: 400, height: 300)
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 870)
        func frame(_ edges: ResizeEdge, dx: CGFloat, dy: CGFloat, limits: WindowSizeConstraints? = nil) -> CGRect {
            makeDrag(edges, startFrame: start, constraints: limits)
                .frame(at: CGPoint(x: dx, y: dy), visibleFrame: visible)
        }
        XCTAssertEqual(
            frame([.right, .top], dx: 40, dy: 30), CGRect(x: 100, y: 100, width: 440, height: 330)
        )
        XCTAssertEqual(
            frame([.left, .bottom], dx: 40, dy: 30), CGRect(x: 140, y: 130, width: 360, height: 270)
        )
        XCTAssertEqual(frame([.right, .top], dx: 0, dy: 900).maxY, visible.maxY)
        let limits = WindowSizeConstraints(
            minSize: CGSize(width: 350, height: 250), maxSize: CGSize(width: 500, height: 320), isFixed: false
        )
        XCTAssertEqual(
            frame([.left, .bottom], dx: 900, dy: 900, limits: limits),
            CGRect(x: 150, y: 150, width: 350, height: 250)
        )
        XCTAssertEqual(
            frame([.left, .top], dx: -900, dy: 900, limits: limits),
            CGRect(x: 0, y: 100, width: 500, height: 320)
        )
    }

    func testARefusedSizeBecomesTheLimitOnlyWhenTheAppRepeatsIt() {
        var drag = makeDrag([.left, .top], startFrame: CGRect(x: 0, y: 0, width: 600, height: 400), constraints: nil)
        for target: CGFloat in [560, 540] { drag.width.note(target: target, observed: 600) }
        XCTAssertLessThan(drag.width.minimum, 600)
        drag.width.note(target: 520, observed: 520)
        for target: CGFloat in [420, 400, 380] { drag.width.note(target: target, observed: 450) }
        XCTAssertEqual(drag.width.minimum, 450)
        for target: CGFloat in [725, 735, 745] { drag.width.note(target: target, observed: 704) }
        XCTAssertEqual(drag.width.maximum, 704)
        for _ in 0 ..< 5 { drag.height.note(target: 390, observed: 384) }
        XCTAssertEqual(drag.height.maximum, .infinity)
    }

    private func makeDrag(
        _ edges: ResizeEdge, startFrame: CGRect, constraints: WindowSizeConstraints?
    ) -> FloatingDrag {
        FloatingDrag(
            token: WindowToken(pid: 1, windowId: 1), displayId: 1, monitorRevision: 0, edges: edges,
            startLocation: .zero, startFrame: startFrame, constraints: constraints
        )
    }

    @MainActor
    struct Fixture {
        let base: CrossDisplayDragTests.Fixture
        let token: WindowToken
        let frame: CGRect

        var handler: MouseEventHandler {
            base.handler
        }

        var controller: WMController {
            base.controller
        }

        var monitor: Monitor {
            base.monitors[0]
        }

        var storedFrame: CGRect? {
            base.manager.floatingState(for: token)?.lastFrame
        }

        func beginMove(at point: CGPoint) -> Bool {
            handler.beginModifierMouseInteraction(
                .left, at: point, modifiers: .maskAlternate, windowIdUnderPointer: token.windowId
            )
        }

        func event(_ type: CGEventType, at point: CGPoint) throws -> CGEvent {
            let event = try XCTUnwrap(CGEvent(
                mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: ScreenCoordinateSpace.toWindowServer(point: point), mouseButton: .left
            ))
            event.flags = .maskAlternate
            event.setIntegerValueField(
                .mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(token.windowId)
            )
            return event
        }
    }

    private func makeFixture() throws -> Fixture {
        try Self.makeFixture(in: self)
    }

    static func makeFixture(in test: XCTestCase) throws -> Fixture {
        let base = try CrossDisplayDragTests().makeFixture([.dwindle, .dwindle], sourceOrientation: .horizontal)
        let manager = base.manager
        let pid: pid_t = 965_922
        let windowId = Int(CGWindowID.max) - 40
        let token = manager.addWindow(
            WindowAdmissionTestSupport.axRef(for: WindowToken(pid: pid, windowId: windowId)),
            pid: pid, windowId: windowId, to: base.source, mode: .floating
        )
        let frame = CGRect(x: 200, y: 200, width: 400, height: 300)
        manager.updateFloatingGeometry(frame: frame, for: token, referenceMonitor: base.monitors[0])
        let handler = base.handler
        let previous = MouseEventHandler._instance
        MouseEventHandler._instance = handler
        base.controller.eventIntake.open(sink: base.controller.eventInterpreter)
        base.controller.settings.gestures.mouseMoveModifier = .option
        base.controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
        handler.pressedMouseButtonsProvider = { MouseEventHandler.MouseButton.left.pressedMask }
        handler.nativeWindowFrameProvider = { _ in nil }
        handler.topmostWindowIdProvider = { _ in windowId }
        handler.syncTapFilterSnapshot()
        test.addTeardownBlock { @MainActor in
            base.controller.eventIntake.close()
            base.controller.hasStartedServices = false
            handler.cleanup()
            base.controller.layoutRefreshController.resetState()
            base.controller.axManager.cleanup()
            base.controller.surfaceReconciler.cleanup()
            MouseEventHandler._instance = previous
        }
        return Fixture(base: base, token: token, frame: frame)
    }
}
