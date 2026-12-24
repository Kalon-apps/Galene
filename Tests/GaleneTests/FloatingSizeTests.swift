// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import GaleneAutomation
import GaleneIPC
import XCTest

@MainActor
final class FloatingSizeTests: XCTestCase {
    private let tile = CGRect(x: 10, y: 10, width: 1580, height: 880)

    func testAWindowMadeToFloatTakesItsShareOfItsOwnDisplayAndIsCentered() throws {
        for layout in [LayoutType.dwindle, .niri] {
            for display in 0 ... 1 {
                let fixture = try makeFixture([layout, layout])
                let token = fixture.addTile(on: display)
                fixture.float(token)
                let area = fixture.area(on: display)
                let frame = try XCTUnwrap(fixture.floatingFrame(token))
                XCTAssertEqual(frame.width, (area.width * 0.6).rounded(), "\(layout) \(display)")
                XCTAssertEqual(frame.height, (area.height * 0.7).rounded(), "\(layout) \(display)")
                XCTAssertEqual(frame.midX, area.midX, accuracy: 1, "\(layout) \(display)")
                XCTAssertEqual(frame.midY, area.midY, accuracy: 1, "\(layout) \(display)")
            }
        }
    }

    func testTheShortcutGalenectlAndScriptsAllGiveTheSetSize() throws {
        for way in ["shortcut", "action"] {
            let fixture = try makeFixture()
            fixture.controller.settings.floating.widthPercent = 50
            fixture.controller.settings.floating.heightPercent = 40
            let token = fixture.addTile()
            if way == "shortcut" {
                XCTAssertTrue(fixture.base.manager.confirmManagedFocus(
                    token, in: fixture.base.source, activateWorkspaceOnMonitor: false
                ))
                XCTAssertEqual(fixture.controller.toggleFocusedWindowFloating(), .executed)
            } else {
                XCTAssertEqual(fixture.controller.performWindowAction(.toggleFloating, on: token), .executed)
            }
            let area = fixture.area()
            XCTAssertEqual(
                fixture.floatingFrame(token)?.size,
                CGSize(width: (area.width * 0.5).rounded(), height: (area.height * 0.4).rounded()), way
            )
        }
    }

    func testAMovedOrResizedWindowComesBackToThatPlace() throws {
        for way in ["observed", "script"] {
            let fixture = try makeFixture()
            let token = fixture.addTile()
            fixture.float(token)
            let chosen = CGRect(x: 120, y: 90, width: 610, height: 470)
            if way == "observed" {
                fixture.observe(token, at: chosen)
            } else {
                let handle = try XCTUnwrap(fixture.base.manager.handle(for: token))
                XCTAssertTrue(fixture.controller.placeFloatingWindow(handle, frame: chosen))
            }
            fixture.tile(token, observed: chosen)
            fixture.float(token)
            XCTAssertEqual(fixture.floatingFrame(token), chosen, way)
            fixture.tile(token, observed: chosen)
            fixture.float(token)
            XCTAssertEqual(fixture.floatingFrame(token), chosen, way)
        }
    }

    func testAWindowMovedWithThePointerComesBackToThatPlace() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let start = try XCTUnwrap(fixture.floatingFrame(token))
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: start)
        fixture.base.handler.topmostWindowIdProvider = { _ in token.windowId }
        fixture.base.handler.nativeWindowFrameProvider = { _ in nil }
        fixture.controller.settings.gestures.mouseMoveModifier = .option
        XCTAssertTrue(fixture.base.handler.beginModifierMouseInteraction(
            .left, at: start.center, modifiers: .maskAlternate, windowIdUnderPointer: token.windowId
        ))
        fixture.base.handler.handleModifierMouseMove(
            at: CGPoint(x: start.midX + 80, y: start.midY - 60), released: true
        )
        let moved = start.offsetBy(dx: 80, dy: -60)
        XCTAssertEqual(fixture.floatingFrame(token), moved)
        fixture.tile(token, observed: moved)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), moved)
    }

    func testASizeThatOnlyCameFromTilingIsNeverRemembered() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let given = try XCTUnwrap(fixture.floatingFrame(token))
        fixture.tile(token, observed: tile)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), given)
        fixture.controller.settings.floating.widthPercent = 30
        fixture.tile(token, observed: given)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token)?.width, (fixture.area().width * 0.3).rounded())
    }

    func testASizeNobodyDraggedToIsNotRemembered() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let given = try XCTUnwrap(fixture.floatingFrame(token))
        let display = fixture.base.monitors[0].frame
        fixture.observe(token, at: display, sincePointerDrag: 5)
        fixture.tile(token, observed: display)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), given)
    }

    func testAFullScreenInBetweenDoesNotReplaceTheRememberedSize() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let chosen = CGRect(x: 120, y: 90, width: 610, height: 470)
        fixture.observe(token, at: chosen)
        fixture.observe(token, at: fixture.base.monitors[0].frame, sincePointerDrag: 5)
        fixture.tile(token, observed: chosen)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), chosen)
    }

    func testAPlaceTheAppNeverTookKeepsTheRememberedOne() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let chosen = CGRect(x: 120, y: 90, width: 610, height: 470)
        fixture.observe(token, at: chosen)
        fixture.tile(token, observed: chosen)
        fixture.float(token)
        while let write = WindowAdmissionTestSupport.frameRequest(
            fixture.controller.axManager.frameLedger, pid: token.pid,
            window: WindowAdmissionTestSupport.axRef(for: token), frame: chosen, isRetry: true
        ) {
            fixture.controller.axManager.handleFrameApplyResults([
                WindowAdmissionTestSupport.verificationMismatchFrameResult(request: write, observed: tile)
            ])
        }
        _ = fixture.controller.axManager.cancelPendingFrameRetry(for: token.windowId)
        XCTAssertFalse(fixture.controller.axManager.isAwaitingFrameWrite(token.windowId))
        XCTAssertNotNil(fixture.controller.axManager.recentFrameWriteFailure(for: token.windowId))
        XCTAssertEqual(fixture.floatingFrame(token), chosen)
        fixture.tile(token, observed: tile)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), chosen)
    }

    func testFloatingAnotherWayInBetweenEndsTheRemembering() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let chosen = CGRect(x: 120, y: 90, width: 610, height: 470)
        fixture.observe(token, at: chosen)
        fixture.tile(token, observed: chosen)
        XCTAssertTrue(fixture.controller.transitionWindowMode(for: token, to: .floating, observedFrame: tile))
        XCTAssertTrue(fixture.controller.transitionWindowMode(for: token, to: .tiling, observedFrame: tile))
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token)?.width, (fixture.area().width * 0.6).rounded())
    }

    func testAToggleBackBeforeTheWindowTookItsPlaceKeepsTheRememberedOne() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let chosen = CGRect(x: 120, y: 90, width: 610, height: 470)
        fixture.observe(token, at: chosen)
        fixture.tile(token, observed: chosen)
        fixture.float(token)
        fixture.tile(token, observed: tile)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), chosen)
    }

    func testARememberedPlaceGoesAlongToAnotherDisplayAndStaysInside() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let chosen = CGRect(x: 900, y: 400, width: 650, height: 480)
        fixture.observe(token, at: chosen)
        fixture.tile(token, observed: chosen)
        fixture.controller.reassignManagedWindow(token, to: fixture.base.workspaces[1])
        fixture.float(token)
        let frame = try XCTUnwrap(fixture.floatingFrame(token))
        XCTAssertEqual(frame.size, chosen.size)
        XCTAssertTrue(fixture.area(on: 1).contains(frame), "\(frame)")
    }

    func testARememberedPlaceIsPutBackInsideTheUsableArea() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.gaps.outerGapLeft = 40
        fixture.controller.settings.gaps.outerGapTop = 60
        fixture.controller.updateMonitorGapSettings()
        let token = fixture.addTile()
        fixture.float(token)
        let outside = CGRect(x: -200, y: 0, width: 1800, height: 900)
        fixture.observe(token, at: outside)
        fixture.tile(token, observed: outside)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token), fixture.area())
    }

    func testTheSizeRespectsWhatTheAppAllows() throws {
        let cases: [(WindowSizeConstraints, CGSize)] = [
            (.fixed(size: CGSize(width: 420, height: 260)), CGSize(width: 420, height: 260)),
            (
                WindowSizeConstraints(
                    minSize: CGSize(width: 1200, height: 100), maxSize: CGSize(width: 0, height: 300), isFixed: false
                ),
                CGSize(width: 1200, height: 300)
            )
        ]
        for (limits, size) in cases {
            let fixture = try makeFixture()
            let token = fixture.addTile()
            fixture.base.manager.setCachedConstraints(limits, for: token)
            fixture.float(token)
            let frame = try XCTUnwrap(fixture.floatingFrame(token))
            XCTAssertEqual(frame.size, size)
            XCTAssertEqual(frame.midX, fixture.area().midX, accuracy: 1)
            XCTAssertEqual(frame.midY, fixture.area().midY, accuracy: 1)
        }
    }

    func testASizeTheAppRefusesEndsCentered() throws {
        for reason in [AXFrameWriteFailureReason.verificationMismatch, nil] {
            let fixture = try makeFixture()
            let token = fixture.addTile()
            fixture.float(token)
            let asked = try XCTUnwrap(fixture.floatingFrame(token))
            let taken = CGSize(width: 1300, height: 860)
            let result = fixture.answer(token, asked: asked, observed: CGRect(origin: asked.origin, size: taken), reason)
            fixture.controller.centerRefusedSize(result, of: token, before: tile)
            let frame = try XCTUnwrap(fixture.floatingFrame(token))
            XCTAssertEqual(frame.size, taken)
            XCTAssertEqual(frame.midX, fixture.area().midX, accuracy: 1)
            XCTAssertEqual(frame.midY, fixture.area().midY, accuracy: 1)
            XCTAssertTrue(fixture.area().contains(frame))

            fixture.tile(token, observed: frame)
            fixture.float(token)
            XCTAssertEqual(fixture.floatingFrame(token), asked)
        }
    }

    func testTheAnswerOfTheAppIsWaitedFor() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let asked = try XCTUnwrap(fixture.floatingFrame(token))
        let taken = CGRect(origin: asked.origin, size: CGSize(width: 1300, height: 860))
        for _ in 0 ..< 6 where fixture.floatingFrame(token) == asked {
            let write = try XCTUnwrap(WindowAdmissionTestSupport.frameRequest(
                fixture.controller.axManager.frameLedger, pid: token.pid,
                window: WindowAdmissionTestSupport.axRef(for: token), frame: asked, isRetry: true
            ))
            fixture.controller.axManager.handleFrameApplyResults([
                WindowAdmissionTestSupport.verificationMismatchFrameResult(request: write, observed: taken)
            ])
        }
        XCTAssertEqual(fixture.floatingFrame(token)?.size, taken.size)
        XCTAssertEqual(try XCTUnwrap(fixture.floatingFrame(token)).midX, fixture.area().midX, accuracy: 1)
    }

    func testAWindowThatHasNotMovedYetIsNotTakenForARefusal() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let asked = try XCTUnwrap(fixture.floatingFrame(token))
        fixture.controller.centerRefusedSize(
            fixture.answer(token, asked: asked, observed: tile, .verificationMismatch), of: token, before: tile
        )
        XCTAssertEqual(fixture.floatingFrame(token), asked)
    }

    func testTheSmallestSizeOfARuleIsRespected() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.setMinimum(CGSize(width: 1200, height: 800), of: token)
        fixture.float(token)
        XCTAssertEqual(fixture.floatingFrame(token)?.size, CGSize(width: 1200, height: 800))
    }

    func testARefusalThatComesTooLateChangesNothing() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        fixture.float(token)
        let asked = try XCTUnwrap(fixture.floatingFrame(token))
        let late = CGRect(origin: asked.origin, size: CGSize(width: 1300, height: 860))
        fixture.controller.centerRefusedSize(fixture.answer(token, asked: asked, observed: late, .cancelled), of: token, before: tile)
        XCTAssertEqual(fixture.floatingFrame(token), asked)
        let chosen = CGRect(x: 120, y: 90, width: 610, height: 470)
        fixture.observe(token, at: chosen)
        let refusal = fixture.answer(token, asked: asked, observed: late, .verificationMismatch)
        fixture.controller.centerRefusedSize(refusal, of: token, before: tile)
        XCTAssertEqual(fixture.floatingFrame(token), chosen)
        fixture.tile(token, observed: chosen)
        fixture.controller.centerRefusedSize(refusal, of: token, before: tile)
        XCTAssertNil(fixture.floatingFrame(token))
    }

    func testSwitchedOffTheWindowKeepsTheSizeOfItsTile() throws {
        for remembered in [false, true] {
            let fixture = try makeFixture()
            fixture.controller.settings.floating.resizeOnToggle = false
            let token = fixture.addTile()
            if remembered {
                fixture.controller.settings.floating.resizeOnToggle = true
                fixture.float(token)
                fixture.observe(token, at: CGRect(x: 120, y: 90, width: 610, height: 470))
                fixture.tile(token, observed: tile)
                fixture.controller.settings.floating.resizeOnToggle = false
            }
            let half = CGRect(x: 10, y: 10, width: 700, height: 500)
            fixture.base.manager.setCachedConstraints(.unconstrained, for: token)
            fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: half)
            fixture.float(token)
            XCTAssertEqual(fixture.floatingFrame(token), half.offsetBy(dx: 50, dy: 50))
        }
    }

    func testOnlyTheToggleGivesTheSetSize() throws {
        let fixture = try makeFixture()
        let half = CGRect(x: 10, y: 10, width: 700, height: 500)
        let byRule = fixture.addTile()
        XCTAssertTrue(fixture.controller.transitionWindowMode(for: byRule, to: .floating, observedFrame: half))
        XCTAssertEqual(fixture.floatingFrame(byRule), half.offsetBy(dx: 50, dy: 50))

        let scratchpad = fixture.addTile()
        XCTAssertTrue(fixture.controller.prepareWindowForScratchpadAssignment(
            scratchpad, preferredMonitor: nil, observedFrame: half, allowLiveFrameFallback: false
        ))
        XCTAssertEqual(fixture.floatingFrame(scratchpad), half)
    }

    @MainActor
    private struct Fixture {
        let base: CrossDisplayDragTests.Fixture
        let ids: Ids

        final class Ids {
            var next = Int(CGWindowID.max) - 900
            var shown = CGRect(x: 10, y: 10, width: 1580, height: 880)
        }

        var controller: WMController {
            base.controller
        }

        func area(on display: Int = 0) -> CGRect {
            controller.insetWorkingFrame(for: base.monitors[display])
        }

        func addTile(on display: Int = 0) -> WindowToken {
            ids.next += 1
            controller.axManager.confirmFrameWrite(for: ids.next, frame: ids.shown)
            return CrossDisplayDragTests().addWindow(ids.next, to: base.workspaces[display], pid: 965_931, base)
        }

        func floatingFrame(_ token: WindowToken) -> CGRect? {
            guard base.manager.entry(for: token)?.mode == .floating else { return nil }
            return base.manager.floatingState(for: token)?.lastFrame
        }

        func float(_ token: WindowToken) {
            XCTAssertEqual(controller.toggleWindowFloating(token), .executed)
            XCTAssertEqual(base.manager.entry(for: token)?.mode, .floating)
        }

        func tile(_ token: WindowToken, observed: CGRect) {
            ids.shown = observed
            XCTAssertEqual(controller.toggleWindowFloating(token), .executed)
            XCTAssertEqual(base.manager.entry(for: token)?.mode, .tiling)
        }

        func setMinimum(_ size: CGSize, of token: WindowToken) {
            guard let entry = base.manager.entry(for: token) else { return XCTFail("No window") }
            _ = base.manager.addWindow(
                WindowAdmissionTestSupport.axRef(for: token), pid: token.pid, windowId: token.windowId,
                to: entry.workspaceId,
                ruleEffects: ManagedWindowRuleEffects(minWidth: size.width, minHeight: size.height)
            )
        }

        func answer(
            _ token: WindowToken, asked: CGRect, observed: CGRect, _ reason: AXFrameWriteFailureReason?
        ) -> AXFrameApplyResult {
            AXFrameApplyResult(
                pid: token.pid, windowId: token.windowId,
                expectedWindow: WindowAdmissionTestSupport.axRef(for: token),
                targetFrame: asked, currentFrameHint: nil,
                writeResult: AXFrameWriteResult(
                    observedFrame: observed, writeOrder: .sizeThenPosition, sizeError: .success,
                    positionError: .success, failureReason: reason
                )
            )
        }

        func observe(_ token: WindowToken, at frame: CGRect, sincePointerDrag: TimeInterval = 0.1) {
            guard let entry = base.manager.entry(for: token) else { return XCTFail("No window") }
            controller.axManager.cancelPendingFrameJobs([(token.pid, token.windowId)], reason: "test")
            controller.axEventHandler.secondsSincePointerDrag = { sincePointerDrag }
            controller.axEventHandler.updateFloatingWindowGeometryAndMonitorMembership(entry: entry, frame: frame)
        }
    }

    private func makeFixture(_ layouts: [LayoutType] = [.dwindle, .dwindle]) throws -> Fixture {
        let base = try CrossDisplayDragTests().makeFixture(layouts, sourceOrientation: .horizontal)
        addTeardownBlock { @MainActor in
            base.controller.hasStartedServices = false
            base.handler.cleanup()
            base.controller.layoutRefreshController.resetState()
            base.controller.axManager.cleanup()
            base.controller.surfaceReconciler.cleanup()
        }
        let ids = Fixture.Ids()
        base.controller.windowDispositionEvaluationForTests = { [weak controller = base.controller] token in
            controller?.evaluateWindowDisposition(
                token: token,
                evidence: AXWindowDecisionEvidence(
                    facts: AXWindowFacts(
                        role: kAXWindowRole as String, subrole: kAXStandardWindowSubrole as String, title: "Window",
                        hasCloseButton: true, hasFullscreenButton: true, fullscreenButtonEnabled: true,
                        hasZoomButton: true, hasMinimizeButton: true, appPolicy: .regular,
                        bundleId: "com.example.app", attributeFetchSucceeded: true
                    ),
                    sizeConstraints: .unconstrained
                ),
                appFullscreen: false,
                windowInfo: WindowServerInfo(
                    id: UInt32(token.windowId), pid: token.pid, level: 0,
                    frame: ScreenCoordinateSpace.toWindowServer(rect: ids.shown)
                ),
                admissionGeometry: WindowAdmissionGeometryEvidence(isSizeSettable: true, frame: ids.shown)
            )
        }
        return Fixture(base: base, ids: ids)
    }
}
