// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct OverviewStageCamera: Equatable {
    struct Grip: Equatable {
        let progress: Double
        let transform: SpatialCameraTransform
    }

    static let still = OverviewStageCamera(rest: .identity)
    static let labelStartProgress = 0.75

    let rest: SpatialCameraTransform
    var grip: Grip?

    init(rest: SpatialCameraTransform) {
        self.rest = rest
    }

    init?(landing: CGRect, screen: CGRect) {
        guard landing.size.hasFinitePositiveDimensions(), screen.size.hasFinitePositiveDimensions() else { return nil }
        let scale = screen.width / landing.width
        rest = SpatialCameraTransform(
            scale: scale,
            translation: CGPoint(x: screen.minX - landing.minX * scale, y: screen.minY - landing.minY * scale)
        )
    }

    func transform(at progress: Double) -> SpatialCameraTransform {
        guard let grip else { return Self.blend(rest, .identity, progress) }
        if grip.progress >= 1 || (progress < grip.progress && grip.progress > 0) {
            return Self.blend(rest, grip.transform, progress / grip.progress)
        }
        return Self.blend(grip.transform, .identity, (progress - grip.progress) / (1 - grip.progress))
    }

    func course(
        from progress: Double,
        to target: Double
    ) -> (start: SpatialCameraTransform, end: SpatialCameraTransform) {
        let end = target > 0 ? .identity : rest
        guard let grip, grip.progress != target else { return (transform(at: progress), end) }
        let fraction = (progress - grip.progress) / (target - grip.progress)
        return (Self.blend(grip.transform, end, fraction), end)
    }

    static func labelOpacity(at progress: Double) -> Double {
        ((progress - labelStartProgress) / (1 - labelStartProgress)).clamped(to: 0 ... 1)
    }

    private static func blend(
        _ from: SpatialCameraTransform,
        _ to: SpatialCameraTransform,
        _ fraction: Double
    ) -> SpatialCameraTransform {
        let fraction = CGFloat(fraction)
        return SpatialCameraTransform(
            scale: from.scale + (to.scale - from.scale) * fraction,
            translation: CGPoint(
                x: from.translation.x + (to.translation.x - from.translation.x) * fraction,
                y: from.translation.y + (to.translation.y - from.translation.y) * fraction
            )
        )
    }
}

extension SpatialCameraTransform {
    func unproject(rect: CGRect) -> CGRect {
        rect.applying(affineTransform.inverted())
    }

    func movingContent(by offset: CGPoint) -> SpatialCameraTransform {
        SpatialCameraTransform(
            scale: scale,
            translation: CGPoint(x: translation.x + offset.x * scale, y: translation.y + offset.y * scale)
        )
    }
}
