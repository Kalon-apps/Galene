// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
import GaleneAutomation
import GaleneIPC

extension IPCFullscreenCommand {
    func actionDisplayName() -> String {
        switch self {
        case .managed: "Toggle Galene Fullscreen"
        case .native: "Toggle Native Fullscreen"
        case .workspace: "Full Screen in Workspace"
        }
    }

    func actionSpec() -> ActionSpec {
        let id: String
        let binding: KeyBinding
        switch self {
        case .managed:
            id = "toggleFullscreen"
            binding = KeyBinding(keyCode: UInt32(kVK_Return), modifiers: UInt32(optionKey))
        case .native:
            id = "toggleNativeFullscreen"
            binding = .unassigned
        case .workspace:
            id = "toggleFullscreenInWorkspace"
            binding = .unassigned
        }
        return ActionCatalog.action(
            id: id,
            command: .fullscreen(self),
            category: .layout,
            binding: binding
        )
    }
}
