// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension Bundle {
    var appVersion: String? {
        infoDictionary?["CFBundleShortVersionString"] as? String
    }

    static func galeneResource(
        named name: String, withExtension fileExtension: String, resources: URL? = Bundle.main.resourceURL
    ) -> URL? {
        let packed = resources?.appendingPathComponent("Galene_Galene.bundle/\(name).\(fileExtension)")
        if let packed, FileManager.default.fileExists(atPath: packed.path) { return packed }
        return Bundle.module.url(forResource: name, withExtension: fileExtension)
    }
}
