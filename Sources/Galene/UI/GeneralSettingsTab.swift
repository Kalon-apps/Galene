// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct GeneralSettingsTab: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    @State private var loginItems = LoginItemManager()
    @State private var loginRefresh = 0

    var body: some View {
        let startAtLogin = Binding(get: { loginItems.isEnabled }, set: { enabled in
            Task { await loginItems.setEnabled(enabled) }
        })
        Form {
            Section("Startup") {
                Toggle("Start at Login", isOn: startAtLogin)
                    .id("Start at Login")
                    .disabled(loginItems.isRefreshing)
                    .task(id: loginRefresh) { await loginItems.refresh() }
                    .onReceive(
                        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
                    ) { _ in
                        loginRefresh &+= 1
                    }
                if loginItems.requiresApproval {
                    Button("Open Login Items Settings...") {
                        LoginItemManager.openLoginItemsSettings()
                    }
                    .id("Open Login Items Settings...")
                    SettingsCaption(
                        "macOS needs your approval before Galene can start at login. Approve it under System Settings > General > Login Items."
                    )
                }
                if let loginItemError = loginItems.lastErrorDescription {
                    SettingsCaption("Could not update the login item: \(loginItemError)")
                }
                SettingsCaption("Launches Galene automatically when you log in.")
            }
            .id("Startup")
            KeepRunningSection(settings: settings)
        }
        .formStyle(.grouped)
    }
}
