// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

extension OverviewLayerRenderer {
    var ribbonMotionLayers: [CALayer] {
        ribbonLayers.values.flatMap { [$0.wallpaper, $0.shade] }
    }

    var columnMotionLayers: [CALayer] {
        columnLayers.values.flatMap { $0.values.flatMap { [$0] + ($0.sublayers ?? []) } }
    }

    var tabMotionLayers: [CALayer] {
        var layers: [CALayer] = []
        for control in tabControlLayers.values {
            layers.append(control)
            if let children = control.sublayers { layers.append(contentsOf: children) }
            if let mask = control.mask { layers.append(mask) }
        }
        return layers
    }

    var isReflowing: Bool {
        reflowTransition != nil && (
            content.animation(forKey: "overview.position") != nil
                || windowLayers.values.contains(where: \.isAnimating)
                || tabControlLayers.values.contains(where: {
                    $0.animation(forKey: "overview.position") != nil || $0.animation(forKey: "overview.bounds") != nil
                })
                || ribbonLayers.values.contains(where: {
                    $0.wallpaper.animation(forKey: "overview.position") != nil
                        || $0.wallpaper.animation(forKey: "overview.bounds") != nil
                })
        )
    }

    func cancelReflow() {
        guard reflowTransition != nil else { return }
        reflowTransition = nil
        reflowArrivals.removeAll(keepingCapacity: true)
        OverviewLayerMotion.remove(from: content)
        for layers in windowLayers.values { layers.cancelAnimation() }
        for mask in ribbonMasks.values { OverviewLayerMotion.remove(from: mask) }
        for control in tabMotionLayers { OverviewLayerMotion.remove(from: control) }
        for layer in columnMotionLayers + ribbonMotionLayers { OverviewLayerMotion.remove(from: layer) }
    }

    func freezingReflow(in layout: OverviewLayout) -> OverviewLayout {
        guard isReflowing else { return layout }
        var frozen = layout
        frozen.scrollOffset = -OverviewLayerMotion.displayedFrame(of: content).minY
        OverviewRenderer.withoutAnimation {
            for control in tabMotionLayers + columnMotionLayers + ribbonMotionLayers {
                control.frame = OverviewLayerMotion.displayedFrame(of: control)
                OverviewLayerMotion.remove(from: control)
            }
        }
        chromeLayout = nil
        frozen.replaceWorkspaceSections(layout.workspaceSections.map { section in
            var section = section
            for index in section.windows.indices {
                if let layers = windowLayers[section.windows[index].handle] {
                    section.windows[index].overviewFrame = layers.displayedFrame
                }
            }
            return section
        })
        for section in frozen.workspaceSections {
            frozen.niriColumnsByWorkspace[section.workspaceId] = frozen.niriColumnsByWorkspace[section.workspaceId]?
                .map {
                    var column = $0
                    if let layer = columnLayers[section.workspaceId]?[column.columnIndex] {
                        column.frame = layer.frame.offsetBy(dx: section.ribbonFrame.minX, dy: section.ribbonFrame.minY)
                    }
                    return column
                }
        }
        return frozen
    }

    func tabControl(at point: CGPoint, layout: OverviewLayout) -> OverviewTabControl? {
        let local = contentPoint(at: point)
        for section in layout.workspaceSections.reversed() {
            guard section.ribbonFrame.contains(local) else { continue }
            for control in layout.tabControls(for: section) {
                guard let layers = windowLayers[control.handle], !layers.root.isHidden,
                      let controlLayer = tabControlLayers[control.handle] else { continue }
                let frame = OverviewLayerMotion.displayedFrame(of: controlLayer).offsetBy(
                    dx: layers.displayedFrame.minX,
                    dy: layers.displayedFrame.minY
                )
                guard frame.contains(local) else { continue }
                if let mask = controlLayer.mask,
                   !OverviewLayerMotion.displayedFrame(of: mask)
                       .offsetBy(dx: frame.minX, dy: frame.minY).contains(local)
                {
                    continue
                }
                return OverviewTabControl(
                    handle: control.handle,
                    previousHandle: control.previousHandle,
                    nextHandle: control.nextHandle,
                    frame: viewFrame(ofContent: frame),
                    positionLabel: control.positionLabel,
                    style: control.style
                )
            }
        }
        return nil
    }

    func layoutPoint(at point: CGPoint, layout: OverviewLayout) -> CGPoint {
        let local = contentPoint(at: point)
        return CGPoint(x: local.x, y: local.y - layout.scrollOffset)
    }

    func updateWindowPresentation(
        _ section: OverviewWorkspaceSection,
        state: OverviewRenderState,
        visible: CGRect,
        pass: (replacing: Bool, time: CFTimeInterval)
    ) {
        for window in section.windows {
            let frame = window.overviewFrame
            guard let layers = windowLayers[window.handle] else { continue }
            let transition = activeTransition ?? reflowTransition
            if reflowArrivals.contains(window.handle) {
                layers.updateGeometry(window, frame: frame, state: state)
                layers.root.opacity = 0
            }
            layers.root.isHidden = !window.isDisplayed || !OverviewRenderGeometry.shouldRender(
                frame: transition == nil ? frame : layers.displayedFrame.union(frame),
                visibleContentRect: visible
            ) || (transition == nil && !section.containsInRibbon(window.overviewFrame))
            let maskMotion = updateRibbonMask(
                for: window,
                layers: layers,
                clip: section.clipFrame(for: window),
                frame: frame,
                replacing: pass.replacing
            )
            layers.updateGeometry(
                window,
                frame: frame,
                state: state,
                transition: transition,
                replacing: pass.replacing,
                time: pass.time
            )
            if let transition {
                maskMotion?.apply(transition, at: pass.time, replacing: pass.replacing)
            }
        }
    }

    private func updateRibbonMask(
        for window: OverviewWindowItem,
        layers: OverviewWindowLayer,
        clip: CGRect,
        frame: CGRect,
        replacing: Bool
    ) -> OverviewLayerMotion? {
        guard let mask = ribbonMasks[window.handle], !clip.isEmpty else {
            layers.root.mask = nil
            return nil
        }
        let isMoving = activeTransition != nil || reflowTransition != nil
        if replacing, isMoving {
            OverviewLayerMotion.remove(from: mask)
            mask.frame = clip.offsetBy(dx: -layers.displayedFrame.minX, dy: -layers.displayedFrame.minY)
        }
        let motion = isMoving ? OverviewLayerMotion(mask) : nil
        mask.frame = clip.offsetBy(dx: -frame.minX, dy: -frame.minY)
        layers.root.mask = mask
        return motion
    }
}
