// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class FocusPolicyWindowFrontingTests: XCTestCase {
    func testWindowFrontingLeaseControls() {
        let cases: [(label: String, owner: FocusPolicyLeaseOwner?, reason: String?, allowed: Bool)] = [
            ("no lease", nil, nil, true),
            ("unrelated recovery", .windowCloseFocusRecovery, "close_recovery", true),
            ("foreign UI", .foreignTransientUI, "foreign_menu", false)
        ]
        for row in cases {
            let engine = FocusPolicyEngine()
            if let owner = row.owner, let reason = row.reason {
                engine.beginLease(
                    owner: owner, reason: reason, suppressesFocusFollowsMouse: true, duration: nil
                )
            }
            let decision = engine.evaluate(.windowFronting)
            XCTAssertEqual(decision.allowsFocusChange, row.allowed, row.label)
            if row.owner == .foreignTransientUI {
                XCTAssertEqual(decision.reason, "foreign_menu")
                engine.endLease(owner: .foreignTransientUI)
                XCTAssertTrue(engine.evaluate(.windowFronting).allowsFocusChange)
            }
        }
    }

    func testForeignTransientUIOutranksOtherLeases() {
        let engine = FocusPolicyEngine()
        engine.beginLease(
            owner: .nativeAppSwitch,
            reason: "app_switch",
            suppressesFocusFollowsMouse: true,
            duration: nil
        )
        engine.beginLease(
            owner: .foreignTransientUI,
            reason: "foreign_menu",
            suppressesFocusFollowsMouse: true,
            duration: nil
        )

        XCTAssertEqual(engine.activeLease?.owner, .foreignTransientUI)
    }

    func testScreenshotSelectionSuppressesOnlyFocusFollowsMouse() {
        let engine = FocusPolicyEngine()
        var selectionActive = true
        engine.screenshotSelectionActiveProvider = { selectionActive }

        XCTAssertFalse(engine.evaluate(.focusFollowsMouse).allowsFocusChange)
        XCTAssertTrue(engine.evaluate(.windowFronting).allowsFocusChange)

        selectionActive = false

        XCTAssertTrue(engine.evaluate(.focusFollowsMouse).allowsFocusChange)
    }
}
