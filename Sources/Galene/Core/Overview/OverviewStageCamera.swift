// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

struct OverviewStageCamera: Equatable {
    struct Grip: Equatable {
        let progress: Double
        let transform: SpatialCameraTransform
        var steering: ClosedRange<CFTimeInterval>?
    }

    static let still = OverviewStageCamera(rest: .identity)
    private static let scaleTolerance: CGFloat = 0.0002
    private static let positionTolerance: CGFloat = 0.25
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

    func transform(at progress: Double, _ time: CFTimeInterval = .infinity) -> SpatialCameraTransform {
        guard let grip else { return Self.blend(rest, .identity, progress) }
        if let steering = grip.steering { return steered(from: grip, during: steering, at: progress, time) }
        if grip.progress >= 1 || (progress < grip.progress && grip.progress > 0) {
            return Self.blend(rest, grip.transform, progress / grip.progress)
        }
        return Self.blend(grip.transform, .identity, (progress - grip.progress) / (1 - grip.progress))
    }

    var isOnItsLine: Bool {
        guard let grip else { return true }
        let planned = Self.blend(rest, .identity, grip.progress)
        return abs(grip.transform.scale - planned.scale) < Self.scaleTolerance
            && abs(grip.transform.translation.x - planned.translation.x) < Self.positionTolerance
            && abs(grip.transform.translation.y - planned.translation.y) < Self.positionTolerance
    }

    private func steered(
        from grip: Grip,
        during time: ClosedRange<CFTimeInterval>,
        at progress: Double,
        _ now: CFTimeInterval
    ) -> SpatialCameraTransform {
        let planned = Self.blend(rest, .identity, progress)
        let start = Self.blend(rest, .identity, grip.progress)
        let passed = ((now - time.lowerBound) / max(time.upperBound - time.lowerBound, .ulpOfOne)).clamped(to: 0 ... 1)
        let remaining = CGFloat(1 - passed * passed * (3 - 2 * passed))
        return SpatialCameraTransform(
            scale: planned.scale + (grip.transform.scale - start.scale) * remaining,
            translation: CGPoint(
                x: planned.translation.x + (grip.transform.translation.x - start.translation.x) * remaining,
                y: planned.translation.y + (grip.transform.translation.y - start.translation.y) * remaining
            )
        )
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
