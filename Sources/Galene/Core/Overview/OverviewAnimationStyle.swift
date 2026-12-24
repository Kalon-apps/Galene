// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum OverviewAnimationStyle: String, CaseIterable, Codable, Sendable {
    case zoom
    case fade
    case none

    var displayName: String {
        switch self {
        case .zoom: "Zoom"
        case .fade: "Fade"
        case .none: "None"
        }
    }

    func surfaceOpacity(at progress: Double) -> Double {
        self == .fade ? progress.clamped(to: 0 ... 1) : 1
    }

    func labelOpacity(at progress: Double) -> Double {
        self == .zoom ? OverviewStageCamera.labelOpacity(at: progress) : 1
    }
}
