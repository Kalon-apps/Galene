// SPDX-License-Identifier: GPL-2.0-only

import Observation

extension SettingsExport {
    /// The apps that are opened again when they end, by bundle identifier.
    struct KeepRunning: Codable, Equatable {
        var apps = ["dev.galene.Galene", "dev.thyra.Thyra", "dev.kalon.Kalon"]

        func contains(_ bundleId: String?) -> Bool {
            guard let bundleId else { return false }
            return apps.contains { $0.caseInsensitiveCompare(bundleId) == .orderedSame }
        }
    }
}

extension SettingsExport.KeepRunning {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        apps = try container.decodeIfPresent([String].self, forKey: .apps) ?? apps
    }
}

@MainActor @Observable
final class KeepRunningSettings {
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onAppsChanged: (@MainActor () -> Void)?

    var apps = SettingsExport.KeepRunning().apps {
        didSet {
            onChange?()
            if apps != oldValue { onAppsChanged?() }
        }
    }

    func export() -> SettingsExport.KeepRunning {
        SettingsExport.KeepRunning(apps: apps)
    }

    func apply(_ values: SettingsExport.KeepRunning) {
        apps = values.apps
    }
}
