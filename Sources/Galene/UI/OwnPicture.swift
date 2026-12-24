// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

enum OwnPicture {
    static func icon(resources: URL? = Bundle.main.resourceURL) -> NSImage? {
        resources.flatMap { NSImage(contentsOf: $0.appendingPathComponent("AppIcon.icns")) }
    }

    static func mark(_ app: String) -> NSImage? {
        let mark = Bundle.galeneResource(named: "\(app)-mark", withExtension: "pdf").flatMap(NSImage.init(contentsOf:))
        mark?.isTemplate = true
        return mark
    }
}
