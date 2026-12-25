// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Observation

extension SettingsExport {
    struct FullScreen: Codable, Equatable {
        var replacesNative = true
        var bringsAppsBack = false
        var coversNotchStrip = true
    }
}

extension SettingsExport.FullScreen {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        replacesNative = try container.decodeIfPresent(Bool.self, forKey: .replacesNative) ?? replacesNative
        bringsAppsBack = try container.decodeIfPresent(Bool.self, forKey: .bringsAppsBack) ?? bringsAppsBack
        coversNotchStrip = try container.decodeIfPresent(Bool.self, forKey: .coversNotchStrip) ?? coversNotchStrip
    }
}

@MainActor @Observable
final class FullScreenSettings {
    private nonisolated static let defaults = SettingsExport.FullScreen()
    @ObservationIgnored var onChange: (() -> Void)?

    var replacesNative = FullScreenSettings.defaults.replacesNative {
        didSet { onChange?() }
    }

    var bringsAppsBack = FullScreenSettings.defaults.bringsAppsBack {
        didSet { onChange?() }
    }

    var coversNotchStrip = FullScreenSettings.defaults.coversNotchStrip {
        didSet { onChange?() }
    }

    func export() -> SettingsExport.FullScreen {
        SettingsExport.FullScreen(
            replacesNative: replacesNative, bringsAppsBack: bringsAppsBack, coversNotchStrip: coversNotchStrip
        )
    }

    func apply(_ values: SettingsExport.FullScreen) {
        replacesNative = values.replacesNative
        bringsAppsBack = values.bringsAppsBack
        coversNotchStrip = values.coversNotchStrip
    }
}
