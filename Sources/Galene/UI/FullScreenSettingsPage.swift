// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct FullScreenSettingsPage: View {
    @Bindable var settings: SettingsStore
    let controller: WMController

    var body: some View {
        Form {
            Section("Full Screen in Workspace") {
                SettingsCaption(
                    "The action Full Screen in Workspace lets a window cover the whole display without leaving its workspace. Do it again and the window goes back to its place. Set a key for it under Hotkeys."
                )
                Toggle(
                    "Use It for the Green Button and Control+Command+F",
                    isOn: Bindable(settings.fullScreen).replacesNative
                )
                .id("Use It for the Green Button and Control+Command+F")
                .settingsField(.fullScreenReplacesNative)
                .onChange(of: settings.fullScreen.replacesNative) { _, _ in controller.applyFullScreenSettings() }
                SettingsCaption(
                    "Hold Option for the green button's own action. Its menu stays as it is."
                )
                Toggle("Bring Back Apps That Go Full Screen", isOn: Bindable(settings.fullScreen).bringsAppsBack)
                    .id("Bring Back Apps That Go Full Screen")
                    .settingsField(.fullScreenBringsAppsBack)
                SettingsCaption(
                    "When an app goes to the full screen of macOS by itself, such as a video player, it is brought back into its workspace and covers the display there. Web browsers are left alone, because they would end the full screen of the video."
                )
                Toggle("Cover the Strip Beside the Notch", isOn: Bindable(settings.fullScreen).coversNotchStrip)
                    .id("Cover the Strip Beside the Notch")
                    .settingsField(.fullScreenCoversNotchStrip)
                    .onChange(of: settings.fullScreen.coversNotchStrip) { _, _ in controller.applyFullScreenSettings() }
                SettingsCaption(
                    "Only when the menu bar hides itself. A menu bar or Dock that is always shown stays free."
                )
            }
            .id("Full Screen in Workspace")
        }
        .formStyle(.grouped)
    }
}
