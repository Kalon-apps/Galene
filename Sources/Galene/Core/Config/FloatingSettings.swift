// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Observation

extension SettingsExport {
    struct Floating: Codable, Equatable {
        static let percentRange = 20.0 ... 100.0

        var resizeOnToggle = true
        var widthPercent = 60.0
        var heightPercent = 70.0

        func normalized() -> Self {
            var result = self
            result.widthPercent = Self.normalized(widthPercent, fallback: Self().widthPercent)
            result.heightPercent = Self.normalized(heightPercent, fallback: Self().heightPercent)
            return result
        }

        func size(in area: CGSize) -> CGSize {
            CGSize(
                width: (area.width * widthPercent / 100).rounded(),
                height: (area.height * heightPercent / 100).rounded()
            )
        }

        private static func normalized(_ percent: Double, fallback: Double) -> Double {
            guard percent.isFinite else { return fallback }
            return min(max(percent, percentRange.lowerBound), percentRange.upperBound)
        }
    }
}

extension SettingsExport.Floating {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        resizeOnToggle = try container.decodeIfPresent(Bool.self, forKey: .resizeOnToggle) ?? resizeOnToggle
        widthPercent = try container.decodeIfPresent(Double.self, forKey: .widthPercent) ?? widthPercent
        heightPercent = try container.decodeIfPresent(Double.self, forKey: .heightPercent) ?? heightPercent
        self = normalized()
    }
}

@MainActor @Observable
final class FloatingSettings {
    private nonisolated static let defaults = SettingsExport.Floating()
    @ObservationIgnored var onChange: (() -> Void)?

    var resizeOnToggle = FloatingSettings.defaults.resizeOnToggle {
        didSet { onChange?() }
    }

    var widthPercent = FloatingSettings.defaults.widthPercent {
        didSet { onChange?() }
    }

    var heightPercent = FloatingSettings.defaults.heightPercent {
        didSet { onChange?() }
    }

    func export() -> SettingsExport.Floating {
        SettingsExport.Floating(
            resizeOnToggle: resizeOnToggle, widthPercent: widthPercent, heightPercent: heightPercent
        ).normalized()
    }

    func apply(_ values: SettingsExport.Floating) {
        resizeOnToggle = values.resizeOnToggle
        widthPercent = values.widthPercent
        heightPercent = values.heightPercent
    }
}
