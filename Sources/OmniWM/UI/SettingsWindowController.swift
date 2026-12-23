// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private let presenter: HostedWindowPresenter
    private let navigation = SettingsNavigationModel()
    private let windowCornerPreferences = GlobalWindowCornerPreferences()

    init(presenter: HostedWindowPresenter = HostedWindowPresenter()) {
        self.presenter = presenter
    }

    var window: NSWindow? {
        presenter.window
    }

    func show(
        settings: SettingsStore,
        controller: WMController,
        section: SettingsSection? = nil,
        anchor: String? = nil,
        presentMonitorSetup: Bool = false,
        appRuleDraft: AppRuleDraft? = nil
    ) {
        windowCornerPreferences.refresh()
        if presentMonitorSetup {
            navigation.requestMonitorSetupPresentation()
        } else if let section {
            navigation.request(SettingsRoute(section: section, anchor: anchor))
        }
        if let appRuleDraft { navigation.presentRuleDraft(appRuleDraft) }

        presenter.present(
            title: "OmniWM Settings",
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            contentSize: NSSize(width: 1040, height: 792),
            minSize: NSSize(width: 760, height: 560),
            configure: { [weak self] window in
                window.delegate = self
                settings.formulaConfirmation.canPresent = { [weak window] in
                    guard let window else { return false }
                    return window.isKeyWindow || window.attachedSheet?.isKeyWindow == true
                }
            },
            onWillClose: { [weak self] in
                settings.formulaConfirmation.canPresent = nil
                settings.formulaConfirmation.discard()
                self?.navigation.ruleEditorState.isDirty = false
            },
            content: {
                SettingsView(
                    settings: settings,
                    controller: controller,
                    windowCornerPreferences: windowCornerPreferences,
                    navigation: navigation
                )
            }
        )
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard navigation.ruleEditorState.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Discard unsaved changes?"
        alert
            .informativeText =
            "You have unsaved changes to this app rule. Closing the window will discard them."
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        navigation.ruleEditorState.isDirty = false
        return true
    }
}
