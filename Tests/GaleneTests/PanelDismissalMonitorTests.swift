// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import XCTest

@MainActor
final class PanelDismissalMonitorTests: XCTestCase {
    override func tearDown() async throws {
        PanelDismissalMonitor.screenFrames = { NSScreen.screens.map(\.frame) }
    }

    func testScreenChangeDismissesThePanel() async {
        let builtIn = [CGRect(x: 0, y: 0, width: 1800, height: 1169)]
        PanelDismissalMonitor.screenFrames = { builtIn }
        let monitor = PanelDismissalMonitor()
        let dismissed = expectation(description: "panel dismissed")
        monitor.start(panel: makePanel(), onDismiss: { dismissed.fulfill() })
        defer { monitor.stop() }

        PanelDismissalMonitor.screenFrames = { builtIn + [CGRect(x: 1800, y: 0, width: 1920, height: 1080)] }
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        await fulfillment(of: [dismissed], timeout: failureBound)
    }

    func testAWorkAreaChangeWithoutADisplayChangeKeepsThePanel() async {
        let builtIn = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let external = CGRect(x: 1800, y: 0, width: 1920, height: 1080)
        PanelDismissalMonitor.screenFrames = { [builtIn, external] }
        let monitor = PanelDismissalMonitor()
        var dismissals = 0
        monitor.start(panel: makePanel(), onDismiss: { dismissals += 1 })
        defer { monitor.stop() }
        let compared = expectation(description: "observer compared the display frames")
        PanelDismissalMonitor.screenFrames = {
            compared.fulfill()
            return [external, builtIn]
        }

        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        await fulfillment(of: [compared], timeout: failureBound)

        XCTAssertEqual(dismissals, 0)
    }

    func testLocalEscapeDismissesAndIsConsumed() throws {
        let panel = makePanel()
        let monitor = PanelDismissalMonitor()
        var dismissals = 0
        monitor.start(panel: panel, onDismiss: { dismissals += 1 })
        defer { monitor.stop() }

        XCTAssertTrue(monitor.handleLocalEvent(try keyEvent(code: 53)))
        XCTAssertEqual(dismissals, 1)
    }

    func testNavigationKeyRemainsAvailableToPanel() throws {
        let panel = makePanel()
        let monitor = PanelDismissalMonitor()
        var dismissals = 0
        monitor.start(panel: panel, onDismiss: { dismissals += 1 })
        defer { monitor.stop() }

        XCTAssertFalse(monitor.handleLocalEvent(try keyEvent(code: 48)))
        XCTAssertEqual(dismissals, 0)
    }

    func testStoppedMonitorDoesNotDismissOrConsumeEscape() throws {
        let panel = makePanel()
        let monitor = PanelDismissalMonitor()
        var dismissals = 0
        monitor.start(panel: panel, onDismiss: { dismissals += 1 })

        monitor.stop()
        monitor.stop()

        XCTAssertFalse(monitor.handleLocalEvent(try keyEvent(code: 53)))
        XCTAssertEqual(dismissals, 0)
    }

    func testRestartUsesOnlyCurrentDismissalCallback() throws {
        let panel = makePanel()
        let monitor = PanelDismissalMonitor()
        var firstDismissals = 0
        var secondDismissals = 0
        monitor.start(panel: panel, onDismiss: { firstDismissals += 1 })
        monitor.start(panel: panel, onDismiss: { secondDismissals += 1 })
        defer { monitor.stop() }

        XCTAssertTrue(monitor.handleLocalEvent(try keyEvent(code: 53)))
        XCTAssertEqual(firstDismissals, 0)
        XCTAssertEqual(secondDismissals, 1)
    }

    func testClicksInsideThePanelKeepItAndClicksOutsideDismissIt() throws {
        let panel = makePanel()
        let outside = makePanel(x: 900)
        let monitor = PanelDismissalMonitor()
        var dismissals = 0
        monitor.start(panel: panel, onDismiss: { dismissals += 1 })
        defer { monitor.stop() }

        XCTAssertFalse(monitor.handleLocalEvent(try mouseEvent(in: panel)))
        monitor.handlePointer(location: CGPoint(x: 100, y: 100))
        XCTAssertEqual(dismissals, 0)

        XCTAssertFalse(monitor.handleLocalEvent(try mouseEvent(in: outside)))
        XCTAssertEqual(dismissals, 1)
        monitor.handlePointer(location: CGPoint(x: 700, y: 100))
        XCTAssertEqual(dismissals, 2)
    }

    private func makePanel(x: CGFloat = 0) -> NonactivatingPanel {
        NonactivatingPanel(
            contentRect: CGRect(x: x, y: 0, width: 280, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
    }

    private func mouseEvent(
        in window: NSWindow, at point: CGPoint = CGPoint(x: 10, y: 10), type: NSEvent.EventType = .leftMouseDown
    ) throws -> NSEvent {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        XCTAssertTrue(event.window === window)
        return event
    }

    private func keyEvent(code: UInt16) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: code
        ))
    }
}
