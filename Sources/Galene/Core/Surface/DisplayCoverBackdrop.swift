// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

struct DesiredDisplayCoverBackdrop: Equatable {
    let monitorId: Monitor.ID
    let windowId: Int
    let frame: CGRect
}

@MainActor
final class DisplayCoverBackdropManager {
    private var panels: [Monitor.ID: DisplayCoverBackdropPanel] = [:]
    private var applied: [Monitor.ID: DesiredDisplayCoverBackdrop] = [:]

    isolated deinit {
        removeAll()
    }

    func apply(_ backdrops: [DesiredDisplayCoverBackdrop], forceOrdering: Bool) {
        for monitorId in panels.keys where !backdrops.contains(where: { $0.monitorId == monitorId }) {
            panels.removeValue(forKey: monitorId)?.destroy()
            applied[monitorId] = nil
        }
        for backdrop in backdrops where forceOrdering || applied[backdrop.monitorId] != backdrop {
            let panel = panels[backdrop.monitorId] ?? DisplayCoverBackdropPanel(monitorId: backdrop.monitorId)
            panels[backdrop.monitorId] = panel
            applied[backdrop.monitorId] = backdrop
            panel.show(backdrop)
        }
    }

    func removeAll() {
        for panel in panels.values {
            panel.destroy()
        }
        panels.removeAll()
        applied.removeAll()
    }
}

@MainActor
final class DisplayCoverBackdropPanel: NSPanel {
    private let surfaceId: String

    init(monitorId: Monitor.ID) {
        surfaceId = "display-cover-backdrop-\(monitorId.displayId)"
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = true
        backgroundColor = .black
        level = .normal
        ignoresMouseEvents = true
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        isReleasedWhenClosed = false
        animationBehavior = .none
        SurfaceCoordinator.shared.register(
            window: self, id: surfaceId,
            policy: SurfacePolicy(
                kind: .displayCoverBackdrop, hitTestPolicy: .passthrough,
                capturePolicy: .excluded, suppressesManagedFocusRecovery: false
            )
        )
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

    func show(_ backdrop: DesiredDisplayCoverBackdrop) {
        guard let target = UInt32(exactly: backdrop.windowId) else { return }
        if frame != backdrop.frame { setFrame(backdrop.frame, display: true) }
        if !isVisible { order(.below, relativeTo: backdrop.windowId) }
        SkyLight.shared.orderWindow(UInt32(windowNumber), relativeTo: target, order: .below)
        order(.below, directlyRelativeTo: target)
    }

    func destroy() {
        SurfaceCoordinator.shared.unregister(id: surfaceId)
        orderOut(nil)
        close()
    }
}
