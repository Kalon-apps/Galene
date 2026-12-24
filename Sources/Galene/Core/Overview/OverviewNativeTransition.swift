// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

struct OverviewNativeTransition {
    static let response = 0.25
    static let closedProgress = 0.001
    static let closeRevealDuration: CFTimeInterval = 0.03
    private static let fadeSamples = 24
    private static let movementSampleTime: CFTimeInterval = 1.0 / 240
    static let settleTimeResolution: CFTimeInterval = 0.001
    private static let rubberBandCoefficient = 0.55
    private static let rubberBandDimension = 0.30
    private static let flickVelocity = 0.5
    private static let inertia = 0.15
    private static let responseCompression = 0.25

    let generation: UInt64
    let startTime: CFTimeInterval
    let from: Double
    let target: Double
    let initialVelocity: Double
    let response: Double
    let duration: CFTimeInterval
    private let spring: CriticalSpring

    var lastFullPicture: CFTimeInterval {
        startTime + duration - (target == 0 ? Self.closeRevealDuration : 0)
    }

    private var normalizedVelocity: Double {
        target == from ? 0 : initialVelocity / (target - from)
    }

    init(
        generation: UInt64,
        startTime: CFTimeInterval,
        from: Double,
        to: Double,
        initialVelocity: Double = 0,
        response: Double = Self.response
    ) {
        self.generation = generation
        self.startTime = startTime
        self.from = from
        target = to
        self.initialVelocity = initialVelocity
        self.response = response
        let frequency = 2 * .pi / response
        spring = CriticalSpring(displacement: from - to, initialVelocity: initialVelocity, frequency: frequency)
        let normalizedVelocity = to == from ? 0 : initialVelocity / (to - from)
        let settlingDuration = to == from
            ? 0
            : Self.makeSpring(initialVelocity: normalizedVelocity, frequency: frequency).settlingDuration
        duration = to == 0
            ? spring.settleTime(within: Self.closedProgress, latest: settlingDuration)
            : settlingDuration
    }

    func value(at time: CFTimeInterval) -> Double {
        let elapsed = max(0, time - startTime)
        guard elapsed < duration else { return target }
        return target + spring.offset(at: elapsed)
    }

    func velocity(at time: CFTimeInterval) -> Double {
        let elapsed = max(0, time - startTime)
        guard elapsed < duration else { return 0 }
        return spring.velocity(at: elapsed)
    }

    func makeAnimation(keyPath: String) -> CASpringAnimation {
        let animation = Self.makeSpring(initialVelocity: normalizedVelocity, frequency: spring.frequency)
        animation.keyPath = keyPath
        animation.beginTime = startTime
        animation.duration = duration
        return animation
    }

    func makeSampledMovement(
        from start: CFTimeInterval,
        _ transform: (Double, CFTimeInterval) -> NSValue
    ) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "transform")
        let remaining = max(startTime + duration - start, Self.settleTimeResolution)
        let samples = max(1, Int((remaining / Self.movementSampleTime).rounded(.up)))
        animation.values = (0 ... samples).map {
            let time = start + remaining * Double($0) / Double(samples)
            return $0 == samples ? transform(target, .infinity) : transform(value(at: time), time)
        }
        animation.beginTime = start
        animation.duration = remaining
        return animation
    }

    func makeLabelFade(_ style: OverviewAnimationStyle) -> CAKeyframeAnimation {
        makeFade { _, progress in style.labelOpacity(at: progress) }
    }

    func makeSurfaceFade(_ style: OverviewAnimationStyle, revealsScreen: Bool = true) -> CAKeyframeAnimation {
        makeFade { elapsed, progress in
            let revealed = target == 0 && style == .zoom && revealsScreen
                ? ((duration - elapsed) / Self.closeRevealDuration).clamped(to: 0 ... 1)
                : 1
            return style.surfaceOpacity(at: progress) * revealed
        }
    }

    private func makeFade(_ opacity: (CFTimeInterval, Double) -> Double) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        let reveal = 1 - Self.closeRevealDuration / max(duration, Self.closeRevealDuration)
        let fractions = ((0 ... Self.fadeSamples).map { Double($0) / Double(Self.fadeSamples) } + [reveal]).sorted()
        animation.values = fractions.map {
            opacity($0 * duration, $0 == 1 ? target : value(at: startTime + $0 * duration))
        }
        animation.keyTimes = fractions.map { NSNumber(value: $0) }
        animation.beginTime = startTime
        animation.duration = duration
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        return animation
    }

    static func rubberBand(_ raw: Double) -> Double {
        if raw < 0 { return -resist(-raw) }
        if raw > 1 { return 1 + resist(raw - 1) }
        return raw
    }

    static func rubberBandInverse(_ progress: Double) -> Double {
        if progress < 0 { return -unresist(-progress) }
        if progress > 1 { return 1 + unresist(progress - 1) }
        return progress
    }

    static func releaseTarget(progress: Double, velocity: Double) -> Double {
        if progress > 1 { return 1 }
        if progress < 0 { return 0 }
        if velocity >= flickVelocity { return 1 }
        if velocity <= -flickVelocity { return 0 }
        return progress + velocity * inertia >= 0.5 ? 1 : 0
    }

    static func compressedResponse(forReleaseVelocity velocity: Double) -> Double {
        response * (1 - responseCompression * tanh(abs(velocity) / flickVelocity))
    }

    private static func resist(_ excess: Double) -> Double {
        excess * rubberBandDimension * rubberBandCoefficient
            / (rubberBandDimension + rubberBandCoefficient * excess)
    }

    private static func unresist(_ stretch: Double) -> Double {
        let bounded = min(stretch, rubberBandDimension - 1e-9)
        return bounded * rubberBandDimension / (rubberBandCoefficient * (rubberBandDimension - bounded))
    }

    private struct CriticalSpring {
        let displacement: Double
        let initialVelocity: Double
        let frequency: Double

        private var coefficient: Double {
            frequency * displacement + initialVelocity
        }

        func offset(at elapsed: CFTimeInterval) -> Double {
            exp(-frequency * elapsed) * (displacement + coefficient * elapsed)
        }

        func velocity(at elapsed: CFTimeInterval) -> Double {
            exp(-frequency * elapsed) * (initialVelocity - frequency * coefficient * elapsed)
        }

        func settleTime(within offsetLimit: Double, latest: CFTimeInterval) -> CFTimeInterval {
            var time = latest
            while time > 0, abs(offset(at: time)) <= offsetLimit {
                time -= OverviewNativeTransition.settleTimeResolution
            }
            return time <= 0 ? 0 : min(latest, time + OverviewNativeTransition.settleTimeResolution)
        }
    }

    private static func makeSpring(initialVelocity: Double, frequency: Double) -> CASpringAnimation {
        let animation = CASpringAnimation()
        animation.mass = 1
        animation.stiffness = frequency * frequency
        animation.damping = 2 * frequency
        animation.initialVelocity = initialVelocity
        return animation
    }
}
