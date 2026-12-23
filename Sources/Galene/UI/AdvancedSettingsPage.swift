// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct AdvancedSettingsPage: View {
    @Bindable var settings: SettingsStore
    @State private var fileStatus: SettingsFileStatus?

    var body: some View {
        Form {
            Section("Configuration Files") {
                HStack {
                    Button("Reveal Settings File") { fileAction(.reveal) }
                    Button("Edit Settings File…") { fileAction(.open) }
                }
                if let fileStatus {
                    Label(fileStatus.message, systemImage: fileStatus.icon).foregroundStyle(fileStatus.color)
                }
            }
            .id("Configuration Files")
            Section("Automation") {
                Toggle("Enable IPC", isOn: $settings.ipcEnabled)
                    .settingsField(.generalIpcEnabled)
                SettingsCaption("Allows local commands and scripts to control Galene.")
            }
            .id("Automation")
            CommandLineToolsSection()
                .id("Command-Line Tools")
        }
        .formStyle(.grouped)
    }

    private func fileAction(_ action: SettingsFileAction) {
        do { fileStatus = try SettingsFileWorkflow.perform(action, settings: settings) }
        catch { fileStatus = .error(error.localizedDescription) }
    }
}
