// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import Galene
import XCTest

@MainActor
final class RetiredSettingsTests: XCTestCase {
    private let source = Data("""
    return {
        appTheming = { terminalColors = "palette" },
        clipboard = { historyEnabled = true, maxItems = 20 },
        commandPalette = { openExpanded = false },
        gaps = { size = 7 },
        general = {
            animationsEnabled = false,
            pausePalettePasteDuringSecureInput = true,
            preventSleepEnabled = true,
            tileSettingsWindow = true,
            updateChecksEnabled = false,
        },
        hiddenBar = { enabled = true, hiddenBundleIDs = { "com.example.menu" } },
        hotkeys = {
            { binding = "Option+J", id = "focus.down" },
            { binding = "Control+Option+Space", id = "openCommandPalette" },
            { binding = "Option+Grave", id = "toggleQuakeTerminal" },
            { binding = "Unassigned", id = "openCommandPalette.windows" },
            { binding = "Unassigned", id = "toggleShellWidget.clock" },
        },
        island = { enabled = true },
        launcher = { terminal = "ghostty" },
        monitorBarOverrides = {},
        quakeTerminal = { enabled = true, provider = "ghostty" },
        shellPermissions = {},
        statusBar = { enabled = true },
        statusMenu = { showControls = true },
        workspaceBar = {
            enabled = true,
            excludedBundleIDs = { "com.example.panel" },
            height = 24,
            position = "overlappingMenuBar",
        },
    }
    """.utf8)

    func testSettingsOfRemovedFeaturesAreIgnoredAndTheRestIsKept() throws {
        let export = try SettingsLuauDocument(source).export

        XCTAssertEqual(export.gaps.size, 7)
        XCTAssertFalse(export.animationsEnabled)
        XCTAssertEqual(export.workspaceBar.excludedBundleIDs, ["com.example.panel"])
        let bindings = export.hotkeyBindings.filter { !$0.binding.isUnassigned }
        XCTAssertEqual(bindings.first { $0.id == "focus.down" }?.binding.displayString, "⌥J")
        XCTAssertFalse(bindings.contains { RetiredSettings.containsHotkey($0.id) })
    }

    func testAMistypedSectionFieldOrShortcutIsStillReported() {
        let mistakes = [
            "return { workspaceBars = {} }",
            "return { workspaceBar = { heights = 24 } }",
            "return { general = { preventSleepEnable = true } }",
            "return { hotkeys = { { binding = \"Unassigned\", id = \"openCommandPalettes\" } } }"
        ]
        for mistake in mistakes {
            XCTAssertThrowsError(try SettingsLuauDocument(Data(mistake.utf8)), mistake)
        }
    }

    func testSavingAChangeLeavesTheOldSectionsInTheFile() throws {
        let document = try SettingsLuauDocument(source)
        var desired = document.export
        desired.gaps.size = 9

        let edited = try document.edit(from: document.export, to: desired).source

        XCTAssertEqual(
            String(decoding: edited, as: UTF8.self),
            String(decoding: source, as: UTF8.self).replacingOccurrences(of: "size = 7", with: "size = 9")
        )
        XCTAssertEqual(try SettingsLuauDocument(edited).export, desired)
    }
}
