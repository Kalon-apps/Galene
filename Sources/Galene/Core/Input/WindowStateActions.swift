// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
import GaleneAutomation
import GaleneIPC

extension IPCWindowStateCommand {
    func actionDisplayName() -> String {
        switch self {
        case .toggleFloating: "Toggle Focused Window Floating"
        case .close: "Close Focused Window"
        case .hideApp: "Hide Focused App"
        }
    }

    func actionSpec() -> ActionSpec {
        let id: String
        let binding: KeyBinding
        let keywords: [String]
        let category: HotkeyCategory
        switch self {
        case .toggleFloating:
            id = "toggleFocusedWindowFloating"
            binding = .unassigned
            keywords = ["float", "floating"]
            category = .layout
        case .close:
            id = "closeFocusedWindow"
            binding = .unassigned
            keywords = ["close", "quit", "window"]
            category = .focus
        case .hideApp:
            id = "hideFocusedApp"
            binding = KeyBinding(keyCode: UInt32(kVK_ANSI_Q), modifiers: UInt32(optionKey | controlKey))
            keywords = ["hide", "background", "app"]
            category = .focus
        }
        return ActionCatalog.action(
            id: id,
            command: .windowState(self),
            category: category,
            binding: binding,
            keywords: keywords
        )
    }
}
