// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

enum RetiredSettings {
    static let sections: Set<String> = [
        "appTheming", "clipboard", "commandPalette", "hiddenBar", "island", "launcher", "monitorBarOverrides",
        "quakeTerminal", "shellPermissions", "statusBar", "statusMenu", "workspaceBar"
    ]

    static let generalFields: Set<String> = [
        "pausePalettePasteDuringSecureInput", "preventSleepEnabled", "tileSettingsWindow", "updateChecksEnabled"
    ]

    private static let hotkeyIDs: Set<String> = [
        "mediaNext", "mediaPlayPause", "mediaPrevious", "openCommandPalette", "openCommunity", "openMenuAnywhere",
        "openWelcome", "renameWorkspace", "toggleHiddenBarPanel", "toggleQuakeTerminal", "toggleSystemStats",
        "toggleWorkspaceBarVisibility", "volumeDown", "volumeMute", "volumeUp"
    ]

    private static let hotkeyPrefixes = [
        "newShellAppWindow.", "openCommandPalette.", "openShellApp.", "palette.", "toggleShellWidget."
    ]

    static func containsHotkey(_ id: String) -> Bool {
        hotkeyIDs.contains(id) || hotkeyPrefixes.contains(where: id.hasPrefix)
    }

    static func removed(from settings: SettingsLuauValue) -> SettingsLuauValue {
        guard case var .record(fields) = settings else { return settings }
        for section in sections { fields.removeValue(forKey: section) }
        if case var .record(general) = fields["general"] {
            for field in generalFields { general.removeValue(forKey: field) }
            fields["general"] = .record(general)
        }
        return .record(fields)
    }
}
