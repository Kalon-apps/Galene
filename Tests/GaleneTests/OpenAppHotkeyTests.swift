// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import Galene
import XCTest

@MainActor
final class OpenAppHotkeyTests: XCTestCase {
    private let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
    private let chord = HotkeyTrigger.chord(KeyBinding(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(optionKey)))

    func testOpenAppActionsResolveFromBundleIdentifier() throws {
        let bundleID = try finderBundleID()
        let actionID = ActionCatalog.openAppPrefix + bundleID
        let command = HotkeyCommand.openApp(bundleID)
        let spec = try XCTUnwrap(ActionCatalog.spec(for: actionID))
        XCTAssertEqual(spec.command, command)
        XCTAssertEqual(spec.title, "Open \(FileManager.default.displayName(atPath: finderURL.path))")
        XCTAssertEqual(spec.defaultBinding, .unassigned)
        XCTAssertNil(spec.ipcCommandName)
        XCTAssertEqual(command.layoutCompatibility, .shared)
        XCTAssertEqual(ActionCatalog.layoutCompatibility(for: command), .shared)
        XCTAssertEqual(ActionCatalog.spec(for: command), spec)
        XCTAssertEqual(ActionCatalog.openAppBundleID(for: actionID), bundleID)
        for id in [ActionCatalog.openAppPrefix, ActionCatalog.openAppPrefix + "two words", bundleID] {
            XCTAssertNil(ActionCatalog.openAppBundleID(for: id), id)
            XCTAssertNil(ActionCatalog.spec(for: id), id)
        }
        let resolved = try HotkeyBindingRegistry.resolve([PersistedHotkeyBinding(id: actionID, trigger: chord)])
        XCTAssertEqual(resolved.first { $0.id == actionID }?.binding, chord)
    }

    func testOpenAppHotkeyOpensAnInstalledApplicationThatIsNotRunning() throws {
        let bundleID = try finderBundleID()
        var opened: [URL] = []
        var requested: [URL] = []
        let controller = WindowAdmissionTestSupport.controller(prefix: "OpenAppHotkeyTests")
        controller.commandHandler.applicationOpening = ApplicationOpening(
            runningProcess: { url, id in
                XCTAssertEqual(id, bundleID)
                requested.append(url)
                return nil
            },
            open: { opened.append($0) }
        )

        XCTAssertEqual(
            controller.commandHandler.handleHotkeyInvocation(HotkeyInvocation(command: .openApp(bundleID))),
            .executed
        )
        XCTAssertEqual(opened, [finderURL])
        XCTAssertEqual(requested, [finderURL])
    }

    func testOpenAppHotkeyNavigatesToMostRecentFloatingWindowWithoutOpeningApplication() async throws {
        let bundleID = try finderBundleID()
        let tiled = WindowToken(pid: 731_001, windowId: 1)
        let floating = WindowToken(pid: tiled.pid, windowId: 2)
        let otherApp = WindowToken(pid: 731_002, windowId: 3)
        var focused: [WindowToken] = []
        let controller = WindowAdmissionTestSupport.controller(
            prefix: "OpenAppHotkeyTests",
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { pid, windowId, _ in
                    focused.append(WindowToken(pid: pid, windowId: Int(windowId)))
                },
                raiseWindow: { _ in }
            )
        )
        controller.commandHandler.applicationOpening = ApplicationOpening(
            runningProcess: { _, _ in tiled.pid },
            open: { _ in XCTFail("A running app with a managed window must not reopen") }
        )
        controller.niriLayoutHandler.enableNiriLayout()
        let manager = controller.workspaceManager
        let workspaceName = try XCTUnwrap(controller.settings.workspaces.configuredNames().first)
        let workspaceID = try XCTUnwrap(manager.workspaceId(for: workspaceName, createIfMissing: true))
        for (token, mode) in [(tiled, TrackedWindowMode.tiling), (floating, .floating), (otherApp, .tiling)] {
            manager.addWindow(
                WindowAdmissionTestSupport.axRef(for: token),
                pid: token.pid, windowId: token.windowId, to: workspaceID, mode: mode
            )
            XCTAssertTrue(manager.setManagedFocus(token, in: workspaceID))
        }
        let floatingHandle = try XCTUnwrap(manager.handle(for: floating))
        XCTAssertEqual(manager.selectedManagedToken, otherApp)
        XCTAssertEqual(manager.focusSessionSnapshot.windowFocusHistory, [otherApp, floating, tiled])
        XCTAssertEqual(manager.focusSessionSnapshot.tiledFocusHistory, [otherApp, tiled])
        XCTAssertTrue(manager.mostRecentlyFocusedHandle(forPid: tiled.pid) === floatingHandle)

        XCTAssertEqual(
            controller.commandHandler.handleHotkeyInvocation(HotkeyInvocation(command: .openApp(bundleID))),
            .executed
        )
        await WindowAdmissionTestSupport.drainLayoutRefreshes(controller)
        XCTAssertEqual(focused, [floating])
    }

    func testOpenAppHotkeyReturnsNotFoundForMissingApplication() {
        let missingBundleID = "org.omniwm.tests.absent.\(UUID().uuidString)"
        let controller = WindowAdmissionTestSupport.controller(prefix: "OpenAppHotkeyTests")
        controller.commandHandler.applicationOpening = ApplicationOpening(
            runningProcess: { _, _ in
                XCTFail("Missing app must not dispatch")
                return nil
            },
            open: { _ in XCTFail("Missing app must not open") }
        )

        XCTAssertEqual(
            controller.commandHandler.handleHotkeyInvocation(HotkeyInvocation(command: .openApp(missingBundleID))),
            .notFound
        )
    }

    private func finderBundleID() throws -> String {
        try XCTUnwrap(Bundle(url: finderURL)?.bundleIdentifier)
    }
}
