// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

extension OverviewLayerRenderer {
    static let stageKey = "overview.stage"
    static let fadeKey = "overview.fade"
    static let cornerKey = "overview.corner"

    var labelLayers: [CALayer] {
        [workspaceChrome, overflowPills, dropTarget, selectionOutline, search]
            + tabControlLayers.values + windowLayers.values.flatMap(\.labelLayers)
    }

    private var surfaceLayers: [CALayer] {
        [groundLayer, glassLayer, root].compactMap(\.self)
    }

    var displayedStage: SpatialCameraTransform {
        stageCamera.transform(at: displayedProgress, CACurrentMediaTime())
    }

    var displayedProgress: Double {
        activeTransition?.value(at: CACurrentMediaTime()) ?? presentationProgress
    }

    func contentPoint(at point: CGPoint) -> CGPoint {
        let local = displayedStage.unproject(point: point)
        let displayed = OverviewLayerMotion.displayedFrame(of: content)
        return CGPoint(x: local.x - displayed.minX, y: local.y - displayed.minY)
    }

    func viewFrame(ofContent frame: CGRect) -> CGRect {
        let displayed = OverviewLayerMotion.displayedFrame(of: content)
        return displayedStage.project(rect: frame.offsetBy(dx: displayed.minX, dy: displayed.minY))
    }

    func gripStage(for layout: OverviewLayout, steering transition: OverviewNativeTransition? = nil) {
        let shown = OverviewLayerMotion.displayedFrame(of: content).origin
        let start = max(CACurrentMediaTime(), transition?.startTime ?? 0)
        let grip = OverviewStageCamera.Grip(
            progress: displayedProgress,
            transform: displayedStage.movingContent(by: CGPoint(x: shown.x, y: shown.y + layout.scrollOffset)),
            steering: transition.map { start ... max(start, $0.lastFullPicture) }
        )
        stageCamera.grip = grip
    }

    func hasNewAim(_ layout: OverviewLayout, state: OverviewRenderState) -> Bool {
        guard let activeTransition, displayedProgress != activeTransition.target else { return false }
        return content.frame.minY != root.bounds.minY - layout.scrollOffset
            || stageCamera.rest != camera(for: layout, state: state).rest
    }

    private func camera(for layout: OverviewLayout, state: OverviewRenderState) -> OverviewStageCamera {
        let landing = state.animation == .zoom ? layout.anchorSection?.visibleFrame : nil
        return landing.flatMap {
            OverviewStageCamera(landing: $0.offsetBy(dx: 0, dy: -layout.scrollOffset), screen: state.bounds)
        } ?? .still
    }

    func aimStage(at layout: OverviewLayout, state: OverviewRenderState) {
        let grip = activeTransition == nil && (state.progress == 0 || state.progress == 1) ? nil : stageCamera.grip
        stageCamera = camera(for: layout, state: state)
        stageCamera.grip = stageCamera.rest == .identity ? nil : grip
    }

    func presentStage(_ layout: OverviewLayout, state: OverviewRenderState) {
        stage.transform = stageCamera.transform(at: state.progress).caTransform3D
        for layer in surfaceLayers { layer.opacity = Float(state.surfaceOpacity) }
        for layer in labelLayers { layer.opacity = Float(state.labelOpacity) }
        for (workspaceId, picture) in pictureLayers {
            picture.cornerRadius = pictureCornerRadius(of: workspaceId, layout: layout, progress: state.progress)
        }
    }

    func moveStage(_ transition: OverviewNativeTransition) {
        let transform = { [stageCamera] (progress: Double, time: CFTimeInterval) in
            NSValue(caTransform3D: stageCamera.transform(at: progress, time).caTransform3D)
        }
        guard stageCamera.isOnItsLine else {
            let movement = transition.makeSampledMovement(from: CACurrentMediaTime(), transform)
            add(movement, forKey: Self.stageKey, to: stage)
            return
        }
        let movement = transition.makeAnimation(keyPath: "transform")
        movement.fromValue = transform(transition.from, .infinity)
        movement.toValue = transform(transition.target, .infinity)
        add(movement, forKey: Self.stageKey, to: stage)
    }

    func animateStage(_ transition: OverviewNativeTransition, layout: OverviewLayout, state: OverviewRenderState) {
        moveStage(transition)
        for layer in labelLayers { add(transition.makeLabelFade(state.animation), forKey: Self.fadeKey, to: layer) }
        for layer in surfaceLayers {
            let fade = transition.makeSurfaceFade(state.animation, revealsScreen: !holdsCover)
            add(fade, forKey: Self.fadeKey, to: layer)
        }
        guard state.animation == .zoom, let workspaceId = layout.anchorWorkspaceId,
              let picture = pictureLayers[workspaceId] else { return }
        let corner = transition.makeAnimation(keyPath: "cornerRadius")
        corner.fromValue = pictureCornerRadius(of: workspaceId, layout: layout, progress: transition.from)
        corner.toValue = pictureCornerRadius(of: workspaceId, layout: layout, progress: transition.target)
        add(corner, forKey: Self.cornerKey, to: picture)
    }

    func revealScreen() {
        for layer in surfaceLayers {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = OverviewNativeTransition.closeRevealDuration
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: Self.fadeKey)
        }
    }

    func hideSurface() {
        OverviewRenderer.withoutAnimation {
            for layer in surfaceLayers { layer.opacity = 0 }
        }
    }

    func releaseStage() {
        stage.removeAnimation(forKey: Self.stageKey)
        for layer in labelLayers + surfaceLayers { layer.removeAnimation(forKey: Self.fadeKey) }
        for picture in pictureLayers.values { picture.removeAnimation(forKey: Self.cornerKey) }
    }

    func visibleContentRect(for layout: OverviewLayout, state: OverviewRenderState) -> CGRect {
        let progresses = activeTransition == nil ? [state.progress] : [0, 1]
        let visible = progresses.reduce(CGRect.null) {
            $0.union(stageCamera.transform(at: $1).unproject(rect: state.bounds))
        }.offsetBy(dx: 0, dy: layout.scrollOffset)
        guard reflowTransition != nil else { return visible }
        let displayed = OverviewLayerMotion.displayedFrame(of: content)
        return visible.union(state.bounds.offsetBy(dx: -displayed.minX, dy: -displayed.minY))
    }

    func reconcilePictures(_ layout: OverviewLayout) {
        let sections = layout.workspaceSections.filter { !$0.visibleFrame.isEmpty }
        let workspaceIds = Set(sections.map(\.workspaceId))
        for id in pictureLayers.keys where !workspaceIds.contains(id) {
            pictureLayers.removeValue(forKey: id)?.removeFromSuperlayer()
        }
        for section in sections {
            let picture = pictureLayers[section.workspaceId] ?? CALayer()
            if picture.superlayer == nil {
                picture.masksToBounds = true
                picture.cornerRadius = Metrics.ribbonCornerRadius
                picture.contentsGravity = .resizeAspectFill
                picture.backgroundColor = Colors.ribbonFallback
                pictures.addSublayer(picture)
                pictureLayers[section.workspaceId] = picture
            }
            picture.frame = section.visibleFrame
            picture.contents = pictureContents(of: section.workspaceId)
        }
        groundLayer?.contents = sections.lazy.compactMap { [ribbonLayers] in
            ribbonLayers[$0.workspaceId]?.wallpaper.contents
        }.first
    }

    func updateStill(_ still: OverviewStill, for handle: WindowHandle) {
        guard let layers = windowLayers[handle], !isSettledOpen || layers.preview == nil else { return }
        layers.updateStill(still)
    }

    func updateSharpWallpaper(_ image: CGImage?) {
        guard image == nil || !isSettledOpen else { return }
        sharpWallpaper = image
        OverviewRenderer.withoutAnimation {
            for (workspaceId, picture) in pictureLayers { picture.contents = pictureContents(of: workspaceId) }
        }
    }

    func releaseScreenPictures() {
        updateSharpWallpaper(nil)
        for layers in windowLayers.values where layers.preview != nil { layers.updateStill(nil) }
    }

    private func pictureContents(of workspaceId: WorkspaceDescriptor.ID) -> Any? {
        sharpWallpaper ?? ribbonLayers[workspaceId]?.wallpaper.contents
    }

    private func pictureCornerRadius(
        of workspaceId: WorkspaceDescriptor.ID,
        layout: OverviewLayout,
        progress: Double
    ) -> CGFloat {
        guard workspaceId == layout.anchorWorkspaceId, stageCamera != .still else { return Metrics.ribbonCornerRadius }
        return Metrics.ribbonCornerRadius * CGFloat(progress.clamped(to: 0 ... 1))
    }

    private func add(_ animation: CAAnimation, forKey key: String, to layer: CALayer) {
        animation.beginTime = layer.convertTime(animation.beginTime, from: nil)
        layer.add(animation, forKey: key)
    }
}
