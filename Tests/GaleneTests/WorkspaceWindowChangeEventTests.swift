// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import GaleneIPC
import XCTest

@MainActor
final class WorkspaceWindowChangeEventTests: XCTestCase {
    private let everyChannel: [IPCSubscriptionChannel] = [.workspaceBar, .windowsChanged, .layoutChanged]
    private let floating = WindowToken(pid: 893_001, windowId: 893_101)
    private let excluded = WindowToken(pid: 893_002, windowId: 893_102)

    private struct Fixture {
        let controller: WMController
        let bridge: IPCApplicationBridge
        let shown: WorkspaceDescriptor.ID
        let other: WorkspaceDescriptor.ID

        /// The channels that report `change`, which must ask for the comparison by itself.
        @MainActor
        func channels(reporting change: () -> Void, line: UInt = #line) -> [IPCSubscriptionChannel] {
            let reconciler = controller.surfaceReconciler
            reconciler.reconcileNow()
            let previous = reconciler.appliedScene
            change()
            XCTAssertTrue(reconciler.reconcileScheduled, line: line)
            reconciler.reconcileNow()
            return WMController.workspaceDataChannels(from: previous, to: reconciler.appliedScene)
        }
    }

    func testAFloatingWindowIsReportedWhenItOpensMovesAndCloses() async throws {
        let fixture = try await makeFixture()
        assertEveryChangeIsReported(floating, mode: .floating, in: fixture)
    }

    func testAWindowOfAnExcludedAppIsReportedWhenItOpensMovesAndCloses() async throws {
        let fixture = try await makeFixture()
        assertEveryChangeIsReported(excluded, mode: .tiling, in: fixture)
    }

    func testNothingIsReportedWhenNoWindowChanged() async throws {
        let fixture = try await makeFixture()
        open(floating, mode: .floating, in: fixture.other, by: fixture)
        XCTAssertEqual(fixture.channels { fixture.controller.requestWorkspaceBarRefresh() }, [])
    }

    func testTheReportHasTheNewCount() async throws {
        let fixture = try await makeFixture()
        let events = await fixture.bridge.stream(for: .layoutChanged)
        fixture.controller.surfaceReconciler.reconcileNow()
        _ = try await nextEvent(in: events)
        open(floating, mode: .floating, in: fixture.other, by: fixture)
        fixture.controller.surfaceReconciler.reconcileNow()

        _ = try await nextEvent(in: events) { event in
            guard case let .workspaces(result) = event.result.payload else { return false }
            return result.workspaces.first { $0.rawName == "9" }?.counts?.floating == 1
        }
    }

    func testTheWorkspaceInFrontIsVisibleButNotFocusedWhileNoManagedWindowHasTheKeyboard() async throws {
        let fixture = try await makeFixture()
        let manager = fixture.controller.workspaceManager
        let token = WindowToken(pid: 893_003, windowId: 893_103)
        _ = WindowAdmissionTestSupport.track(token, in: fixture.shown, controller: fixture.controller)
        XCTAssertTrue(manager.setManagedFocus(token, in: fixture.shown))
        XCTAssertEqual(reported(\.isFocused, by: fixture), ["8"])
        _ = manager.recordExternalFocus(pid: 893_004, windowId: nil)
        XCTAssertEqual(reported(\.isFocused, by: fixture), [])
        XCTAssertEqual(reported(\.isVisible, by: fixture), ["8"])
    }

    func testKeyboardFocusIsReportedAlsoForAWindowOfAnExcludedApp() async throws {
        let fixture = try await makeFixture()
        let manager = fixture.controller.workspaceManager
        for token in [excluded, floating] {
            open(token, mode: token == floating ? .floating : .tiling, in: fixture.shown, by: fixture)
            XCTAssertEqual(fixture.channels { manager.setManagedFocus(token, in: fixture.shown) }, everyChannel, "in")
            XCTAssertEqual(
                fixture.channels { manager.recordExternalFocus(pid: 893_004, windowId: nil) }, everyChannel, "away"
            )
            XCTAssertEqual(fixture.channels { manager.setManagedFocus(token, in: fixture.shown) }, everyChannel, "back")
        }
    }

    func testAnAppThatQuitsAndOpensAgainOnItsWorkspaceIsReportedWithCountAndFocus() async throws {
        let fixture = try await makeFixture()
        let manager = fixture.controller.workspaceManager
        let reconciler = fixture.controller.surfaceReconciler
        let events = await fixture.bridge.stream(for: .layoutChanged)
        func waitFor(total: Int, focused: Bool) async throws {
            reconciler.reconcileNow()
            _ = try await nextEvent(in: events) { event in
                guard case let .workspaces(result) = event.result.payload,
                      let place = result.workspaces.first(where: { $0.rawName == "8" })
                else { return false }
                return place.counts?.total == total && place.isFocused == focused && place.isVisible == true
            }
        }
        for windowId in [893_201, 893_202] {
            let token = WindowToken(pid: excluded.pid, windowId: windowId)
            open(token, mode: .tiling, in: fixture.shown, by: fixture)
            try await waitFor(total: 1, focused: false)
            XCTAssertTrue(manager.setManagedFocus(token, in: fixture.shown))
            try await waitFor(total: 1, focused: true)
            _ = manager.removeWindow(pid: token.pid, windowId: token.windowId)
            try await waitFor(total: 0, focused: false)
        }
    }

    func testAWindowThatStartsToFloatIsReportedWhenItsAppIsExcluded() async throws {
        let fixture = try await makeFixture()
        open(excluded, mode: .tiling, in: fixture.shown, by: fixture)
        XCTAssertEqual(
            fixture.channels { fixture.controller.workspaceManager.setWindowMode(.floating, for: excluded) },
            everyChannel
        )
    }

    private func reported(_ state: KeyPath<IPCWorkspaceQuerySnapshot, Bool?>, by fixture: Fixture) -> [String?] {
        IPCQueryRouter(controller: fixture.controller, appVersion: nil, sessionToken: "session")
            .workspacesResult(IPCQueryRequest(name: .workspaces)).workspaces
            .filter { $0[keyPath: state] == true }.map(\.rawName)
    }

    private func assertEveryChangeIsReported(
        _ token: WindowToken, mode: TrackedWindowMode, in fixture: Fixture, line: UInt = #line
    ) {
        let manager = fixture.controller.workspaceManager
        XCTAssertEqual(
            fixture.channels { open(token, mode: mode, in: fixture.other, by: fixture) },
            everyChannel, "open", line: line
        )
        XCTAssertEqual(
            fixture.channels { manager.setWorkspace(for: token, to: fixture.shown) }, everyChannel, "move", line: line
        )
        XCTAssertEqual(
            fixture.channels { _ = manager.removeWindow(pid: token.pid, windowId: token.windowId) },
            everyChannel, "close", line: line
        )
    }

    private func open(
        _ token: WindowToken, mode: TrackedWindowMode, in workspace: WorkspaceDescriptor.ID, by fixture: Fixture
    ) {
        WindowAdmissionTestSupport.track(
            token, in: workspace, bundleId: token.pid == excluded.pid ? "com.example.excluded" : "com.example.player",
            title: "Player", mode: mode, controller: fixture.controller
        )
    }

    private func makeFixture() async throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "WorkspaceWindowChangeEventTests")
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        controller.workspaceManager.applyMonitorConfigurationChange([
            Monitor(
                id: .init(displayId: 1), displayId: 1, frame: screen, visibleFrame: screen,
                hasNotch: false, name: "Events"
            )
        ])
        controller.settings.workspaceBar.excludedBundleIDs = ["com.example.excluded"]
        let shown = try XCTUnwrap(WindowAdmissionTestSupport.workspace(
            named: "8", layoutType: .dwindle, controller: controller
        ))
        let other = try XCTUnwrap(WindowAdmissionTestSupport.workspace(
            named: "9", layoutType: .dwindle, controller: controller
        ))
        _ = controller.workspaceManager.focusWorkspace(named: "8")
        let bridge = IPCApplicationBridge(
            controller: controller, appVersion: "0.0.0-test", sessionToken: "session", authorizationToken: "token"
        )
        controller.ipcApplicationBridge = bridge
        let stream = await bridge.stream(for: .windowsChanged)
        controller.hasStartedServices = true
        addTeardownBlock { @MainActor in
            controller.hasStartedServices = false
            controller.surfaceReconciler.cleanup()
            withExtendedLifetime(stream) {}
            await bridge.shutdown()
        }
        return Fixture(controller: controller, bridge: bridge, shown: shown, other: other)
    }
}
