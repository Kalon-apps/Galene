// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct AboutSettingsPage: View {
    static let meaning = "Γαλήνη, Greek for a calm sea, and the sea nymph of that name."
    static let picture =
        "The ferryman's boat lies among the reeds with its painted eye open; " +
        "the pole rests, because the water is asking for nothing."
    static let purpose = "A window manager that puts your windows side by side, so you don't have to arrange them."
    static let license = "GNU General Public License v2.0 only"
    static let copyright = "© 2026 OmniNull and the OmniWM contributors"
    static let origin = "OmniWM 0.9.6 by OmniNull and contributors. They did not make this version and do not support it."
    static let parts = "Luau and Lua, swift-toml, toml++"
    static let family = [
        (mark: "kalon", name: "Kalon, the status bar"),
        (mark: "thyra", name: "Thyra, the launcher"),
        (mark: "theke", name: "Theke, the file manager")
    ]
    static let source = URL(string: "https://github.com/Kalon-apps/Galene")!
    static let omniWM = URL(string: "https://github.com/OmniNull/OmniWM")!

    static func version(_ version: String, build: String, commit: String) -> String {
        "\(version), build \(build) (\(commit))"
    }

    var icon = OwnPicture.icon()

    var body: some View {
        Form {
            Section {
                introduction
            }
            Section {
                LabeledContent("Version", value: Self.version(
                    GaleneBuildInfo.version, build: GaleneBuildInfo.build, commit: GaleneBuildInfo.gitHash
                ))
                LabeledContent("License") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Self.license)
                        Text(Self.copyright).font(.caption)
                    }
                }
                LabeledContent("Source") {
                    Link("github.com/Kalon-apps/Galene", destination: Self.source)
                }
            }
            Section {
                LabeledContent("Based on") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Self.origin).multilineTextAlignment(.trailing)
                        Link("github.com/OmniNull/OmniWM", destination: Self.omniWM)
                    }
                }
                LabeledContent("Also contains", value: Self.parts)
            } footer: {
                relatives
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
    }

    private var introduction: some View {
        HStack(spacing: 24) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 216, height: 216)
                    .padding(-14)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Galene").font(.largeTitle.bold())
                Text(Self.meaning).font(.title3)
                Text(Self.picture).foregroundStyle(.secondary)
                Text(Self.purpose).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 420, alignment: .leading)
        }
        .padding(.vertical, 8)
    }

    private var relatives: some View {
        HStack(spacing: 22) {
            ForEach(Self.family, id: \.mark) { app in
                HStack(spacing: 7) {
                    if let mark = OwnPicture.mark(app.mark) {
                        Image(nsImage: mark).resizable().frame(width: 17, height: 17)
                    }
                    Text(app.name)
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.top, 10)
    }
}
