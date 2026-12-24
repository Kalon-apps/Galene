// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

enum WebContentApps {
    private static let frameworks = ["Electron Framework.framework", "Chromium Embedded Framework.framework"]

    @MainActor
    static func contains(_ app: NSRunningApplication?) -> Bool {
        guard let url = app?.bundleURL else { return false }
        let browsers = URL(string: "https://example.com").map(NSWorkspace.shared.urlsForApplications(toOpen:)) ?? []
        return contains(url, browsers: browsers)
    }

    static func contains(_ app: URL, browsers: [URL]) -> Bool {
        let path = app.resolvingSymlinksInPath().standardizedFileURL
        if browsers.contains(where: { $0.resolvingSymlinksInPath().standardizedFileURL == path }) { return true }
        if Bundle(url: app)?.object(forInfoDictionaryKey: "CrAppModeShortcutID") != nil { return true }
        return frameworks.contains {
            FileManager.default.fileExists(atPath: app.appending(path: "Contents/Frameworks/" + $0).path)
        }
    }
}
