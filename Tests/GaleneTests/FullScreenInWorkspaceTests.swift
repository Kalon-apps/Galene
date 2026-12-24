// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import GaleneIPC
import XCTest

@MainActor
final class FullScreenInWorkspaceTests: XCTestCase {
    private let layouts: [LayoutType] = [.dwindle, .niri]

    func testATileCoversItsWholeDisplayAndGoesBackToItsPlace() throws {
        for layout in layouts {
            for display in 0 ... 1 {
                let fixture = try makeFixture([layout, layout])
                let tokens = [fixture.addTile(on: display), fixture.addTile(on: display)]
                fixture.base.layout()
                let before = tokens.map { fixture.base.frame($0) }
                fixture.toggle(tokens[1])
                fixture.base.layout()
                XCTAssertEqual(fixture.base.frame(tokens[1]), fixture.base.monitors[display].frame, "\(layout)")
                fixture.toggle(tokens[1])
                fixture.base.layout()
                XCTAssertEqual(tokens.map { fixture.base.frame($0) }, before, "\(layout) \(display)")
            }
        }
    }

    func testTheOnlyTileCoversTheWholeDisplayToo() throws {
        for layout in layouts {
            let fixture = try makeFixture([layout, layout])
            let token = fixture.addTile()
            fixture.toggle(token)
            fixture.base.layout()
            XCTAssertEqual(fixture.base.frame(token), fixture.base.monitors[0].frame, "\(layout)")
        }
    }

    func testTheOtherFullScreenKeepsItsMarginsAndEndsThisOne() throws {
        for layout in layouts {
            let fixture = try makeFixture([layout, layout])
            fixture.controller.settings.gaps.outerGapTop = 40
            fixture.controller.settings.gaps.fullscreenUsesOuterGaps = true
            let token = fixture.addTile()
            fixture.focus(token)
            fixture.controller.commandHandler.toggleFullscreen()
            XCTAssertTrue(fixture.isFullscreen(token), "\(layout)")
            XCTAssertFalse(fixture.covers(token), "\(layout)")
            fixture.toggle(token)
            XCTAssertTrue(fixture.covers(token), "\(layout)")
            fixture.controller.commandHandler.toggleFullscreen()
            XCTAssertFalse(fixture.isFullscreen(token), "\(layout)")
            XCTAssertFalse(fixture.covers(token), "\(layout)")
            fixture.controller.commandHandler.toggleFullscreen()
            XCTAssertFalse(fixture.covers(token), "\(layout)")
        }
    }

    func testAFloatingWindowCoversItsDisplayAndComesBackWithItsOldSize() throws {
        let fixture = try makeFixture()
        let place = CGRect(x: 220, y: 130, width: 640, height: 410)
        let token = fixture.addFloating(at: place)
        fixture.toggle(token)
        XCTAssertTrue(fixture.covers(token))
        XCTAssertEqual(fixture.floatingTarget(token), fixture.base.monitors[0].frame)
        fixture.observe(token, at: fixture.base.monitors[0].frame)
        fixture.observe(token, at: CGRect(x: 0, y: 0, width: 1600, height: 850))
        fixture.toggle(token)
        XCTAssertFalse(fixture.covers(token))
        XCTAssertEqual(fixture.floatingTarget(token), place)
    }

    func testAFloatingWindowPutIntoTheTilesNoLongerCovers() throws {
        let fixture = try makeFixture()
        let place = CGRect(x: 220, y: 130, width: 640, height: 410)
        let token = fixture.addFloating(at: place)
        fixture.toggle(token)
        XCTAssertTrue(fixture.controller.transitionWindowMode(
            for: token, to: .tiling, observedFrame: fixture.base.monitors[0].frame
        ))
        XCTAssertFalse(fixture.covers(token))
        XCTAssertEqual(fixture.base.manager.floatingState(for: token)?.lastFrame, place)
        XCTAssertEqual(fixture.base.manager.floatingState(for: token)?.coversDisplay, false)
    }

    func testAnotherTileThatOpensOrTakesTheFocusEndsItInTheSplittingLayout() throws {
        for way in ["opens", "focus"] {
            let fixture = try makeFixture()
            let tokens = [fixture.addTile(), fixture.addTile()]
            fixture.focus(tokens[0])
            fixture.toggle(tokens[0])
            XCTAssertTrue(fixture.covers(tokens[0]), way)
            if way == "opens" {
                let known = tokens + [WindowToken(pid: tokens[0].pid, windowId: 77)]
                fixture.base.manager.withEngineMutationScope(in: fixture.base.source) {
                    _ = fixture.base.dwindle.syncWindows(known, in: fixture.base.source, focusedToken: tokens[0])
                }
            } else {
                fixture.focus(tokens[1])
            }
            XCTAssertFalse(fixture.covers(tokens[0]), way)
            XCTAssertFalse(fixture.isFullscreen(tokens[0]), way)
        }
    }

    func testAPointerThatStillLiesOnAnotherTileDoesNotEndIt() throws {
        let fixture = try makeFixture()
        let tokens = [fixture.addTile(), fixture.addTile()]
        fixture.base.layout()
        fixture.focus(tokens[0])
        fixture.controller.setFocusFollowsMouse(true)
        let point = try XCTUnwrap(fixture.base.frame(tokens[1])).center
        func hovered() -> WindowToken? {
            fixture.base.handler.state.latestFocusFollowsMouseSample = .init(
                location: point, modifiersRawValue: 0, windowIdUnderPointer: tokens[1].windowId
            )
            return fixture.base.handler.latestFocusFollowsMouseToken()
        }
        XCTAssertEqual(hovered(), tokens[1])
        fixture.toggle(tokens[0])
        XCTAssertNil(hovered())
    }

    func testInTheScrollingLayoutItStaysWhileAnotherColumnHasTheFocus() throws {
        let fixture = try makeFixture([.niri, .niri])
        let tokens = [fixture.addTile(), fixture.addTile()]
        fixture.focus(tokens[0])
        fixture.toggle(tokens[0])
        fixture.focus(tokens[1])
        XCTAssertTrue(fixture.covers(tokens[0]))
    }

    func testAFloatingWindowInFrontLeavesItAndATileEndsAFloatingOne() throws {
        let fixture = try makeFixture()
        let tile = fixture.addTile()
        let floating = fixture.addFloating(at: CGRect(x: 100, y: 100, width: 300, height: 200))
        fixture.focus(tile)
        fixture.toggle(tile)
        fixture.focus(floating)
        XCTAssertTrue(fixture.covers(tile))
        fixture.toggle(floating)
        XCTAssertTrue(fixture.covers(floating))
        fixture.focus(tile)
        XCTAssertFalse(fixture.covers(floating))
        XCTAssertTrue(fixture.covers(tile))
    }

    func testAWindowMovedToAnotherWorkspaceArrivesAsANormalOne() throws {
        for layout in layouts {
            let fixture = try makeFixture([layout, layout])
            let token = fixture.addTile()
            _ = fixture.addTile()
            fixture.focus(token)
            fixture.toggle(token)
            XCTAssertTrue(fixture.covers(token), "\(layout)")
            _ = fixture.controller.workspaceNavigationHandler.moveWindow(
                handle: try XCTUnwrap(fixture.base.manager.handle(for: token)), toWorkspaceId: fixture.base.target
            )
            XCTAssertEqual(fixture.base.manager.workspace(for: token), fixture.base.target, "\(layout)")
            XCTAssertFalse(fixture.covers(token), "\(layout)")
            XCTAssertFalse(fixture.isFullscreen(token), "\(layout)")
        }
    }

    func testAFloatingWindowMovedToAnotherWorkspaceArrivesWithItsOldSize() throws {
        let fixture = try makeFixture()
        let place = CGRect(x: 220, y: 130, width: 640, height: 410)
        let token = fixture.addFloating(at: place)
        fixture.toggle(token)
        _ = fixture.controller.workspaceNavigationHandler.moveWindow(
            handle: try XCTUnwrap(fixture.base.manager.handle(for: token)), toWorkspaceId: fixture.base.target
        )
        XCTAssertEqual(fixture.base.manager.workspace(for: token), fixture.base.target)
        XCTAssertFalse(fixture.covers(token))
        XCTAssertEqual(
            fixture.base.manager.resolvedFloatingFrame(for: token, preferredMonitor: fixture.base.monitors[1])?.size,
            place.size
        )
    }

    func testTheStripBesideTheNotchBelongsToItOnlyWhenTheMenuBarHides() throws {
        for (setting, hides, covered) in [(true, true, true), (true, false, false), (false, true, false)] {
            let fixture = try makeFixture()
            let token = fixture.addTile()
            let monitor = fixture.applyNotch(32)
            fixture.controller.settings.fullScreen.coversNotchStrip = setting
            fixture.controller.menuBarHidesItself = { hides }
            XCTAssertEqual(
                fixture.controller.displayCoverFrame(for: token, on: monitor),
                covered ? monitor.frame : monitor.visibleFrame, "\(setting) \(hides)"
            )
        }
    }

    func testAnAppThatStaysBelowTheNotchGetsTheRestAndASmallerOneIsCentered() throws {
        for mode in [TrackedWindowMode.tiling, .floating] {
            let fixture = try makeFixture()
            let token = mode == .tiling
                ? fixture.addTile() : fixture.addFloating(at: CGRect(x: 220, y: 130, width: 640, height: 410))
            let monitor = fixture.applyNotch(32)
            fixture.toggle(token)
            fixture.refuse(token, asked: monitor.frame, observed: monitor.visibleFrame)
            XCTAssertEqual(fixture.controller.displayCoverFrame(for: token), monitor.visibleFrame, "\(mode)")
            let smaller = CGRect(x: 0, y: 68, width: 1600, height: 800)
            fixture.refuse(token, asked: monitor.visibleFrame, observed: smaller)
            let centered = CGRect(x: 0, y: 34, width: 1600, height: 800)
            XCTAssertEqual(fixture.controller.displayCoverFrame(for: token), centered, "\(mode)")
            fixture.refuse(token, asked: centered, observed: CGRect(x: 0, y: 34, width: 900, height: 500))
            XCTAssertEqual(fixture.controller.displayCoverFrame(for: token), centered, "\(mode)")
        }
    }

    func testAnUnrelatedFailedWriteChangesNothing() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        let monitor = fixture.applyNotch(32)
        fixture.refuse(token, asked: monitor.frame, observed: monitor.visibleFrame)
        fixture.toggle(token)
        fixture.refuse(token, asked: CGRect(x: 8, y: 8, width: 700, height: 500), observed: monitor.visibleFrame)
        XCTAssertEqual(fixture.controller.displayCoverFrame(for: token), monitor.frame)
    }

    func testItFillsTheNewDisplayAfterAChange() throws {
        let fixture = try makeFixture()
        let place = CGRect(x: 220, y: 130, width: 640, height: 410)
        let token = fixture.addFloating(at: place)
        fixture.toggle(token)
        let old = fixture.base.monitors[0]
        let larger = CGRect(x: 0, y: 0, width: 1600, height: 1200)
        fixture.base.manager.applyMonitorConfigurationChange([
            Monitor(
                id: old.id, displayId: old.displayId, frame: larger, visibleFrame: larger, hasNotch: false,
                name: old.name
            )
        ])
        XCTAssertTrue(fixture.covers(token))
        XCTAssertEqual(fixture.floatingTarget(token), larger)
    }

    func testAfterARestartTheWindowIsBackInItsPlace() throws {
        let fixture = try makeFixture([.niri, .niri])
        let token = fixture.addTile()
        let node = try XCTUnwrap(fixture.base.niriNode(token))
        node.height = .fixed(300)
        fixture.toggle(token)
        let kept = try XCTUnwrap(
            fixture.base.niri.persistedPlacement(for: token, in: fixture.base.source)
        )
        XCTAssertEqual(kept.window.sizingMode, .normal)
        XCTAssertEqual(kept.window.height, .fixed(300))
    }

    func testOnlyTheWindowInFrontOfTheVisibleWorkspaceIsReported() throws {
        for layout in layouts {
            let fixture = try makeFixture([layout, layout])
            let tokens = [fixture.addTile(), fixture.addTile()]
            fixture.select(tokens[1], column: 1)
            XCTAssertTrue(fixture.covers().isEmpty, "\(layout)")
            fixture.toggle(tokens[1])
            XCTAssertEqual(fixture.covers(), [fixture.base.monitors[0].id: tokens[1]], "\(layout)")
            fixture.base.manager.setHiddenState(
                HiddenState(proportionalPosition: .zero, referenceMonitorId: nil, reason: .workspaceInactive),
                for: tokens[1]
            )
            XCTAssertTrue(fixture.covers().isEmpty, "\(layout)")
            fixture.base.manager.setHiddenState(nil, for: tokens[1])
            fixture.select(tokens[0], column: 0)
            XCTAssertTrue(fixture.covers().isEmpty, "\(layout)")
        }
    }

    func testGaleneAnswersWhichWindowCoversWhichDisplay() throws {
        let fixture = try makeFixture()
        let tokens = [fixture.addTile(), fixture.addTile()]
        fixture.focus(tokens[1])
        let router = IPCQueryRouter(controller: fixture.controller, appVersion: nil, sessionToken: "full-screen")
        router.windowOrderedInProvider = { _ in true }
        func answer(_ fields: [String]) -> [IPCWindowQuerySnapshot] {
            router.windowsResult(IPCQueryRequest(name: .windows, fields: fields)).windows
        }
        XCTAssertEqual(Set(answer(["window-id", "covers-display"]).map(\.coversDisplay)), [false])
        fixture.toggle(tokens[1])
        XCTAssertEqual(
            answer(["window-id", "covers-display"]).filter { $0.coversDisplay == true }.map(\.windowId),
            [tokens[1].windowId]
        )
        XCTAssertNil(answer(["window-id"]).first?.coversDisplay)
    }

    func testAChangeInFrontIsPublished() {
        let token = WindowToken(pid: 1, windowId: 2)
        var scene = DesiredSurfaceScene()
        scene.displayCovers = [Monitor.ID(displayId: 1): token]
        XCTAssertEqual(WMController.workspaceDataChannels(from: .empty, to: scene), [.windowsChanged])
        XCTAssertEqual(WMController.workspaceDataChannels(from: scene, to: .empty), [.windowsChanged])
        XCTAssertEqual(WMController.workspaceDataChannels(from: scene, to: scene), [])
    }

    func testNothingOfGaleneLiesAboveIt() throws {
        let fixture = try makeFixture()
        let floating = fixture.addFloating(at: CGRect(x: 100, y: 100, width: 300, height: 200))
        let world = WorldView(controller: fixture.controller)
        let display = fixture.base.monitors[0].id
        fixture.controller.settings.focus.parkingEdgeMasksEnabled = true
        XCTAssertFalse(world.isWindowFullscreenInLayout(floating))
        XCTAssertTrue(world.parkingEdgeMasks(with: [:]).contains { $0.key.monitorId == display })
        fixture.toggle(floating)
        XCTAssertTrue(world.isWindowFullscreenInLayout(floating))
        let masks = world.parkingEdgeMasks(with: world.displayCovers())
        XCTAssertTrue(masks.filter { $0.key.monitorId == display }.isEmpty)
        XCTAssertFalse(masks.isEmpty)
    }

    func testWhatASmallerWindowLeavesFreeIsBlack() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        let monitor = fixture.applyNotch(32)
        let world = WorldView(controller: fixture.controller)
        func backdrops() -> [DesiredDisplayCoverBackdrop] {
            world.displayCoverBackdrops(for: world.displayCovers())
        }
        fixture.toggle(token)
        XCTAssertEqual(backdrops(), [])
        fixture.refuse(token, asked: monitor.frame, observed: monitor.visibleFrame)
        let black = DesiredDisplayCoverBackdrop(monitorId: monitor.id, windowId: token.windowId, frame: monitor.frame)
        XCTAssertEqual(backdrops(), [black])
        fixture.showFullscreenSpace(true)
        XCTAssertEqual(backdrops(), [])
        fixture.showFullscreenSpace(false)
        XCTAssertEqual(backdrops(), [black])
        fixture.controller.settings.fullScreen.coversNotchStrip = false
        XCTAssertEqual(backdrops(), [])
    }

    func testTheBlackLiesAmongTheWindowsAndTakesNoClicks() {
        let panel = DisplayCoverBackdropPanel(monitorId: Monitor.ID(displayId: 1))
        defer { panel.destroy() }
        XCTAssertEqual(panel.level, .normal)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertFalse(panel.collectionBehavior.contains(.canJoinAllSpaces))
    }

    func testAWindowThatSnapsToItsOwnGridIsCenteredToo() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        let display = fixture.base.monitors[0].frame
        fixture.toggle(token)
        fixture.controller.serviceLifecycleManager.handleFrameApplySucceeded(fixture.answer(
            token, asked: display, observed: CGRect(x: 0, y: 10, width: 1592, height: 890)
        ))
        XCTAssertEqual(
            fixture.controller.displayCoverFrame(for: token), CGRect(x: 4, y: 5, width: 1592, height: 890)
        )
    }

    func testARefusalCountsOnlyForTheDisplayAndTheAttemptItBelongsTo() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        let display = fixture.base.monitors[0].frame
        let smaller = CGRect(x: 0, y: 0, width: 1400, height: 900)
        fixture.toggle(token)
        fixture.refuse(token, asked: display, observed: smaller)
        XCTAssertEqual(fixture.controller.displayCoverFrame(for: token)?.width, 1400)
        XCTAssertEqual(
            fixture.controller.displayCoverFrame(for: token, on: fixture.base.monitors[1]),
            fixture.base.monitors[1].frame
        )
        fixture.controller.refreshDisplayCover(of: token)
        XCTAssertEqual(fixture.controller.displayCoverFrame(for: token), display)
        fixture.refuse(token, asked: display, observed: smaller)
        fixture.toggle(token)
        fixture.toggle(token)
        XCTAssertEqual(fixture.controller.displayCoverFrame(for: token), display)
    }

    func testDraggingItByTheTitleBarPutsItBackAndKeepsTheOldPlace() throws {
        let fixture = try makeFixture()
        let place = CGRect(x: 220, y: 130, width: 640, height: 410)
        let token = fixture.addFloating(at: place)
        let display = fixture.base.monitors[0].frame
        fixture.toggle(token)
        fixture.controller.axManager.cancelPendingFrameJobs(
            [(pid: token.pid, windowId: token.windowId)], reason: "test"
        )
        fixture.controller.mouseEventHandler.pressedMouseButtonsProvider = { 1 }
        fixture.observe(token, at: display)
        XCTAssertNil(fixture.controller.draggedDisplayCover)
        fixture.observe(token, at: display.offsetBy(dx: 6, dy: -9))
        XCTAssertTrue(fixture.covers(token))
        XCTAssertEqual(fixture.controller.draggedDisplayCover, token)
        fixture.controller.returnDraggedDisplayCover()
        XCTAssertNil(fixture.controller.draggedDisplayCover)
        XCTAssertEqual(fixture.floatingTarget(token), display)
        fixture.toggle(token)
        XCTAssertEqual(fixture.floatingTarget(token), place)
    }

    func testAWindowBroughtBackRemembersThePlaceItHadBefore() throws {
        let fixture = try makeFixture()
        let place = CGRect(x: 220, y: 130, width: 640, height: 410)
        let token = fixture.addFloating(at: place)
        let nearlyFull = CGRect(x: 0, y: 0, width: 1590, height: 880)
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: nearlyFull)
        XCTAssertTrue(fixture.controller.toggleDisplayCover(of: token, comingFrom: place))
        fixture.toggle(token)
        XCTAssertEqual(fixture.floatingTarget(token), place)
    }

    func testAWindowThatGetsANewIdentityKeepsWhatIsKnownAboutIt() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        let new = WindowToken(pid: token.pid, windowId: token.windowId + 500)
        fixture.toggle(token)
        fixture.refuse(
            token, asked: fixture.base.monitors[0].frame, observed: CGRect(x: 0, y: 0, width: 1400, height: 900)
        )
        fixture.controller.rekeyDisplayCover(from: token, to: new)
        defer { StretchedWindows.remove(new.windowId) }
        XCTAssertFalse(StretchedWindows.contains(token.windowId))
        XCTAssertTrue(StretchedWindows.contains(new.windowId))
        XCTAssertNil(fixture.controller.displayCoverFits[token])
        XCTAssertEqual(fixture.controller.displayCoverFits[new]?.size?.width, 1400)
    }

    func testTheDisplayItCoversIsNotDimmed() throws {
        let fixture = try makeFixture()
        let floating = fixture.addFloating(at: CGRect(x: 100, y: 100, width: 300, height: 200))
        var dimming = InactiveWindowDimming.default
        dimming.enabled = true
        func isDimmable() throws -> Bool {
            var eligibility = InactiveDimmingEligibility()
            eligibility.prepare(
                fixture.base.manager, configuration: InactiveDimmingConfiguration(dimming: dimming)
            )
            return eligibility.classify(try XCTUnwrap(fixture.base.manager.entry(for: floating))).eligible
        }
        XCTAssertTrue(try isDimmable())
        fixture.toggle(floating)
        XCTAssertFalse(try isDimmable())
    }

    func testAStretchedWindowIsNotTakenForOneInNativeFullScreen() throws {
        let fixture = try makeFixture()
        let token = fixture.addTile()
        StretchedWindows.remove(token.windowId)
        fixture.toggle(token)
        XCTAssertTrue(StretchedWindows.contains(token.windowId))
        _ = fixture.base.manager.removeWindow(pid: token.pid, windowId: token.windowId)
        XCTAssertFalse(StretchedWindows.contains(token.windowId))
    }

    @MainActor
    private struct Fixture {
        let base: CrossDisplayDragTests.Fixture
        let ids: Ids

        final class Ids {
            var next = 41_000
        }

        var controller: WMController {
            base.controller
        }

        func addTile(on display: Int = 0) -> WindowToken {
            ids.next += 1
            return CrossDisplayDragTests().addWindow(ids.next, to: base.workspaces[display], pid: 965_932, base)
        }

        func addFloating(at frame: CGRect) -> WindowToken {
            ids.next += 1
            let token = base.manager.addWindow(
                WindowAdmissionTestSupport.axRef(for: WindowToken(pid: 965_932, windowId: ids.next)),
                pid: 965_932, windowId: ids.next, to: base.source, mode: .floating
            )
            controller.axManager.confirmFrameWrite(for: token.windowId, frame: frame)
            base.manager.updateFloatingGeometry(frame: frame, for: token, referenceMonitor: base.monitors[0])
            return token
        }

        func toggle(_ token: WindowToken) {
            XCTAssertTrue(controller.toggleDisplayCover(of: token))
        }

        func covers(_ token: WindowToken) -> Bool {
            base.manager.entry(for: token).map { controller.coversDisplay($0) } == true
        }

        func covers() -> [Monitor.ID: WindowToken] {
            base.manager.displayCovers()
        }

        func isFullscreen(_ token: WindowToken) -> Bool {
            guard let workspaceId = base.manager.workspace(for: token) else { return false }
            return base.niri.isWindowFullscreen(token, in: workspaceId)
                || base.dwindle.isWindowFullscreen(token, in: workspaceId)
        }

        func floatingTarget(_ token: WindowToken) -> CGRect? {
            base.manager.resolvedFloatingFrame(for: token)
        }

        func focus(_ token: WindowToken) {
            guard let workspaceId = base.manager.workspace(for: token) else { return XCTFail("No window") }
            base.manager.cancelCurrentManagedFocusRequest()
            XCTAssertTrue(base.manager.confirmManagedFocus(
                token, in: workspaceId, activateWorkspaceOnMonitor: false
            ))
        }

        func select(_ token: WindowToken, column: Int) {
            focus(token)
            base.manager.withNiriViewportState(for: base.source) { state in
                state.selectedNodeId = base.niriNode(token)?.id
                state.activeColumnIndex = column
            }
        }

        func observe(_ token: WindowToken, at frame: CGRect) {
            guard let entry = base.manager.entry(for: token) else { return XCTFail("No window") }
            controller.axEventHandler.secondsSincePointerDrag = { 0.1 }
            controller.axEventHandler.updateFloatingWindowGeometryAndMonitorMembership(entry: entry, frame: frame)
        }

        func applyNotch(_ height: CGFloat) -> Monitor {
            let old = base.monitors[0]
            var visible = old.frame
            visible.size.height -= height
            let monitor = Monitor(
                id: old.id, displayId: old.displayId, frame: old.frame, visibleFrame: visible, hasNotch: true,
                name: old.name
            )
            controller.menuBarHidesItself = { true }
            base.manager.applyMonitorConfigurationChange([monitor, base.monitors[1]])
            return monitor
        }

        func showFullscreenSpace(_ isShown: Bool) {
            let display = base.monitors[0]
            base.manager.commitSpaceTopology(SpaceTopology(
                displays: [.init(
                    displayIdentifier: display.displayUUID ?? String(display.displayId), spaceIds: [1, 2],
                    currentSpaceId: isShown ? 2 : 1
                )],
                activeSpaceId: isShown ? 2 : 1, fullscreenSpaceIds: [2], windowSpace: [:]
            ))
        }

        func refuse(_ token: WindowToken, asked: CGRect, observed: CGRect) {
            controller.fitDisplayCover(
                after: answer(token, asked: asked, observed: observed, reason: .verificationMismatch)
            )
        }

        func answer(
            _ token: WindowToken, asked: CGRect, observed: CGRect, reason: AXFrameWriteFailureReason? = nil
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
        base.manager.withEngineMutationScope {
            base.controller.dwindleLayoutHandler.applyResolvedSettings(
                base.controller.resolvedDwindleSettings(for: base.monitors[0]), to: base.dwindle
            )
        }
        return Fixture(base: base, ids: Fixture.Ids())
    }
}
