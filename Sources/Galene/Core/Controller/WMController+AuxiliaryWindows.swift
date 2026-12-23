// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import GaleneIPC

extension WMController {
    func handleWindowSwitcherAction(_ action: WindowSwitcherAction, generation: UInt64) {
        if case .begin = action {
            guard settings.windowSwitcher.enabled else { return }
            windowSwitcherController.handle(action, generation: generation)
        } else {
            windowSwitcherControllerStorage?.handle(action, generation: generation)
        }
    }

    func updateWindowSwitcherSettings() {
        hotkeys.configureWindowSwitcher(settings.windowSwitcher.export())
        refreshHotkeyFailureSnapshots()
        guard !settings.windowSwitcher.enabled else { return }
        windowSwitcherControllerStorage?.shutdown()
        windowSwitcherControllerStorage = nil
    }

    func invalidateOverviewDeferredActionsForServiceStop() {
        windowActionHandlerStorage?.invalidateOverviewDeferredActionsForServiceStop()
    }

    func openSettings(section: SettingsSection? = nil) {
        settingsWindowController.show(settings: settings, controller: self, section: section)
    }

    func quit() {
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    @discardableResult
    func navigateToWindow(_ handle: WindowHandle) -> Bool {
        windowActionHandler.navigateToExplicitlySelectedWindow(handle: handle)
    }

    func toggleOverview() {
        windowActionHandler.toggleOverview()
    }

    func setOverviewEnabled(_ enabled: Bool) {
        if settings.overview.enabled != enabled {
            settings.overview.enabled = enabled
            guard settings.overview.enabled == enabled else { return }
        }
        if !enabled {
            windowActionHandlerStorage?.releaseOverviewController()
        }
        updateHotkeyBindings(settings.hotkeyBindings)
    }

    func handleOverviewHotkey(_ invocation: HotkeyInvocation) -> OverviewHotkeyDisposition {
        windowActionHandlerStorage?.handleOverviewHotkey(invocation) ?? .inactive
    }

    func updateOverviewSettings() {
        windowActionHandlerStorage?.updateOverviewSettings()
    }

    func isOverviewOpen() -> Bool {
        windowActionHandlerStorage?.isOverviewOpen() ?? false
    }
}
