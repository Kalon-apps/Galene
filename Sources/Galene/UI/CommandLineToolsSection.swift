// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct CommandLineToolsSection: View {
    private let manager = AppCLIManager()
    @State private var status: AppCLIExposureStatus?

    var body: some View {
        Section("Command-Line Tools") {
            switch status {
            case let .homebrewManaged(url):
                LabeledContent("Managed by Homebrew", value: url.path)
            case let .appManaged(url, onPath):
                LabeledContent("Installed CLI", value: url.path)
                if !onPath {
                    SettingsCaption("Add the CLI directory to your PATH to use omniwmctl in Terminal.")
                }
                Button("Remove CLI from PATH…", action: remove)
            case let .notInstalled(url, _):
                LabeledContent("CLI Location", value: url.path)
                Button("Install CLI to PATH…", action: install)
            case let .conflict(url):
                Label("Another file occupies \(url.path).", systemImage: "exclamationmark.triangle")
            case nil:
                EmptyView()
            }
        }
        .onAppear { status = manager.exposureStatus() }
    }

    private func install() {
        let current = manager.exposureStatus()
        guard case let .notInstalled(linkURL, directoryOnPath) = current else {
            status = current
            return
        }
        var message = "Galene will create a symlink at \(linkURL.path) pointing to its bundled omniwmctl binary."
        if !directoryOnPath {
            message += "\n\n\(linkURL.deletingLastPathComponent().path) is not currently in your PATH, "
                + "so Terminal may not find `omniwmctl` until you add that directory."
        }
        guard confirm("Install CLI to PATH?", message, action: "Install") else { return }
        do {
            let result = try manager.installCLIToPATH()
            status = manager.exposureStatus()
            inform("CLI Installed", result.message)
        } catch {
            inform("CLI Install Failed", error.localizedDescription)
        }
    }

    private func remove() {
        let message = "Galene will remove the symlink it created for `omniwmctl`."
        guard confirm("Remove CLI from PATH?", message, action: "Remove") else { return }
        do {
            let result = try manager.removeInstalledCLI()
            status = manager.exposureStatus()
            inform("CLI Link Updated", result.message)
        } catch {
            inform("CLI Removal Failed", error.localizedDescription)
        }
    }

    private func confirm(_ title: String, _ message: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func inform(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

extension AppCLIInstallResult {
    var message: String {
        switch self {
        case let .installed(linkURL, directoryOnPath),
             let .alreadyInstalled(linkURL, directoryOnPath):
            let state = directoryOnPath
                ? "You can now run `omniwmctl` from Terminal."
                : "Add \(linkURL.deletingLastPathComponent().path) to PATH before using `omniwmctl` in Terminal."
            return "\(linkURL.path)\n\n\(state)"
        case let .homebrewManaged(linkURL):
            return "Homebrew already manages `omniwmctl` at \(linkURL.path)."
        case let .notInstalled(linkURL):
            return "No Galene-managed CLI symlink was found at \(linkURL.path)."
        case let .removed(linkURL):
            return "Removed Galene's CLI symlink at \(linkURL.path)."
        }
    }
}
