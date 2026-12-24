// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct FloatingSettingsPage: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Form {
            Section("Floating Windows") {
                Toggle("Resize When Made Floating", isOn: Bindable(settings.floating).resizeOnToggle)
                    .id("Resize When Made Floating")
                    .settingsField(.floatingResizeOnToggle)
                SettingsCaption(
                    "When you make a tiled window float with Toggle Focused Window Floating, it takes this share of the display, without gaps and bar, and is centered. Move or resize it and it comes back to that place next time. Off keeps the size of the tile."
                )
                percentRow(
                    "Floating Width", field: .floatingWidthPercent,
                    value: Bindable(settings.floating).widthPercent
                )
                percentRow(
                    "Floating Height", field: .floatingHeightPercent,
                    value: Bindable(settings.floating).heightPercent
                )
            }
            .id("Floating Windows")
        }
        .formStyle(.grouped)
    }

    private func percentRow(_ label: String, field: SettingsFieldID, value: Binding<Double>) -> some View {
        SettingsSliderRow(
            field: .init(field),
            label: label,
            value: value,
            range: SettingsExport.Floating.percentRange,
            step: 1,
            valueText: "\(Int(value.wrappedValue.rounded())) %",
            valueWidth: 64
        )
        .id(label)
        .disabled(!settings.floating.resizeOnToggle)
    }
}
