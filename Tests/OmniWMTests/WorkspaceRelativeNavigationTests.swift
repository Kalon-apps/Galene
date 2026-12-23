// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class WorkspaceRelativeNavigationTests: XCTestCase {
    private struct Fixture {
        let controller: WMController
        let monitor: Monitor
        let workspaces: [WorkspaceDescriptor.ID]
    }

    func testRelativeSwitchVisitsEmptyWorkspacesAndWraps() throws {
        let fixture = try makeFixture()
        defer { fixture.controller.deadlineWheel.stop() }

        let last = fixture.workspaces.count - 1

        XCTAssertEqual(cycle(fixture, isNext: true, steps: last + 1), Array(1 ... last) + [0])
        XCTAssertEqual(cycle(fixture, isNext: false, steps: 2), [last, last - 1])
    }

    func testRelativeSwitchStopsAtTheEndsWithoutWrapAround() throws {
        let fixture = try makeFixture()
        defer { fixture.controller.deadlineWheel.stop() }
        fixture.controller.settings.workspaces.switchWrapAround = false
        let last = fixture.workspaces.count - 1

        XCTAssertEqual(cycle(fixture, isNext: false, steps: 2), [0, 0])
        XCTAssertEqual(cycle(fixture, isNext: true, steps: last + 1), Array(1 ... last) + [last])
    }

    private func cycle(_ fixture: Fixture, isNext: Bool, steps: Int) -> [Int?] {
        let manager = fixture.controller.workspaceManager
        return (0 ..< steps).map { _ in
            fixture.controller.commandHandler.handleHotkeyInvocation(
                HotkeyInvocation(command: .workspace(isNext ? .next : .previous))
            )
            let active = manager.activeWorkspaceOrFirst(on: fixture.monitor.id)?.id
            return active.flatMap { fixture.workspaces.firstIndex(of: $0) }
        }
    }

    private func makeFixture() throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "WorkspaceRelativeNavigationTests")
        controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
        let monitor = Monitor(
            id: .init(displayId: 1),
            displayId: 1,
            frame: CGRect(x: 0, y: 0, width: 1600, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 900),
            hasNotch: false,
            name: "Test"
        )
        let manager = controller.workspaceManager
        manager.applyMonitorConfigurationChange([monitor])
        let workspaces = manager.workspaces(on: monitor.id).map(\.id)
        XCTAssertGreaterThan(workspaces.count, 2)
        XCTAssertTrue(manager.setActiveWorkspace(workspaces[0], on: monitor.id))
        return Fixture(controller: controller, monitor: monitor, workspaces: workspaces)
    }
}
