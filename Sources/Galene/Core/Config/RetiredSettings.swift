// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

enum RetiredSettings {
    static let sections: Set<String> = [
        "appTheming", "clipboard", "commandPalette", "hiddenBar", "island", "launcher", "monitorBarOverrides",
        "quakeTerminal", "shellPermissions", "statusBar", "statusMenu"
    ]

    static let fieldsBySection: [String: Set<String>] = [
        "general": [
            "pausePalettePasteDuringSecureInput", "preventSleepEnabled", "tileSettingsWindow", "updateChecksEnabled"
        ],
        "workspaceBar": [
            "accentColor", "autoHide", "autoHideHideDelayMilliseconds", "autoHideRevealDelayMilliseconds",
            "backgroundOpacity", "deduplicateAppIcons", "edgeReveal", "enabled", "fillLeftOfNotchWidth", "fullWidth",
            "fullWidthIgnoresDock", "fullWidthNotchMode", "height", "hideEmptyWorkspaces", "hideInNativeFullscreen",
            "hoverPreviewsEnabled", "iconOverrides", "inactiveIconOpacity", "notchActiveZoneWidth", "notchMode",
            "notificationBadgeRefreshIntervalSeconds", "notificationBadges", "position", "reserveLayoutSpace",
            "revealHoldMilliseconds", "revealModifier", "showAccentHighlights", "showFloatingWindows",
            "showItemBackgrounds", "showLabels", "solidBlackBackground", "systemStatsButton", "textColor",
            "transparentBackground", "windowLevel", "xOffset", "yOffset"
        ]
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
        for (section, retired) in fieldsBySection {
            guard case let .record(values) = fields[section] else { continue }
            fields[section] = .record(values.filter { !retired.contains($0.key) })
        }
        return .record(fields)
    }
}
