// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import XCTest

@MainActor
final class OverlappingWorkspaceMoveFocusCancellationTests: XCTestCase {
    func testQueuedMoveCannotReplaceANewerManagedFocusRequest() async throws {
        let fixture = try OverlappingMoveFixture()
        defer { fixture.close() }
        await fixture.layOutWindows()
        try fixture.select(fixture.moving)
        fixture.controller.workspaceNavigationHandler.moveFocusedWindow(
            toRawWorkspaceID: try XCTUnwrap(fixture.controller.workspaceManager.descriptor(for: fixture.destination)?.name)
        )
        XCTAssertNotNil(fixture.controller.layoutRefreshController.layoutState.pendingRefresh)
        let newer = try XCTUnwrap(fixture.controller.focusWindow(fixture.sibling))
        let intent = fixture.controller.intentLedger.newestFocusIntentId()

        await WindowAdmissionTestSupport.drainLayoutRefreshes(fixture.controller)

        XCTAssertEqual(fixture.controller.intentLedger.newestFocusIntentId(), intent)
        XCTAssertEqual(fixture.controller.intentLedger.activeManagedRequest?.requestId, newer.requestId)
        XCTAssertEqual(fixture.controller.workspaceManager.pendingFocusedToken, fixture.sibling)
    }

    func testQueuedMoveCannotReclaimNewerExternalFocus() async throws {
        let fixture = try OverlappingMoveFixture()
        defer { fixture.close() }
        await fixture.layOutWindows()
        try fixture.select(fixture.moving)
        fixture.controller.workspaceNavigationHandler.moveFocusedWindow(
            toRawWorkspaceID: try XCTUnwrap(fixture.controller.workspaceManager.descriptor(for: fixture.destination)?.name)
        )
        XCTAssertNotNil(fixture.controller.layoutRefreshController.layoutState.pendingRefresh)
        let intent = fixture.controller.intentLedger.newestFocusIntentId()
        XCTAssertTrue(fixture.controller.workspaceManager.recordExternalFocus())

        await WindowAdmissionTestSupport.drainLayoutRefreshes(fixture.controller)

        XCTAssertEqual(fixture.controller.intentLedger.newestFocusIntentId(), intent)
        XCTAssertTrue(fixture.controller.workspaceManager.nativeFocusOwner.isExternal)
        XCTAssertNil(fixture.controller.workspaceManager.pendingFocusedToken)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }
}
