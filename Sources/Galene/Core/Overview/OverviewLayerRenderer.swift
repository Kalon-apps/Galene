// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

@MainActor
final class OverviewLayerRenderer {
    typealias Colors = OverviewRenderStyle.Colors
    typealias Metrics = OverviewRenderStyle.Metrics
    static let searchPlaceholder = "Type to search…"

    let root = CALayer()
    private let backdropGroup = CALayer()
    /// Holds the ground, the glass and the pictures. Only it fades: one after the other they would show each other.
    weak var surfaceLayer: CALayer?
    weak var groundLayer: CALayer?
    private(set) var presentationProgress: Double = 0
    var ribbonMasks: [WindowHandle: CALayer] = [:]
    private let backdrop = CALayer()
    private let completionLayer = CALayer()
    private(set) var activeTransition: OverviewNativeTransition?
    var reflowTransition: OverviewNativeTransition?
    private var reflowGeneration: UInt64 = 0
    var reflowArrivals: Set<WindowHandle> = []
    let camera = OverviewPinchCamera()
    let stage = CALayer()
    var stageCamera = OverviewStageCamera.still
    let content = CALayer()
    let pictures = CALayer()
    var pictureLayers: [WorkspaceDescriptor.ID: CALayer] = [:]
    var sharpWallpaper: CGImage?
    var holdsCover = false
    var isSettledOpen = false
    let workspaceChrome = CALayer()
    private let cards = CALayer()
    let overflowPills = CALayer()
    let dropTarget = CAShapeLayer()
    let selectionOutline = CAShapeLayer()
    var searchFieldLayout: SearchFieldLayout?
    let search = CALayer()
    let searchText = OverviewRenderer.textLayer(
        size: OverviewLayoutMetrics.searchFontSize,
        color: Colors.searchPlaceholder
    )
    let searchStatus = OverviewRenderer.textLayer(size: 12, color: Colors.searchCount, alignment: .right)
    let searchClear = CAShapeLayer()
    let caret = CALayer()
    private(set) var windowLayers: [WindowHandle: OverviewWindowLayer] = [:]
    var previewForHandle: ((WindowHandle) -> OverviewPreviewFrame?)?
    var wallpaperForDisplay: ((CGDirectDisplayID, Int) -> CGImage?)?
    private let displayId: CGDirectDisplayID
    var chromeLayout: OverviewLayout?
    var chromeSections: [WorkspaceDescriptor.ID: CALayer] = [:]
    var tabControlLayers: [WindowHandle: CALayer] = [:]
    var columnLayers: [WorkspaceDescriptor.ID: [Int: CALayer]] = [:]
    var ribbonLayers: [WorkspaceDescriptor.ID: (wallpaper: CALayer, shade: CALayer)] = [:]
    private var previewAnimationsEnabled = true
    var contentsScale: CGFloat = 1

    init(displayId: CGDirectDisplayID = CGMainDisplayID()) {
        self.displayId = displayId
        root.masksToBounds = true
        root.addSublayer(backdropGroup)
        backdropGroup.addSublayer(backdrop)
        root.addSublayer(completionLayer)
        root.addSublayer(camera.layer)
        camera.layer.addSublayer(stage)
        stage.anchorPoint = .zero
        stage.addSublayer(content)
        content.addSublayer(pictures)
        content.addSublayer(workspaceChrome)
        content.addSublayer(cards)
        content.addSublayer(overflowPills)
        content.addSublayer(dropTarget)
        content.addSublayer(selectionOutline)
        root.addSublayer(search)
        search.addSublayer(searchText)
        search.addSublayer(caret)
        search.addSublayer(searchStatus)
        search.addSublayer(searchClear)
        searchText.truncationMode = .start
        searchClear.backgroundColor = Colors.searchClearBackground
        searchClear.cornerRadius = 9
        searchClear.strokeColor = Colors.searchClearMark
        searchClear.lineWidth = 1.5
        searchClear.lineCap = .round
        let clearMark = CGMutablePath()
        clearMark.move(to: CGPoint(x: 6, y: 6))
        clearMark.addLine(to: CGPoint(x: 12, y: 12))
        clearMark.move(to: CGPoint(x: 12, y: 6))
        clearMark.addLine(to: CGPoint(x: 6, y: 12))
        searchClear.path = clearMark
        selectionOutline.fillColor = nil
        selectionOutline.lineWidth = 2
        search.backgroundColor = Colors.searchBarBackground
        search.borderColor = Colors.searchBarBorder
        search.borderWidth = Metrics.searchBarBorderWidth
        search.cornerRadius = Metrics.searchBarCornerRadius
        search.masksToBounds = true
        caret.cornerRadius = 1
        dropTarget.fillColor = Colors.dropTarget
        dropTarget.strokeColor = Colors.dropTarget
        dropTarget.lineWidth = Metrics.dropOutlineWidth
    }

    func updateLayout(
        _ layout: OverviewLayout,
        state: OverviewRenderState,
        caretAnimated: Bool,
        update: OverviewLayoutUpdate = .preserve,
        animationsEnabled: Bool = true
    ) {
        previewAnimationsEnabled = animationsEnabled
        if !animationsEnabled {
            for layers in windowLayers.values { layers.finishPreviewReveal() }
        }
        if update == .immediate || !animationsEnabled { cancelReflow() }
        let reflow = (update == .structural || update == .viewport) && animationsEnabled
            && state.progress == 1 && activeTransition == nil && !root.bounds.isEmpty
        var chromeMotion = reflow || reflowTransition != nil
            ? (tabMotionLayers + columnMotionLayers + ribbonMotionLayers).map { OverviewLayerMotion($0) } : []
        if reflow, update == .structural {
            reflowArrivals = Set(layout.workspaceSections.flatMap { section in
                section.windows.compactMap { window in
                    window.isDisplayed && windowLayers[window.handle]?.root.isHidden != false ? window.handle : nil
                }
            })
        }
        OverviewRenderer.withoutAnimation {
            reconcileWindows(layout)
            chromeMotion.append(contentsOf: rebuildWorkspaceChrome(layout))
            reconcilePictures(layout)
            updateSearch(layout, state: state, caretAnimated: caretAnimated)
            updateDropTarget(layout)
            updateSelectionOutline(layout, state: state)
        }
        if reflow {
            reflowGeneration &+= 1
            reflowTransition = OverviewNativeTransition(
                generation: reflowGeneration,
                startTime: CACurrentMediaTime(),
                from: 0,
                to: 1
            )
            updatePresentation(layout, state: state, replacing: true)
            reflowArrivals.removeAll(keepingCapacity: true)
        }
        if let reflowTransition {
            for motion in chromeMotion {
                motion.apply(reflowTransition, at: CACurrentMediaTime(), replacing: reflow)
            }
        }
    }

    func installAnimation(
        _ transition: OverviewNativeTransition,
        layout: OverviewLayout,
        state: OverviewRenderState,
        completion: OverviewAnimationCompletion
    ) {
        gripStage(for: layout, steering: transition)
        reflowTransition = nil
        reflowArrivals.removeAll(keepingCapacity: true)
        OverviewLayerMotion.remove(from: content)
        for mask in ribbonMasks.values { OverviewLayerMotion.remove(from: mask) }
        activeTransition = transition
        updatePresentation(layout, state: state, replacing: true)
        animateStage(transition, layout: layout, state: state)
        let animation = transition.makeAnimation(keyPath: "opacity")
        animation.beginTime = completionLayer.convertTime(transition.startTime, from: nil)
        animation.fromValue = 0
        animation.toValue = 1
        animation.delegate = completion
        completionLayer.add(animation, forKey: "overview.completion")
    }

    func cancelAnimation(in layout: OverviewLayout) {
        if let activeTransition {
            gripStage(for: layout)
            presentationProgress = activeTransition.value(at: CACurrentMediaTime())
            if activeTransition.target == 0, presentationProgress == 0, !holdsCover { hideSurface() }
        }
        activeTransition = nil
        reflowTransition = nil
        reflowArrivals.removeAll(keepingCapacity: true)
        completionLayer.removeAnimation(forKey: "overview.completion")
        releaseStage()
        OverviewLayerMotion.remove(from: content)
        for layers in windowLayers.values { layers.cancelAnimation() }
        for mask in ribbonMasks.values { OverviewLayerMotion.remove(from: mask) }
        for control in tabMotionLayers { OverviewLayerMotion.remove(from: control) }
        for layer in columnMotionLayers + ribbonMotionLayers { OverviewLayerMotion.remove(from: layer) }
    }

    func windowHit(at point: CGPoint, layout: OverviewLayout) -> OverviewLayout.WindowHit? {
        let local = contentPoint(at: point)
        for section in layout.workspaceSections.reversed() {
            for window in section.windowsFromBack.reversed() where window.matchesSearch && window.isDisplayed {
                let clip = section.clipFrame(for: window)
                if !clip.isEmpty, !clip.contains(local) { continue }
                if let close = windowLayers[window.handle]?.hit(at: local) {
                    return OverviewLayout.WindowHit(window: window, isCloseButton: close)
                }
            }
        }
        return nil
    }

    func updatePresentation(_ layout: OverviewLayout, state: OverviewRenderState, replacing: Bool = false) {
        let time = CACurrentMediaTime()
        if !replacing, reflowTransition != nil, !isReflowing { reflowTransition = nil }
        presentationProgress = state.progress
        let motion = activeTransition != nil
            ? ribbonMotionLayers.map { OverviewLayerMotion($0) }
            : (reflowTransition == nil ? [] : [OverviewLayerMotion(content)])
        let steers = !replacing && hasNewAim(layout, state: state)
        if steers { gripStage(for: layout, steering: activeTransition) }
        aimStage(at: layout, state: state)
        let visible = visibleContentRect(for: layout, state: state)
        OverviewRenderer.withoutAnimation {
            root.frame = state.bounds
            backdropGroup.frame = root.bounds
            backdrop.frame = root.bounds
            backdrop.backgroundColor = state.palette.backdrop
            groundLayer?.backgroundColor = state.palette.backdrop.copy(alpha: 1)
            content.frame = root.bounds.offsetBy(dx: 0, dy: -layout.scrollOffset)
            presentStage(layout, state: state)
            if steers, let activeTransition { moveStage(activeTransition) }
            if state.progress < 1 { caret.removeAnimation(forKey: "blink") }
            for section in layout.workspaceSections {
                chromeSections[section.workspaceId]?.isHidden = activeTransition == nil && !OverviewRenderGeometry
                    .shouldRender(
                        frame: OverviewRenderGeometry.sectionCullingFrame(section),
                        visibleContentRect: visible
                    )
                updateWindowPresentation(
                    section,
                    state: state,
                    visible: visible,
                    pass: (replacing, time)
                )
            }
            if let transition = activeTransition ?? reflowTransition {
                for snapshot in motion { snapshot.apply(transition, at: time, replacing: replacing) }
            }
        }
    }

    func updateHover(from previous: WindowHandle?, layout: OverviewLayout, state: OverviewRenderState) {
        OverviewRenderer.withoutAnimation {
            let handles: InlineArray<2, WindowHandle?> = [previous, state.hoveredWindowHandle]
            for index in handles.indices {
                guard let handle = handles[index], let window = layout.window(for: handle) else { continue }
                windowLayers[handle]?.updateEmphasis(window, state: state)
            }
        }
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, for handle: WindowHandle, animated: Bool = true) {
        guard let layers = windowLayers[handle] else { return }
        defer { if frame != nil, isSettledOpen { layers.updateStill(nil) } }
        layers.updatePreview(frame, animated: animated && previewAnimationsEnabled && !layers.root.isHidden)
    }

    func clearPreviews() {
        caret.removeAnimation(forKey: "blink")
        for layers in windowLayers.values {
            layers.updatePreview(nil)
            layers.updateStill(nil)
        }
    }

    func updateContentsScale(_ scale: CGFloat) {
        guard scale != contentsScale else { return }
        contentsScale = scale
        OverviewRenderer.withoutAnimation { updateScale(in: root) }
    }

    private func updateScale(in layer: CALayer) {
        layer.contentsScale = contentsScale
        for sublayer in layer.sublayers ?? [] { updateScale(in: sublayer) }
    }

    private func reconcileWindows(_ layout: OverviewLayout) {
        let handles = Set(layout.workspaceSections.flatMap { $0.windows.map(\.handle) })
        for handle in windowLayers.keys where !handles.contains(handle) {
            if let removed = windowLayers.removeValue(forKey: handle) {
                removed.updatePreview(nil)
                removed.root.removeFromSuperlayer()
                ribbonMasks.removeValue(forKey: handle)
            }
        }
        var order: [CALayer] = []
        order.reserveCapacity(handles.count)
        for section in layout.workspaceSections {
            for window in section.windowsFromBack {
                let layers: OverviewWindowLayer
                if let existing = windowLayers[window.handle] {
                    layers = existing
                } else {
                    layers = OverviewWindowLayer()
                    windowLayers[window.handle] = layers
                    let mask = CALayer()
                    mask.backgroundColor = CGColor(gray: 1, alpha: 1)
                    ribbonMasks[window.handle] = mask
                    cards.addSublayer(layers.root)
                    layers.updatePreview(previewForHandle?(window.handle))
                }
                layers.updateContent(window, contentsScale: contentsScale)
                order.append(layers.root)
            }
        }
        if cards.sublayers?.elementsEqual(order, by: ===) != true { cards.sublayers = order }
    }
}
