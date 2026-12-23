// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import Galene
import GaleneIPC
import XCTest

@MainActor
final class WorkspaceBarDataSourceTests: XCTestCase {
    private struct Fixture {
        let settings: SettingsStore
        let workspaceManager: WorkspaceManager
        let monitor: Monitor
        let workspaceId: WorkspaceDescriptor.ID
        let appInfoCache: AppInfoCache
    }

    private struct WindowSpec {
        let token: WindowToken
        let bundleId: String?
        let mode: TrackedWindowMode
    }

    private struct FilteringWindows {
        let excludedTiledOne = WindowToken(pid: 42_001, windowId: 42_101)
        let excludedTiledTwo = WindowToken(pid: 42_002, windowId: 42_102)
        let retainedTiledOne = WindowToken(pid: 42_003, windowId: 42_103)
        let retainedTiledTwo = WindowToken(pid: 42_004, windowId: 42_104)
        let excludedFloating = WindowToken(pid: 42_005, windowId: 42_105)
        let retainedFloating = WindowToken(pid: 42_006, windowId: 42_106)

        var specs: [WindowSpec] {
            [
                WindowSpec(token: excludedTiledOne, bundleId: "com.example.excluded", mode: .tiling),
                WindowSpec(token: excludedTiledTwo, bundleId: "com.example.excluded", mode: .tiling),
                WindowSpec(token: retainedTiledOne, bundleId: "com.example.retained.one", mode: .tiling),
                WindowSpec(token: retainedTiledTwo, bundleId: "com.example.retained.two", mode: .tiling),
                WindowSpec(token: excludedFloating, bundleId: "com.example.excluded", mode: .floating),
                WindowSpec(token: retainedFloating, bundleId: "com.example.retained.floating", mode: .floating)
            ]
        }
    }

    func testFiltersEntriesBeforeDeduplicationAndLeavesFloatingWindowsOut() throws {
        let fixture = try makeFixture()
        let windows = FilteringWindows()
        addWindows(windows.specs, to: fixture)

        let projection = project(
            fixture,
            excludedBundleIDs: [" COM.EXAMPLE.EXCLUDED "]
        )
        let item = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })

        XCTAssertEqual(item.windows.count, 2)
        XCTAssertTrue(item.windows.allSatisfy { $0.windowCount == 1 })
        XCTAssertEqual(
            Set(item.windows.flatMap(\.allWindows).map(\.id)),
            Set([windows.retainedTiledOne, windows.retainedTiledTwo])
        )
        XCTAssertFalse(item.windows.flatMap(\.allWindows).contains { $0.id == windows.excludedTiledOne })
        XCTAssertFalse(item.windows.flatMap(\.allWindows).contains { $0.id == windows.excludedTiledTwo })
        XCTAssertFalse(item.windows.flatMap(\.allWindows).contains { $0.id == windows.excludedFloating })

        XCTAssertEqual(fixture.workspaceManager.entries(in: fixture.workspaceId).count, 6)
        XCTAssertEqual(fixture.workspaceManager.entry(for: windows.excludedTiledOne)?.workspaceId, fixture.workspaceId)
        XCTAssertEqual(fixture.workspaceManager.entry(for: windows.excludedTiledOne)?.mode, .tiling)
        XCTAssertEqual(
            fixture.workspaceManager.entry(for: windows.excludedTiledOne)?.managedReplacementMetadata?.bundleId,
            "com.example.excluded"
        )
        XCTAssertEqual(fixture.workspaceManager.entry(for: windows.excludedFloating)?.mode, .floating)
    }

    func testBundlelessManagedEntryFailsOpen() throws {
        let fixture = try makeFixture()
        let token = addWindow(
            pid: 43_001,
            windowId: 43_101,
            bundleId: nil,
            mode: .tiling,
            to: fixture
        )

        let projection = project(
            fixture,
            excludedBundleIDs: ["com.example.excluded"]
        )
        let item = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })

        XCTAssertEqual(item.windows.map(\.id), [token])
        XCTAssertNotNil(fixture.workspaceManager.entry(for: token))
    }

    func testExcludedOnlyWorkspaceStaysInTheListWithoutWindows() throws {
        let fixture = try makeFixture()
        let token = addWindow(
            pid: 44_001,
            windowId: 44_101,
            bundleId: "com.example.excluded",
            mode: .tiling,
            to: fixture
        )
        _ = try XCTUnwrap(fixture.workspaceManager.workspaceId(for: "2", createIfMissing: true))
        _ = fixture.workspaceManager.focusWorkspace(named: "2")

        let projection = project(
            fixture,
            excludedBundleIDs: ["com.example.excluded"]
        )
        let item = try XCTUnwrap(
            projection.items.first { $0.id == fixture.workspaceId }
        )
        XCTAssertTrue(item.windows.isEmpty)
        XCTAssertEqual(fixture.workspaceManager.entry(for: token)?.workspaceId, fixture.workspaceId)
    }

    func testExcludedScratchpadSuppressesOnlyItsBarPill() throws {
        let fixture = try makeFixture()
        let token = addWindow(
            pid: 45_001,
            windowId: 45_101,
            bundleId: "com.example.scratchpad",
            mode: .floating,
            to: fixture
        )
        XCTAssertTrue(fixture.workspaceManager.setScratchpadMembership(token, to: 1))

        let unfiltered = project(
            fixture,
            excludedBundleIDs: []
        )
        XCTAssertEqual(unfiltered.scratchpads.flatMap(\.windows).map(\.id), [token])

        let filtered = project(
            fixture,
            excludedBundleIDs: ["COM.EXAMPLE.SCRATCHPAD"]
        )
        XCTAssertTrue(filtered.scratchpads.isEmpty)
        XCTAssertEqual(fixture.workspaceManager.scratchpadIndex(for: token), 1)
        XCTAssertEqual(fixture.workspaceManager.entry(for: token)?.mode, .floating)
    }

    func testScratchpadPillsAlwaysDeduplicateWindowsByApp() throws {
        let fixture = try makeFixture()
        let first = addWindow(
            pid: 45_201,
            windowId: 45_301,
            bundleId: "com.example.shared-scratchpad",
            mode: .floating,
            to: fixture
        )
        let second = addWindow(
            pid: 45_202,
            windowId: 45_302,
            bundleId: "COM.EXAMPLE.SHARED-SCRATCHPAD",
            mode: .floating,
            to: fixture
        )
        XCTAssertTrue(fixture.workspaceManager.setScratchpadMembership(first, to: 1))
        XCTAssertTrue(fixture.workspaceManager.setScratchpadMembership(second, to: 1))

        let projection = project(
            fixture,
            excludedBundleIDs: []
        )
        let scratchpad = try XCTUnwrap(projection.scratchpads.first)

        XCTAssertEqual(scratchpad.windows.count, 1)
        XCTAssertEqual(scratchpad.windows[0].windowCount, 2)
        XCTAssertEqual(Set(scratchpad.windows[0].allWindows.map(\.id)), Set([first, second]))
    }

    func testWindowItemsCarryBundleIdentityFromReplacementMetadata() throws {
        let fixture = try makeFixture()
        _ = addWindow(pid: 44_001, windowId: 44_101, bundleId: "com.example.first", mode: .tiling, to: fixture)
        _ = addWindow(pid: 44_002, windowId: 44_102, bundleId: nil, mode: .tiling, to: fixture)

        let projection = project(fixture, excludedBundleIDs: [])
        let item = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })

        XCTAssertEqual(Set(item.windows.map(\.bundleId)), Set(["com.example.first", nil]))
    }

    func testWorkspaceBarIPCPayloadIncludesBundleId() throws {
        let controller = WMController(
            settings: makeSettingsStore(),
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
        let monitor = makeMonitor(displayId: 47_001)
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        _ = addWindow(
            token: WindowToken(pid: 47_101, windowId: 47_201),
            bundleId: "com.example.ipc",
            mode: .tiling,
            workspaceId: workspaceId,
            workspaceManager: controller.workspaceManager
        )
        let router = IPCQueryRouter(controller: controller, appVersion: nil, sessionToken: "workspace-bar-bundle-tests")

        let workspaceBar = router.workspaceBarResult()
        let ipcMonitor = try XCTUnwrap(workspaceBar.monitors.first { $0.name == monitor.name })
        let ipcWorkspace = try XCTUnwrap(ipcMonitor.workspaces.first { $0.rawName == "1" })
        let app = try XCTUnwrap(ipcWorkspace.windows.first)

        XCTAssertEqual(app.bundleId, "com.example.ipc")
        let encoded = String(decoding: try IPCWire.makeEncoder().encode(app), as: UTF8.self)
        XCTAssertTrue(encoded.contains("\"bundleId\":\"com.example.ipc\""))
    }

    func testWorkspaceBarIPCUsesFilteredProjectionWhileWindowsQueryRetainsEntry() throws {
        let settings = makeSettingsStore()
        settings.workspaceBar.excludedBundleIDs = ["com.example.ipc"]
        let controller = WMController(
            settings: settings,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
        let monitor = makeMonitor(displayId: 46_001)
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        let token = addWindow(
            token: WindowToken(pid: 46_101, windowId: 46_201),
            bundleId: "com.example.ipc",
            mode: .tiling,
            workspaceId: workspaceId,
            workspaceManager: controller.workspaceManager
        )
        let router = IPCQueryRouter(
            controller: controller,
            appVersion: nil,
            sessionToken: "workspace-bar-exclusion-tests"
        )

        let workspaceBar = router.workspaceBarResult()
        let ipcMonitor = try XCTUnwrap(workspaceBar.monitors.first { $0.name == monitor.name })
        let ipcWorkspace = try XCTUnwrap(ipcMonitor.workspaces.first { $0.rawName == "1" })
        XCTAssertTrue(ipcWorkspace.windows.isEmpty)

        let windows = router.windowsResult(
            IPCQueryRequest(name: .windows, fields: ["id", "mode"])
        )
        XCTAssertEqual(windows.windows.count, 1)
        XCTAssertNotNil(windows.windows[0].id)
        XCTAssertEqual(windows.windows[0].mode, .tiling)
        XCTAssertNotNil(controller.workspaceManager.entry(for: token))
    }

    func testWorkspaceBarFocusUsesIdentityForDuplicateDisplayNames() throws {
        let settings = makeSettingsStore()
        let displayName = "🚀"
        settings.workspaces.configurations = [
            WorkspaceConfiguration(name: "1", displayName: displayName),
            WorkspaceConfiguration(name: "2", displayName: displayName)
        ]
        let controller = WMController(
            settings: settings,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
        let monitor = makeMonitor(displayId: 47_001)
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let sourceWorkspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: false)
        )
        let targetWorkspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "2", createIfMissing: false)
        )
        _ = controller.workspaceManager.focusWorkspace(named: "1")

        let projection = WorkspaceBarDataSource(
            workspaceManager: controller.workspaceManager,
            appInfoCache: controller.appInfoCache,
            settings: settings
        ).projection(for: monitor)
        let sourceItem = try XCTUnwrap(projection.items.first { $0.rawName == "1" })
        let targetItem = try XCTUnwrap(projection.items.first { $0.rawName == "2" })

        XCTAssertEqual(sourceItem.name, displayName)
        XCTAssertEqual(targetItem.name, displayName)
        XCTAssertEqual(sourceItem.rawName, "1")
        XCTAssertEqual(targetItem.rawName, "2")
        XCTAssertNotEqual(sourceItem.rawName, targetItem.rawName)
        XCTAssertEqual(sourceItem.id, sourceWorkspaceId)
        XCTAssertEqual(targetItem.id, targetWorkspaceId)
        XCTAssertNotEqual(sourceItem.id, targetItem.id)
        XCTAssertTrue(controller.windowActionHandler.focusWorkspace(named: targetItem.rawName))
        XCTAssertEqual(controller.workspaceManager.activeWorkspace(on: monitor.id)?.id, targetWorkspaceId)
    }

    func testDeduplicationUsesCaseNormalizedBundleIdentity() throws {
        let fixture = try makeFixture()
        let first = addWindow(
            pid: 48_001,
            windowId: 48_101,
            bundleId: "Com.Example.Shared",
            mode: .tiling,
            to: fixture
        )
        let second = addWindow(
            pid: 48_002,
            windowId: 48_102,
            bundleId: "com.example.shared",
            mode: .tiling,
            to: fixture
        )

        let projection = project(
            fixture,
            excludedBundleIDs: []
        )
        let item = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })
        let window = try XCTUnwrap(item.windows.first)

        XCTAssertEqual(item.windows.count, 1)
        XCTAssertEqual(window.windowCount, 2)
        XCTAssertEqual(Set(window.allWindows.map(\.id)), Set([first, second]))
    }

    func testSameDisplayNameWithDifferentBundleIdsStaysSeparate() throws {
        let fixture = try makeFixture()
        let first = addWindow(
            pid: 49_001,
            windowId: 49_101,
            bundleId: "com.example.first",
            mode: .tiling,
            to: fixture
        )
        let second = addWindow(
            pid: 49_002,
            windowId: 49_102,
            bundleId: "com.example.second",
            mode: .tiling,
            to: fixture
        )

        let projection = project(
            fixture,
            excludedBundleIDs: []
        )
        let item = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })

        XCTAssertEqual(item.windows.map(\.appName), ["Unknown", "Unknown"])
        XCTAssertEqual(Set(item.windows.map(\.id)), Set([first, second]))
        XCTAssertTrue(item.windows.allSatisfy { $0.windowCount == 1 })
    }

    func testMacOSHiddenWindowsRemainVisibleAndSortAfterVisibleWindows() throws {
        let fixture = try makeFixture()
        let hiddenFirst = addWindow(
            pid: 49_101,
            windowId: 49_201,
            bundleId: "com.example.hidden.first",
            mode: .tiling,
            to: fixture
        )
        let visibleFirst = addWindow(
            pid: 49_102,
            windowId: 49_202,
            bundleId: "com.example.visible.first",
            mode: .tiling,
            to: fixture
        )
        let hiddenSecond = addWindow(
            pid: 49_103,
            windowId: 49_203,
            bundleId: "com.example.hidden.second",
            mode: .tiling,
            to: fixture
        )
        let visibleSecond = addWindow(
            pid: 49_104,
            windowId: 49_204,
            bundleId: "com.example.visible.second",
            mode: .tiling,
            to: fixture
        )
        fixture.workspaceManager.setAppHidden(true, pid: hiddenFirst.pid, source: .service)
        fixture.workspaceManager.setAppHidden(true, pid: hiddenSecond.pid, source: .service)

        let projection = project(fixture, excludedBundleIDs: [])
        let item = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })

        XCTAssertEqual(
            item.windows.map(\.id),
            [visibleFirst, visibleSecond, hiddenFirst, hiddenSecond]
        )
        XCTAssertEqual(item.windows.map(\.isAppHidden), [false, false, true, true])
    }

    func testDeduplicatedMixedVisibilityKeepsExactPIDRowsVisibleFirst() throws {
        let fixture = try makeFixture()
        let hidden = addWindow(
            pid: 49_201,
            windowId: 49_301,
            bundleId: "com.example.mixed",
            mode: .tiling,
            to: fixture
        )
        let visible = addWindow(
            pid: 49_202,
            windowId: 49_302,
            bundleId: "COM.EXAMPLE.MIXED",
            mode: .tiling,
            to: fixture
        )
        fixture.workspaceManager.setAppHidden(true, pid: hidden.pid, source: .service)

        let projection = project(fixture, excludedBundleIDs: [])
        let workspace = try XCTUnwrap(projection.items.first { $0.id == fixture.workspaceId })
        let item = try XCTUnwrap(workspace.windows.first)

        XCTAssertEqual(workspace.windows.count, 1)
        XCTAssertEqual(item.windowCount, 2)
        XCTAssertFalse(item.isAppHidden)
        XCTAssertEqual(item.allWindows.map(\.id), [visible, hidden])
        XCTAssertEqual(item.allWindows.map(\.isAppHidden), [false, true])
        XCTAssertEqual(item.allWindows.map(\.id.pid), [visible.pid, hidden.pid])
    }

    private func project(_ fixture: Fixture, excludedBundleIDs: [String]) -> WorkspaceBarProjection {
        fixture.settings.workspaceBar.excludedBundleIDs = excludedBundleIDs
        return WorkspaceBarDataSource(
            workspaceManager: fixture.workspaceManager,
            appInfoCache: fixture.appInfoCache,
            settings: fixture.settings
        ).projection(for: fixture.monitor)
    }

    private func addWindow(
        pid: pid_t,
        windowId: Int,
        bundleId: String?,
        mode: TrackedWindowMode,
        to fixture: Fixture
    ) -> WindowToken {
        addWindow(
            token: WindowToken(pid: pid, windowId: windowId),
            bundleId: bundleId,
            mode: mode,
            workspaceId: fixture.workspaceId,
            workspaceManager: fixture.workspaceManager
        )
    }

    private func addWindows(_ specs: [WindowSpec], to fixture: Fixture) {
        for spec in specs {
            _ = addWindow(
                token: spec.token,
                bundleId: spec.bundleId,
                mode: spec.mode,
                workspaceId: fixture.workspaceId,
                workspaceManager: fixture.workspaceManager
            )
        }
    }

    private func addWindow(
        token: WindowToken,
        bundleId: String?,
        mode: TrackedWindowMode,
        workspaceId: WorkspaceDescriptor.ID,
        workspaceManager: WorkspaceManager
    ) -> WindowToken {
        workspaceManager.addWindow(
            AXWindowRef(
                element: AXUIElementCreateApplication(token.pid),
                windowId: token.windowId
            ),
            pid: token.pid,
            windowId: token.windowId,
            to: workspaceId,
            mode: mode,
            managedReplacementMetadata: ManagedReplacementMetadata(
                bundleId: bundleId,
                workspaceId: workspaceId,
                mode: mode,
                role: kAXWindowRole as String,
                subrole: kAXStandardWindowSubrole as String,
                title: "Window \(token.windowId)",
                windowLevel: 0,
                parentWindowId: nil,
                frame: CGRect(x: 40, y: 50, width: 600, height: 400)
            )
        )
    }

    private func makeFixture() throws -> Fixture {
        let settings = makeSettingsStore()
        let workspaceManager = WorkspaceManager(settings: settings)
        let monitor = makeMonitor(displayId: 40_001)
        workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspaceId = try XCTUnwrap(
            workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        _ = workspaceManager.focusWorkspace(named: "1")
        return Fixture(
            settings: settings,
            workspaceManager: workspaceManager,
            monitor: monitor,
            workspaceId: workspaceId,
            appInfoCache: AppInfoCache()
        )
    }

    private func makeMonitor(displayId: CGDirectDisplayID) -> Monitor {
        Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 860),
            hasNotch: false,
            name: "Workspace Bar Exclusion Test"
        )
    }

    private func makeSettingsStore() -> SettingsStore {
        let root = TestTemporaryDirectory.make(prefix: "GaleneWorkspaceBarDataSourceTests")
        return SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
    }
}
