// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An app on the list as a person knows it: by its name and icon, or by its identifier when it is not on this Mac.
struct KeptAppInfo {
    let name: String
    let icon: NSImage?

    @MainActor
    init(bundleId: String, find: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) {
        guard let url = find(bundleId) else {
            name = bundleId
            icon = nil
            return
        }
        name = url.deletingPathExtension().lastPathComponent
        icon = NSWorkspace.shared.icon(forFile: url.path)
    }

    /// The apps that were chosen and are not on the list yet.
    static func adding(_ chosen: [URL], to apps: [String]) -> [String] {
        chosen.reduce(into: apps) { result, url in
            guard let bundleId = Bundle(url: url)?.bundleIdentifier,
                  !SettingsExport.KeepRunning(apps: result).contains(bundleId)
            else { return }
            result.append(bundleId)
        }
    }
}

struct KeepRunningSection: View {
    static let title = "Always Keep Running"
    let settings: SettingsStore
    @State private var isChoosing = false

    var body: some View {
        Section(Self.title) {
            ForEach(Array(settings.keepRunning.apps.enumerated()), id: \.element) { index, bundleId in
                row(bundleId, at: index)
            }
            .settingsField(.keepRunningApps)
            Button("Add App…") { isChoosing = true }
                .id("Add App…")
                .settingsField(.keepRunningApps)
                .fileImporter(
                    isPresented: $isChoosing, allowedContentTypes: [.application], allowsMultipleSelection: true
                ) { add((try? $0.get()) ?? []) }
                .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
            SettingsCaption(
                "When one of these apps quits or crashes, it is opened again after a few seconds, also when you quit it yourself. Closing its window never ends it. Remove it here to close it for good."
            )
            SettingsCaption(
                "Galene itself is opened again by Kalon, the status bar, so that works only while Kalon is running."
            )
        }
        .id(Self.title)
    }

    private func row(_ bundleId: String, at index: Int) -> some View {
        let app = KeptAppInfo(bundleId: bundleId)
        return HStack(spacing: 8) {
            Group {
                if let icon = app.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed")
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            Text(app.name)
            if app.icon == nil {
                Text("Not on this Mac").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Remove", role: .destructive) { remove(at: index) }
                .accessibilityLabel("Remove \(app.name)")
        }
    }

    private func add(_ chosen: [URL]) {
        let apps = settings.keepRunning.apps
        let added = KeptAppInfo.adding(chosen, to: apps)
        edit(keeping: apps.indices.map(Optional.some) + Array(repeating: nil, count: added.count - apps.count), added)
    }

    private func remove(at index: Int) {
        var apps = settings.keepRunning.apps
        guard apps.indices.contains(index) else { return }
        let rows = apps.indices.filter { $0 != index }.map(Optional.some)
        apps.remove(at: index)
        edit(keeping: rows, apps)
    }

    private func edit(keeping rows: [Int?], _ apps: [String]) {
        guard apps != settings.keepRunning.apps else { return }
        settings.editList(at: ["keepRunning", "apps"], keeping: rows) { settings.keepRunning.apps = apps }
    }
}
