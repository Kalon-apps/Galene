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
                .frame(at: CGPoint(x: dx, y: dy), top: visible.maxY)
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

    func testASizeTheAppRefusesNeverMovesTheOppositeEdges() throws {
        let fixture = try makeFixture()
        let pointer = PointerResizeTests.Pointer()
        pointer.windowId = fixture.token.windowId
        pointer.location = CGPoint(x: fixture.frame.minX + 30, y: fixture.frame.maxY - 30)
        pointer.install(on: fixture.base)
        var now: TimeInterval = 10
        let smallest: CGFloat = 350
        fixture.handler.liveDragClock = { now }
        fixture.handler.nativeWindowFrameProvider = { _ in
            let asked = fixture.storedFrame ?? fixture.frame
            return CGRect(
                x: asked.minX, y: asked.maxY - max(asked.height, 260),
                width: max(asked.width, smallest), height: max(asked.height, 260)
            )
        }
        XCTAssertTrue(fixture.handler.beginPointerResize())
        func drag(by travel: CGFloat, ticks: Int) {
            for _ in 0 ..< ticks {
                now += 0.02
                pointer.location.x += travel
                pointer.location.y -= travel
                fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
            }
        }
        func shown() throws -> CGRect {
            try XCTUnwrap(fixture.handler.nativeWindowFrameProvider(
                WindowAdmissionTestSupport.axRef(for: fixture.token)
            ))
        }
        drag(by: 10, ticks: 5)
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 250, y: 200, width: 350, height: 250))
        drag(by: 10, ticks: 20)
        XCTAssertEqual(try shown().maxX, fixture.frame.maxX)
        XCTAssertEqual(try shown().minY, fixture.frame.minY)
        drag(by: -10, ticks: 22)
        drag(by: 0, ticks: 2)
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 230, y: 200, width: 370, height: 270))
        drag(by: 10, ticks: 20)
        fixture.handler.finishPointerResize()
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 250, y: 200, width: 350, height: 260))
    }

    func testARefusalReportedAfterTheEndPutsTheOppositeEdgesBack() throws {
        let fixture = try makeFixture()
        let pointer = PointerResizeTests.Pointer()
        pointer.windowId = fixture.token.windowId
        let start = CGPoint(x: fixture.frame.minX + 30, y: fixture.frame.midY - 30)
        pointer.location = start
        pointer.install(on: fixture.base)
        XCTAssertTrue(fixture.handler.beginPointerResize())
        let drag = try XCTUnwrap(fixture.handler.state.floatingDrag)
        pointer.location = CGPoint(x: start.x + 200, y: start.y)
        fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
        let asked = CGRect(x: 400, y: 200, width: 200, height: 300)
        XCTAssertEqual(fixture.storedFrame, asked)
        fixture.handler.finishPointerResize()
        let window = WindowAdmissionTestSupport.axRef(for: fixture.token)
        let observed = CGRect(x: 400, y: 200, width: 350, height: 300)
        func result(_ reason: AXFrameWriteFailureReason?) -> AXFrameApplyResult {
            AXFrameApplyResult(
                pid: fixture.token.pid, windowId: fixture.token.windowId, expectedWindow: window,
                targetFrame: asked, currentFrameHint: nil,
                writeResult: AXFrameWriteResult(
                    observedFrame: observed, writeOrder: .sizeThenPosition, sizeError: .success,
                    positionError: .success, failureReason: reason
                )
            )
        }
        fixture.handler.anchorRefusedSize(result(.cancelled), of: drag)
        XCTAssertEqual(fixture.storedFrame, asked)
        fixture.handler.anchorRefusedSize(result(.verificationMismatch), of: drag)
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 250, y: 200, width: 350, height: 300))

        fixture.base.manager.updateFloatingGeometry(frame: asked, for: fixture.token)
        fixture.handler.anchorRefusedSize(result(nil), of: drag)
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 250, y: 200, width: 350, height: 300))

        fixture.base.manager.updateFloatingGeometry(frame: fixture.frame, for: fixture.token)
        fixture.handler.anchorRefusedSize(result(.verificationMismatch), of: drag)
        XCTAssertEqual(fixture.storedFrame, fixture.frame)
    }

    func testAMovedWindowStaysBelowTheTopOfALowerDisplay() throws {
        let fixture = try makeFixture()
        let laptop = fixture.base.monitors[0]
        let tall = Monitor(
            id: fixture.base.monitors[1].id, displayId: fixture.base.monitors[1].displayId,
            frame: CGRect(x: laptop.frame.maxX, y: 0, width: 1600, height: laptop.frame.height + 600),
            visibleFrame: CGRect(x: laptop.frame.maxX, y: 0, width: 1600, height: laptop.frame.height + 580),
            hasNotch: false, name: "Tall"
        )
        fixture.base.manager.applyMonitorConfigurationChange([laptop, tall])
        let frame = CGRect(x: tall.frame.minX + 100, y: tall.visibleFrame.maxY - 900, width: 500, height: 900)
        fixture.base.manager.updateFloatingGeometry(frame: frame, for: fixture.token, referenceMonitor: tall)
        fixture.handler.nativeWindowFrameProvider = { _ in frame }
        XCTAssertTrue(fixture.beginMove(at: CGPoint(x: frame.midX, y: frame.minY + 50)))
        fixture.handler.handleModifierMouseMove(
            at: CGPoint(x: laptop.frame.midX, y: laptop.frame.maxY - 100), released: true
        )
        XCTAssertEqual(fixture.storedFrame?.maxY, laptop.visibleFrame.maxY)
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
