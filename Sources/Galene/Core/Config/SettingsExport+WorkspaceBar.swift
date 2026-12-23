// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension SettingsExport {
    struct WorkspaceBar: Codable, Equatable {
        var excludedBundleIDs: [String] = []

        func excludes(_ bundleID: @autoclosure () -> String?) -> Bool {
            guard !excludedBundleIDs.isEmpty, let bundleID = bundleID() else { return false }
            return excludedBundleIDs.contains(bundleID)
                || excludedBundleIDs.contains {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(bundleID) == .orderedSame
                }
        }
    }
}

extension SettingsExport.WorkspaceBar {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        excludedBundleIDs = try container.decode([String].self, forKey: .excludedBundleIDs)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
