// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
enum OwnPicture {
    // Held only by the pages that show it, so it is read once for them and gone when they are.
    private static weak var shown: NSImage?
    // The sidebar draws this one again and again.
    static let galene = mark("galene")

    static func icon() -> NSImage? {
        if let shown { return shown }
        let icon = Bundle.main.resourceURL.flatMap(icon(resources:))
        shown = icon
        return icon
    }

    static func icon(resources: URL) -> NSImage? {
        NSImage(contentsOf: resources.appendingPathComponent("AppIcon.icns"))
    }

    static func mark(_ app: String) -> NSImage? {
        let mark = Bundle.galeneResource(named: "\(app)-mark", withExtension: "pdf").flatMap(NSImage.init(contentsOf:))
        mark?.isTemplate = true
        return mark
    }
}
