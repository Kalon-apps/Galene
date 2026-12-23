// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class ContiguousSectionsSettingsExportTests: XCTestCase {
    func testAllMovedFieldsRemainRequired() throws {
        let sections = [
            "borders": ["enabled", "width"],
            "borders.color": ["red", "green", "blue", "alpha"],
            "gestures": [
                "scrollEnabled", "scrollSensitivity", "scrollModifierKey",
                "fingerCount", "invertDirection", "trackpadScrollStyle",
                "workspaceSwipeEnabled", "workspaceSwipeFingerCount", "workspaceSwipeAxis"
            ]
        ]
        for (section, keys) in sections {
            try SettingsLuauFixture.assertRequiredFields(keys, in: section)
        }
    }
}
