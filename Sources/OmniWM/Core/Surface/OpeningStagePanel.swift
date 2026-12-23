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

    func remove(fade: TimeInterval, over places: [CGRect]) {
        guard fade > 0 else { return takeAway() }
        layers.fade(over: places, fade) { self.takeAway() }
    }

    private func takeAway() {
        guard isVisible else { return }
        registry.unregister(self)
        orderOut(nil)
        close()
        layers.clear()
    }
}
