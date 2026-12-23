// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
struct ApplicationOpening {
    var applicationURL: (_ bundleID: String) -> URL? = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
    }

    var runningProcess: (_ url: URL, _ bundleID: String) -> pid_t? = { url, bundleID in
        let applications = NSWorkspace.shared.runningApplications
        let running = applications.first { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
            ?? applications.first { $0.bundleIdentifier == bundleID }
        return running?.processIdentifier
    }

    var open: (_ url: URL) -> Void = { url in
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in presentFailure(message) }
        }
    }

    private static func presentFailure(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "The app couldn't be opened"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        _ = alert.runModal()
    }
}
