// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import GaleneIPC

extension WMController {
    static let nativeFullScreenKey = KeyBinding(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(controlKey | cmdKey))

    func addingNativeFullScreenKey(to bindings: [HotkeyBinding]) -> [HotkeyBinding] {
        let key = HotkeyBinding(
            id: "toggleFullscreenInWorkspace.native", command: .fullscreen(.workspace),
            binding: Self.nativeFullScreenKey
        )
        guard settings.fullScreen.replacesNative, !bindings.contains(where: { $0.binding.conflicts(with: key.binding) })
        else { return bindings }
        return bindings + [key]
    }

    func toggleFullScreenInWorkspace() -> ExternalCommandResult {
        guard let token = managedTokenInFront(), let entry = workspaceManager.entry(for: token) else {
            return toggleNativeFullScreenOfUnmanagedWindow() ? .executed : .notFound
        }
        if canCoverDisplay(entry) { return toggleDisplayCover(of: token) ? .executed : .noChange }
        guard entry.layoutReason == .nativeFullscreen else { return .noChange }
        commandHandler.toggleNativeFullscreenForFocused()
        return .executed
    }

    func fullScreenButtonPress(at location: CGPoint, windowId: Int) -> FullScreenButtonPress? {
        guard isEnabled, settings.fullScreen.replacesNative, !isOverviewOpen(),
              let entry = workspaceManager.entry(forWindowId: windowId), canCoverDisplay(entry),
              isManagedWindowDisplayable(entry), let window = entry.axRef,
              let button = fullScreenButtonFrame(window.element), button.contains(location)
        else { return nil }
        return FullScreenButtonPress(token: entry.token, button: button)
    }

    private func managedTokenInFront() -> WindowToken? {
        switch workspaceManager.nativeFocusOwner {
        case .external, .ownedSurface:
            return frontmostWindowToken()
        case .managed, .none:
            return focusedManagedTokenForCommand()
        }
    }

    private func toggleNativeFullScreenOfUnmanagedWindow() -> Bool {
        guard let pid = commandHandler.frontmostAppPidProvider?()
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier,
            pid != getpid(), let window = Self.focusedWindow(of: pid)
        else { return false }
        let isFullscreen = AXWindowService.isFullscreenAttributeSet(window)
        return AXWindowService.setNativeFullscreen(window, fullscreen: !isFullscreen)
    }
}
