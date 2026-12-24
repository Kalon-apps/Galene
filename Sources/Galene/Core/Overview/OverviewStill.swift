// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

final class OverviewStill: Sendable {
    enum Detail {
        case screen
        case overview

        var captureOptions: UInt32 {
            let wholeWindow: UInt32 = (1 << 11) | (1 << 15)
            return self == .overview ? wholeWindow | (1 << 9) : wholeWindow
        }
    }

    let image: CGImage
    let size: CGSize
    let cornerRadius: CGFloat?

    init(image: CGImage, size: CGSize, cornerRadius: CGFloat? = nil) {
        self.image = image
        self.size = size
        self.cornerRadius = cornerRadius
    }
}
