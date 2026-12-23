// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import GaleneAutomation
import GaleneIPC

extension ActionCatalog {
    static func appendPresentationBindings(_ specs: inout [ActionSpec]) {
        specs.append(contentsOf: [
            action(
                id: "raiseAllFloatingWindows",
                command: .raiseAllFloatingWindows,
                category: .layout,
                binding: KeyBinding(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(optionKey | shiftKey)),
                keywords: ["float", "floating", "raise"]
            ),
            toggleFloatingFocusActionSpec,
            action(
                id: "rescueOffscreenWindows",
                command: .rescueOffscreenWindows,
                category: .layout,
                binding: .unassigned,
                keywords: ["rescue", "offscreen", "off-screen"]
            ),
            IPCWindowStateCommand.toggleFloating.actionSpec(),
            IPCWindowStateCommand.close.actionSpec(),
            IPCWindowStateCommand.hideApp.actionSpec(),
            openSettingsActionSpec,
            setWindowMarkActionSpec,
            removeWindowMarkActionSpec,
            toggleInactiveDimmingActionSpec,
            action(
                id: "toggleWorkspaceLayout",
                command: .workspace(.toggleLayout),
                category: .layout,
                binding: KeyBinding(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(optionKey | shiftKey)),
                keywords: ["layout", "niri", "dwindle"]
            ),
            toggleOverviewActionSpec
        ])
    }

    static var toggleOverviewTitle: String {
        "Toggle Overview"
    }

    private static var toggleOverviewActionSpec: ActionSpec {
        action(
            id: "toggleOverview",
            command: .toggleOverview,
            category: .focus,
            binding: KeyBinding(keyCode: UInt32(kVK_ANSI_O), modifiers: UInt32(optionKey | shiftKey)),
            keywords: ["overview"]
        )
    }

    private static var toggleInactiveDimmingActionSpec: ActionSpec {
        action(
            id: "toggleInactiveDimming",
            command: .inactiveDimming(.toggle),
            category: .focus,
            binding: .unassigned,
            keywords: ["dim", "dimming", "inactive", "unfocused", "brightness"]
        )
    }

    private static var toggleFloatingFocusActionSpec: ActionSpec {
        action(
            id: "toggleFloatingFocus",
            command: .toggleFloatingFocus,
            category: .focus,
            binding: .unassigned,
            keywords: ["float", "floating", "tiled", "focus", "toggle"]
        )
    }

    static var openSettingsTitle: String {
        "Open Settings"
    }

    private static var openSettingsActionSpec: ActionSpec {
        action(
            id: "openSettings",
            command: .openSettings,
            category: .focus,
            binding: .unassigned,
            keywords: ["settings", "preferences", "options"]
        )
    }

    private static var setWindowMarkActionSpec: ActionSpec {
        action(
            id: "setWindowMark",
            command: .windowMark(.set),
            category: .focus,
            binding: .unassigned,
            keywords: ["mark", "tag", "name", "focused window"]
        )
    }

    private static var removeWindowMarkActionSpec: ActionSpec {
        action(
            id: "removeWindowMark",
            command: .windowMark(.remove),
            category: .focus,
            binding: .unassigned,
            keywords: ["mark", "tag", "remove", "focused window"]
        )
    }
}
