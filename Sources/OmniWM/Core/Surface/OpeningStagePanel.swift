// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import QuartzCore

/// The cover on the screen: one window over the normal ones, below bars and menus, that lets every click through.
@MainActor
final class OpeningStagePanel: NSPanel, OpeningStageSurface {
    private let layers: OpeningStageLayers
    private let registry: OwnedWindowRegistry

    init(
        scene: OpeningStage.Scene, pictures: OpeningStage.Pictures, scale: CGFloat, registry: OwnedWindowRegistry
    ) {
        self.registry = registry
        layers = OpeningStageLayers(scene: scene, pictures: pictures, scale: scale)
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

        let view = NSView(frame: layers.root.frame)
        view.wantsLayer = true
        view.layer = layers.root
        contentView = view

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

    func add(_ token: WindowToken, _ picture: CGImage?, at frame: CGRect, appears: Bool) {
        layers.add(token, picture, at: frame, appears: appears)
        CATransaction.flush()
    }

    func glide(
        _ moves: [WindowToken: OpeningStage.Move], leaving: Set<WindowToken>, places: [CGRect], duration: TimeInterval,
        completion: @escaping @MainActor () -> Void
    ) {
        layers.glide(moves, leaving: leaving, places: places, duration: duration, completion: completion)
    }

    func redraw(_ token: WindowToken, as picture: CGImage) {
        layers.redraw(token, as: picture)
    }

    func remove(fade: TimeInterval) {
        guard fade > 0 else { return takeAway() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { self.takeAway() } }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = Float(1)
        animation.toValue = Float(0)
        animation.duration = fade
        layers.root.opacity = 0
        layers.root.add(animation, forKey: "opacity")
        CATransaction.commit()
    }

    private func takeAway() {
        guard isVisible else { return }
        registry.unregister(self)
        orderOut(nil)
        close()
        layers.clear()
    }
}
