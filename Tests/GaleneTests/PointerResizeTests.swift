// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import CoreGraphics
@testable import Galene
import XCTest

@MainActor
final class PointerResizeTests: XCTestCase {
    func testTheActionIsAnOrdinaryShortcutWithoutADefaultKey() throws {
        let binding = try XCTUnwrap(
            ActionCatalog.defaultHotkeyBindings().first { $0.id == "resizeWindowUnderPointer" }
        )
        XCTAssertEqual(binding.binding, .unassigned)
        XCTAssertEqual(binding.command, .sizing(.resizeWindowUnderPointer))
        XCTAssertTrue(HotkeySettingsDisplayModel.search("without clicking", bindings: [binding]).count == 1)
        XCTAssertFalse(SettingsSearchIndex.results(for: "resize window under pointer").isEmpty)
    }

    func testTheSettingsLinesOfTheReadmeApply() throws {
        let readme = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("README.md")
        let blocks = try String(contentsOf: readme, encoding: .utf8).components(separatedBy: "```")
        let lines = try XCTUnwrap(blocks.first { $0.hasPrefix("lua\n") }).dropFirst(4)
        let export = try SettingsLuauDocument(Data("return {\n\(lines)}".utf8)).export
        XCTAssertEqual(export.gestures.mouseMoveModifier, .option)
        XCTAssertEqual(
            export.hotkeyBindings.first { $0.id == "resizeWindowUnderPointer" }?.binding,
            .fromHumanReadable("Option+Z")
        )
    }

    func testTheNearestMovableEdgeFollowsThePointerUntilTheModifierIsLetGo() throws {
        for layout in [LayoutType.dwindle, .niri] {
            let fixture = try makeFixture(layout)
            let frame = try fixture.frame(fixture.first)
            let neighbour = try fixture.frame(fixture.second)
            let start = CGPoint(x: frame.maxX - frame.width / 4, y: frame.midY + 10)
            fixture.pointer.location = start
            XCTAssertEqual(fixture.press(), .executed)
            XCTAssertEqual(fixture.handler.state.activeInteractionSource, .heldShortcut)

            let travel = (frame.width / 8).rounded()
            fixture.pointer.location = CGPoint(x: start.x - travel, y: start.y)
            fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
            XCTAssertEqual(try fixture.frame(fixture.first).width, frame.width - travel, accuracy: 1)
            XCTAssertLessThan(try fixture.frame(fixture.second).minX, neighbour.minX)
            XCTAssertEqual(fixture.press(), .noChange)
            XCTAssertTrue(fixture.handler.state.isResizing)

            fixture.pointer.modifiers = []
            fixture.keys?.check()
            fixture.assertEnded()
            XCTAssertEqual(fixture.undoSteps(layout), layout == .dwindle ? 1 : 0)
            XCTAssertEqual(try fixture.frame(fixture.first).width, frame.width - travel, accuracy: 1)
            fixture.pointer.location = start
            fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
            XCTAssertEqual(try fixture.frame(fixture.first).width, frame.width - travel, accuracy: 1)
        }
    }

    func testEscapePutsEverySizeBackWithoutAnUndoStep() throws {
        for layout in [LayoutType.dwindle, .niri] {
            for fromLeft in [false, true] {
                let fixture = try makeFixture(layout)
                let token = fromLeft ? fixture.second : fixture.first
                let frames = try [fixture.frame(fixture.first), fixture.frame(fixture.second)]
                let viewport = fixture.base.manager.niriViewportState(for: fixture.base.source).viewOffset
                let sizing = fixture.base.niri.containerSizingState(for: token, in: fixture.base.source)
                let frame = try fixture.frame(token)
                let start = CGPoint(
                    x: fromLeft ? frame.minX + 20 : frame.maxX - 20, y: frame.midY + 10
                )
                fixture.pointer.location = start
                fixture.pointer.windowId = token.windowId
                XCTAssertEqual(fixture.press(), .executed)
                for travel: CGFloat in [40, 90] {
                    fixture.pointer.location = CGPoint(x: start.x - travel, y: start.y)
                    fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
                }
                XCTAssertNotEqual(try fixture.frame(token), frame)

                let escape = try XCTUnwrap(
                    CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: true)
                )
                escape.flags = .maskAlternate
                XCTAssertNil(fixture.keys?.handle(type: .keyDown, event: escape))
                fixture.assertEnded()
                XCTAssertEqual(fixture.undoSteps(layout), 0)
                XCTAssertEqual(try [fixture.frame(fixture.first), fixture.frame(fixture.second)], frames)
                XCTAssertEqual(
                    fixture.base.manager.niriViewportState(for: fixture.base.source).viewOffset, viewport
                )
                XCTAssertEqual(
                    fixture.base.niri.containerSizingState(for: token, in: fixture.base.source), sizing
                )
            }
        }
    }

    func testInAStackOnlyTheEdgeBetweenTheWindowsFollowsThePointer() throws {
        for resizesFirst in [true, false] {
            for fromTop in [true, false] {
                let fixture = try makeFixture(.niri)
                try CrossDisplayDragTests().stack(
                    fixture.second, onto: fixture.first, in: fixture.base.source, fixture.base
                )
                fixture.base.layout()
                let token = resizesFirst ? fixture.first : fixture.second
                let other = resizesFirst ? fixture.second : fixture.first
                let frame = try fixture.frame(token)
                let otherFrame = try fixture.frame(other)
                let start = CGPoint(x: frame.maxX - 20, y: fromTop ? frame.maxY - 20 : frame.minY + 20)
                fixture.pointer.location = start
                fixture.pointer.windowId = token.windowId
                XCTAssertEqual(fixture.press(), .executed)
                for travel: CGFloat in [60, -100] {
                    fixture.pointer.location = CGPoint(x: start.x, y: start.y + travel)
                    fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
                    let isBelow = frame.minY < otherFrame.minY
                    let moved = try fixture.frame(token)
                    XCTAssertEqual(isBelow ? moved.maxY - frame.maxY : moved.minY - frame.minY, travel, accuracy: 1)
                    XCTAssertEqual(isBelow ? moved.minY : moved.maxY, isBelow ? frame.minY : frame.maxY, accuracy: 1)
                    let made = try fixture.frame(other)
                    XCTAssertEqual(
                        isBelow ? made.minY - otherFrame.minY : made.maxY - otherFrame.maxY, travel, accuracy: 1
                    )
                }
                fixture.handler.finishPointerResize(restoring: true)
                XCTAssertEqual(try fixture.frame(token), frame)
                XCTAssertEqual(try fixture.frame(other), otherFrame)
            }
        }
    }

    func testAWindowAloneInItsColumnKeepsItsShareOfTheHeight() throws {
        let fixture = try makeFixture(.niri)
        let node = try XCTUnwrap(fixture.base.niriNode(fixture.first))
        let height = node.height
        let frame = try fixture.frame(fixture.first)
        fixture.pointer.location = CGPoint(x: frame.maxX - 20, y: frame.minY + 20)
        XCTAssertEqual(fixture.press(), .executed)
        fixture.pointer.location.y += 200
        fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
        fixture.handler.finishPointerResize()
        XCTAssertEqual(node.height, height)
    }

    func testAFloatingWindowIsResizedAndEscapePutsItBack() throws {
        let fixture = try FloatingPointerDragTests.makeFixture(in: self)
        let pointer = Pointer()
        pointer.windowId = fixture.token.windowId
        let start = CGPoint(x: fixture.frame.minX + 30, y: fixture.frame.maxY - 30)
        pointer.location = start
        pointer.install(on: fixture.base)
        XCTAssertTrue(fixture.handler.beginPointerResize())
        pointer.location = CGPoint(x: start.x - 50, y: start.y + 25)
        fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 150, y: 200, width: 450, height: 325))
        fixture.handler.finishPointerResize(restoring: true)
        XCTAssertEqual(fixture.storedFrame, fixture.frame)
        XCTAssertNil(fixture.handler.state.floatingDrag)
        XCTAssertFalse(fixture.handler.state.isResizing)

        pointer.location = start
        XCTAssertTrue(fixture.handler.beginPointerResize())
        pointer.location = CGPoint(x: start.x - 50, y: start.y + 25)
        fixture.handler.tickModifierMouseResize(on: fixture.monitor.displayId)
        fixture.handler.finishPointerResize()
        XCTAssertEqual(fixture.storedFrame, CGRect(x: 150, y: 200, width: 450, height: 325))
    }

    func testEveryInterruptionEndsTheResizeAndReleasesTheKeyboard() throws {
        let interruptions: [(String, (Fixture) -> Void)] = [
            ("secure input", { fixture in
                fixture.base.controller.secureInputMonitor.secureInputStateProviderForTests = { true }
                fixture.base.controller.secureInputMonitor.registerNotification = { _, _ in true }
                fixture.base.controller.secureInputMonitor.unregisterNotification = { _, _ in true }
                fixture.base.controller.secureInputMonitor.start { _ in }
                fixture.keys?.check()
            }),
            ("lock", { $0.base.controller.isLockScreenActive = true }),
            ("window gone", { fixture in fixture.handler.discardNativeTitleBarDrag(for: fixture.first) }),
            ("app hidden", { $0.handler.handleAppVisibilityChanged() }),
            ("screens changed", { fixture in
                fixture.base.manager.applyMonitorConfigurationChange([Monitor(
                    id: fixture.monitor.id, displayId: fixture.monitor.displayId,
                    frame: fixture.monitor.frame.insetBy(dx: 100, dy: 0),
                    visibleFrame: fixture.monitor.frame.insetBy(dx: 100, dy: 0), hasNotch: false, name: "Smaller"
                )])
                fixture.keys?.check()
            }),
            ("tiled window floats", { fixture in
                _ = fixture.base.manager.setWindowMode(.floating, for: fixture.first)
                fixture.keys?.check()
            }),
            ("system overview", { fixture in
                fixture.handler.systemOverviewProvider = { _ in true }
                fixture.keys?.check()
            }),
            ("tap disabled", { $0.handler.recoverAfterTapDisable() }),
            ("click", { fixture in
                _ = fixture.handler.dispatchMouseDown(at: fixture.pointer.location, modifiers: [])
            }),
            ("another command", { fixture in
                _ = fixture.base.controller.commandHandler.performCommand(.focus(.right))
            }),
            ("sleep", { fixture in
                fixture.base.controller.eventIntake.enqueue(.systemSleep)
                fixture.base.controller.eventIntake.drainNow()
            }),
            ("space", { fixture in
                fixture.base.controller.eventIntake.enqueue(.activeSpaceChanged)
                fixture.base.controller.eventIntake.drainNow()
            }),
            ("quit", { $0.handler.cleanup() })
        ]
        for (name, interrupt) in interruptions {
            let fixture = try makeFixture(.dwindle)
            let frame = try fixture.frame(fixture.first)
            fixture.pointer.location = CGPoint(x: frame.maxX - 20, y: frame.midY)
            XCTAssertEqual(fixture.press(), .executed, name)
            interrupt(fixture)
            fixture.assertEnded(name)
        }
    }

    func testNothingStartsWhereNoWindowCanBeResized() throws {
        let fixture = try makeFixture(.dwindle)
        fixture.pointer.location = try fixture.frame(fixture.first).center
        fixture.pointer.modifiers = []
        XCTAssertEqual(fixture.press(), .noChange)
        fixture.assertEnded()
        fixture.pointer.modifiers = .maskAlternate
        fixture.pointer.windowId = nil
        XCTAssertEqual(fixture.press(), .noChange)
        fixture.pointer.windowId = fixture.first.windowId
        fixture.handler.pressedMouseButtonsProvider = { MouseEventHandler.MouseButton.left.pressedMask }
        XCTAssertEqual(fixture.press(), .noChange)
        fixture.assertEnded()
    }

    func testAtRestNothingIsWatched() throws {
        let fixture = try makeFixture(.dwindle)
        XCTAssertNil(fixture.handler.pointerResizeKeys)
        XCTAssertFalse(fixture.handler.mouseMovesNeeded)
        XCTAssertNil(fixture.base.controller.layoutRefreshController.layoutState.modifierResizeDisplayId)
        fixture.pointer.location = try fixture.frame(fixture.first).center
        XCTAssertEqual(fixture.press(), .executed)
        XCTAssertFalse(fixture.handler.mouseMovesNeeded)
    }

    func testAWindowOfTheDockOverAWholeDisplayIsTheSystemOverview() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        func window(_ owner: String, _ layer: Int, _ frame: CGRect) -> [String: Any] {
            [
                kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer,
                kCGWindowBounds as String: frame.dictionaryRepresentation
            ]
        }
        XCTAssertTrue(MouseEventHandler.isSystemOverviewOpen(in: [window("Dock", 18, display)], on: [display]))
        for other in [
            window("Dock", -2_147_483_624, display), window("Dock", 20, display),
            window("Dock", 18, display.insetBy(dx: 100, dy: 100)), window("Safari", 18, display)
        ] {
            XCTAssertFalse(MouseEventHandler.isSystemOverviewOpen(in: [other], on: [display]))
        }
    }

    @MainActor
    final class Pointer {
        var location = CGPoint.zero
        var windowId: Int?
        var modifiers = CGEventFlags.maskAlternate

        func install(on base: CrossDisplayDragTests.Fixture) {
            base.controller.currentMouseLocation = { [self] in location }
            base.controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
            base.handler.topmostWindowIdProvider = { [self] _ in windowId }
            base.handler.pressedMouseButtonsProvider = { 0 }
            base.handler.systemOverviewProvider = { _ in false }
            base.handler.pointerResizeKeyOperations = .init(
                createTap: { _, _, _, _, _, _ in CFMachPortCreate(kCFAllocatorDefault, nil, nil, nil) },
                modifiers: { [self] in modifiers },
                keysDown: { [] }
            )
        }
    }

    @MainActor
    struct Fixture {
        let base: CrossDisplayDragTests.Fixture
        let pointer: Pointer
        let first: WindowToken
        let second: WindowToken

        var handler: MouseEventHandler {
            base.handler
        }

        var keys: PointerResizeKeys? {
            handler.pointerResizeKeys
        }

        var monitor: Monitor {
            base.monitors[0]
        }

        func undoSteps(_ layout: LayoutType) -> Int {
            layout == .dwindle
                ? base.dwindle.layoutHistoryCounts(in: base.source).undo
                : base.niri.states[base.source]?.layoutHistory.undoSnapshots.count ?? 0
        }

        func press() -> ExternalCommandResult {
            base.controller.commandHandler.perform(.resizeWindowUnderPointer, controller: base.controller)
        }

        func frame(_ token: WindowToken) throws -> CGRect {
            try XCTUnwrap(base.niriNode(token)?.renderedFrame ?? base.frame(token))
        }

        func assertEnded(_ name: String = "", file: StaticString = #filePath, line: UInt = #line) {
            let state = handler.state
            XCTAssertFalse(state.isResizing, name, file: file, line: line)
            XCTAssertNil(state.modifierMouseResize, name, file: file, line: line)
            XCTAssertNil(state.activeInteractionSource, name, file: file, line: line)
            XCTAssertNil(base.dwindle.interactiveResize, name, file: file, line: line)
            XCTAssertNil(base.niri.interactiveResize, name, file: file, line: line)
            XCTAssertNil(
                base.controller.layoutRefreshController.layoutState.modifierResizeDisplayId, name, file: file, line: line
            )
            XCTAssertNotEqual(keys?.isHolding, true, name, file: file, line: line)
        }
    }

    private func makeFixture(_ layout: LayoutType) throws -> Fixture {
        let host = CrossDisplayDragTests()
        let base = try host.makeFixture([layout], sourceOrientation: .horizontal)
        base.controller.eventIntake.open(sink: base.controller.eventInterpreter)
        addTeardownBlock { @MainActor in
            base.controller.eventIntake.close()
            base.controller.secureInputMonitor.stop()
            base.controller.hasStartedServices = false
            base.handler.cleanup()
            base.controller.layoutRefreshController.resetState()
            base.controller.axManager.cleanup()
            base.controller.surfaceReconciler.cleanup()
        }
        let tokens = (0 ..< 2).map { host.addWindow(Int(CGWindowID.max) - $0, to: base.source, pid: 965_923, base) }
        for token in tokens { base.manager.setCachedConstraints(.unconstrained, for: token) }
        if layout == .niri {
            let extent = (base.monitors[0].visibleFrame.width * 3 / 8).rounded()
            for column in base.niri.columns(in: base.source) {
                column.width = .fixed(extent)
                column.cachedWidth = extent
            }
            base.manager.withNiriViewportState(for: base.source) { viewport in
                viewport.activeColumnIndex = 0
                viewport.selectedNodeId = base.niriNode(tokens[0])?.id
            }
        }
        XCTAssertTrue(base.manager.confirmManagedFocus(tokens[0], in: base.source, activateWorkspaceOnMonitor: false))
        base.layout()
        if layout == .dwindle {
            base.controller.layoutRefreshController.renderDwindleInteractiveResize(for: base.source)
        }
        let pointer = Pointer()
        pointer.windowId = tokens[0].windowId
        pointer.install(on: base)
        let fixture = Fixture(base: base, pointer: pointer, first: tokens[0], second: tokens[1])
        for token in tokens {
            base.controller.axManager.confirmFrameWrite(for: token.windowId, frame: try fixture.frame(token))
        }
        return fixture
    }
}
