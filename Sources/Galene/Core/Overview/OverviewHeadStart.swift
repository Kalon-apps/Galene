// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

struct OverviewHeadStart: Equatable {
    static let none = OverviewHeadStart(distance: 0)
    static let fastestPace = 3.0

    let distance: Double

    func caughtUp(_ fingers: Double) -> (progress: Double, pace: Double) {
        guard distance > 0 else { return (fingers - distance, 1) }
        guard fingers > 0 else { return (fingers, 1) }
        guard fingers >= distance else { return (0, 0) }
        let pace = distance < 1 ? min(1 / (1 - distance), Self.fastestPace) : Self.fastestPace
        let progress = (fingers - distance) * pace
        return progress < fingers ? (progress, progress > 0 ? pace : 1) : (fingers, 1)
    }
}
