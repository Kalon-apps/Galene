// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import QuartzCore

/// The cover on the screen: one window over the normal ones, below bars and menus, that lets every click through.
@MainActor
final class OpeningStagePanel: NSPanel, OpeningStageSurface {
    private let root = CALayer()
    private var tiles: [WindowToken: CALayer] = [:]
    private let registry: OwnedWindowRegistry

    init(
        scene: OpeningStage.Scene, pictures: OpeningStage.Pictures, scale: CGFloat, registry: OwnedWindowRegistry
    ) {
        self.registry = registry
        super.init(
            contentRect: scene.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
        ignoresMouseEvents = true
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        animationBehavior = .none

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = CGRect(origin: .zero, size: scene.frame.size)
        root.masksToBounds = true
        let view = NSView(frame: root.frame)
        view.wantsLayer = true
        view.layer = root
        contentView = view
        root.addSublayer(layer(pictures.backdrop, frame: root.frame, scale: scale, gravity: .resizeAspectFill))
        for tile in scene.tiles {
            guard let picture = pictures.tiles[tile.token] else { continue }
            let layer = layer(picture, frame: local(tile.frame), scale: scale, gravity: .resize)
            tiles[tile.token] = layer
            root.addSublayer(layer)
        }
        CATransaction.commit()

        registry.register(
            self, surfaceId: "opening-stage-\(scene.displayId)",
            policy: SurfacePolicy(
                kind: .openingStage, hitTestPolicy: .passthrough, capturePolicy: .excluded,
                suppressesManagedFocusRecovery: false
            )
        )
        orderFrontRegardless()
        // On the screen before the first real window is told to move.
        CATransaction.flush()
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect {
        frameRect
    }

    func glide(
        _ moves: [WindowToken: OpeningStage.Move], arrivals: [WindowToken: OpeningStage.Arrival], leaving: Set<WindowToken>,
        duration: TimeInterval, completion: @escaping @MainActor () -> Void
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated(completion) }
        let small = CATransform3DMakeScale(OpeningStage.startScale, OpeningStage.startScale, 1)
        for (token, move) in moves {
            guard let layer = tiles[token] else { continue }
            glide(layer, to: move.to, duration)
        }
        for token in leaving {
            guard let layer = tiles[token] else { continue }
            animate(layer, "transform", to: small, spring: duration)
            animate(layer, "opacity", to: Float(0), spring: duration)
        }
        for (token, arrival) in arrivals {
            let start = arrival.from.map { $0.intersects(frame) } == true ? arrival.from : nil
            let layer = CALayer()
            layer.frame = local(start ?? arrival.to)
            layer.contentsGravity = .resize
            layer.contents = arrival.picture
            root.addSublayer(layer)
            tiles[token] = layer
            if start != nil {
                glide(layer, to: arrival.to, duration)
            } else {
                animate(layer, "transform", from: small, to: CATransform3DIdentity, spring: duration)
                animate(layer, "opacity", from: Float(0), to: Float(1), spring: duration)
            }
        }
        CATransaction.commit()
    }

    func redraw(_ token: WindowToken, as picture: CGImage) {
        guard let layer = tiles[token] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setAnimationDuration(OpeningStage.fade)
        animate(layer, "contents", to: picture)
        CATransaction.commit()
    }

    func remove(fade: TimeInterval) {
        guard fade > 0 else { return takeAway() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setAnimationDuration(fade)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { self.takeAway() } }
        animate(root, "opacity", to: Float(0))
        CATransaction.commit()
    }

    private func takeAway() {
        guard isVisible else { return }
        registry.unregister(self)
        orderOut(nil)
        close()
        root.sublayers = nil
        tiles.removeAll()
    }

    private func local(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
    }

    private func layer(_ image: CGImage, frame: CGRect, scale: CGFloat, gravity: CALayerContentsGravity) -> CALayer {
        let layer = CALayer()
        layer.frame = frame
        layer.contentsScale = scale
        layer.contentsGravity = gravity
        layer.contents = image
        return layer
    }

    private func glide(_ layer: CALayer, to frame: CGRect, _ duration: TimeInterval) {
        let place = local(frame)
        animate(layer, "position", to: CGPoint(x: place.midX, y: place.midY), spring: duration)
        animate(layer, "bounds", to: CGRect(origin: .zero, size: place.size), spring: duration)
    }

    /// Starts from what is on the screen, so a glide can be overtaken by the next one.
    private func animate(
        _ layer: CALayer, _ key: String, from: Any? = nil, to: Any, spring duration: TimeInterval? = nil
    ) {
        let animation: CABasicAnimation
        if let duration {
            let spring = CASpringAnimation(keyPath: key), speed = OpeningStage.springSpeed * OpeningStage.glide / duration
            spring.stiffness = speed * speed
            spring.damping = 2 * speed // As much as it takes not to swing.
            spring.duration = duration
            animation = spring
        } else {
            animation = CABasicAnimation(keyPath: key)
        }
        animation.fromValue = from ?? (layer.presentation() ?? layer).value(forKeyPath: key)
        animation.toValue = to
        layer.setValue(to, forKeyPath: key)
        layer.add(animation, forKey: key)
    }
}
