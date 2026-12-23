// SPDX-License-Identifier: GPL-2.0-only

import ApplicationServices
import Foundation
@testable import Galene
import XCTest

/// A new window must not wait for a scan that is only looking at single apps.
@MainActor
final class NewWindowDuringScanTests: XCTestCase {
    private let windowId: UInt32 = 730_001

    private func controller(
        scanning scope: RescanScope, afterFirstScan: Bool = true
    ) -> WMController {
        let controller = WindowAdmissionTestSupport.controller()
        let refresh = controller.layoutRefreshController
        refresh.layoutState.hasCompletedInitialRefresh = afterFirstScan
        refresh.layoutState.activeRefresh = .init(kind: .fullRescan, reason: .appLaunched, rescanScope: scope)
        refresh.layoutState.activeFullEnumerationCount = 1
        controller.axEventHandler.windowInfoProvider = { _ in nil }
        return controller
    }

    private func finish(_ controller: WMController) {
        controller.axEventHandler.cleanup()
        controller.layoutRefreshController.layoutState.activeFullEnumerationCount = 0
        controller.layoutRefreshController.resetState()
    }

    private let oneApp = RescanScope.targeted(appPIDs: [730_100], nativeSpaceIds: [])

    func testANewWindowPassesTheScanOfOneApp() {
        let controller = controller(scanning: oneApp)
        defer { finish(controller) }
        controller.axEventHandler.processCreatedWindow(windowId: windowId)
        XCTAssertFalse(controller.axEventHandler.isCreatedWindowDeferred(windowId))
        XCTAssertTrue(controller.axEventHandler.hasQueuedCreateOrDestroy(windowId: windowId))
    }

    func testItStillWaitsForAScanOfEverything() {
        let controller = controller(scanning: .all)
        defer { finish(controller) }
        controller.axEventHandler.processCreatedWindow(windowId: windowId)
        XCTAssertTrue(controller.axEventHandler.isCreatedWindowDeferred(windowId))
    }

    func testItStillWaitsForTheVeryFirstScan() {
        let controller = controller(scanning: oneApp, afterFirstScan: false)
        defer { finish(controller) }
        controller.axEventHandler.processCreatedWindow(windowId: windowId)
        XCTAssertTrue(controller.axEventHandler.isCreatedWindowDeferred(windowId))
    }

    func testAWindowThatReplacesAnotherOneStillWaits() {
        let controller = controller(scanning: oneApp)
        defer { finish(controller) }
        controller.axEventHandler.protectDeferredReplacement(
            windowId: windowId, token: WindowToken(pid: 730_100, windowId: 730_002), scope: oneApp
        )
        controller.axEventHandler.processCreatedWindow(windowId: windowId)
        XCTAssertTrue(controller.axEventHandler.isCreatedWindowDeferred(windowId))
    }

    func testItsPlaceDoesNotWaitForTheScanEither() throws {
        let controller = controller(scanning: oneApp)
        defer { finish(controller) }
        let refresh = controller.layoutRefreshController
        let workspace = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(named: "1", layoutType: .dwindle, controller: controller)
        )
        refresh.placeNewWindow(in: workspace)
        XCTAssertNil(refresh.layoutState.pendingRefresh, "nothing may be left waiting behind the scan")
        XCTAssertEqual(refresh.layoutState.activeRefresh?.kind, .fullRescan, "the scan itself goes on")
        XCTAssertFalse(refresh.layoutState.didExecuteEffectPlan, "the scan's own bookkeeping is untouched")
    }

    func testTheFirstLooksAreQuickAndSlowAppsGetNoLessTime() {
        let delays = AXEventHandler.createdWindowRetryDelays
        XCTAssertEqual(delays.first, .milliseconds(10))
        XCTAssertEqual(delays, delays.sorted())
        XCTAssertGreaterThanOrEqual(delays.reduce(.zero, +), .milliseconds(500))
        XCTAssertEqual(AXEventHandler.createdWindowRetryLimit, delays.count)
    }
}
