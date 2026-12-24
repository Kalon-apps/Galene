// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import IOSurface
import QuartzCore

@MainActor
final class OverviewWindowLayer {
    private typealias Colors = OverviewRenderStyle.Colors
    private typealias Metrics = OverviewRenderStyle.Metrics

    let root = CALayer()
    let thumbnail = CALayer()
    let black = CALayer()
    private let thumbnailClip = CALayer()
    private let substituteIcon = CALayer()
    private let dimming = CALayer()
    let border = CALayer()
    private var focusEffects: BorderEffectLayers?
    private struct FocusEffectKey: Equatable {
        let config: BorderConfig
        let bounds: CGRect
        let contentsScale: CGFloat
    }

    private var focusEffectKey: FocusEffectKey?
    private var contentsScale: CGFloat = 1
    let info = CAGradientLayer()
    private let icon = CALayer()
    private let title = OverviewRenderer.textLayer(size: 12, color: Colors.textWhite)
    private let appName = OverviewRenderer.textLayer(size: 10, color: Colors.textGray)
    private let closeButton = CALayer()
    private let closeMark = CAShapeLayer()
    private(set) var preview: OverviewPreviewFrame?
    private(set) var still: OverviewStill?
    private var contentScale: CGFloat = 1
    private var cornerRadius = WindowCornerRadii.systemDefault.topLeft
    private var showsFocusBorder = false
    private var activeTransition: OverviewNativeTransition?
    private var emphasizedFullscreenCaption = ""
    private static let fullScreenCaption = "Full Screen"

    init() {
        root.backgroundColor = Colors.windowBackground
        root.shadowOpacity = Metrics.windowShadowOpacity
        root.addSublayer(black)
        black.backgroundColor = CGColor(gray: 0, alpha: 1)
        black.isHidden = true
        root.addSublayer(thumbnailClip)
        thumbnailClip.masksToBounds = true
        thumbnailClip.addSublayer(substituteIcon)
        substituteIcon.contentsGravity = .resizeAspect
        thumbnailClip.addSublayer(thumbnail)
        thumbnail.contentsGravity = .resize
        root.addSublayer(dimming)
        dimming.backgroundColor = Colors.windowDimmed
        root.addSublayer(info)
        info.colors = [CGColor(gray: 0, alpha: 0.64), CGColor(gray: 0, alpha: 0.32), CGColor(gray: 0, alpha: 0)]
        info.locations = [0, 0.5, 1]
        info.startPoint = CGPoint(x: 0.5, y: 0)
        info.endPoint = CGPoint(x: 0.5, y: 1)
        info.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        info.masksToBounds = true
        for layer in [icon, title, appName] { info.addSublayer(layer) }
        root.addSublayer(border)
        root.addSublayer(closeButton)
        closeButton.cornerRadius = Metrics.closeButtonSize / 2
        closeButton.addSublayer(closeMark)
        closeMark.strokeColor = Colors.closeButtonX
        closeMark.lineWidth = 2
        closeMark.lineCap = .round
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 6, y: 6))
        path.addLine(to: CGPoint(x: 14, y: 14))
        path.move(to: CGPoint(x: 14, y: 6))
        path.addLine(to: CGPoint(x: 6, y: 14))
        closeMark.path = path
    }

    func updateContent(_ window: OverviewWindowItem, contentsScale: CGFloat) {
        self.contentsScale = contentsScale
        if title.string as? String != window.title { title.string = window.title }
        let caption = window.isNativeFullscreen ? Self.fullScreenCaption : window.appName
        if appName.string as? String != caption { appName.string = caption }
        if window.isNativeFullscreen {
            emphasizedFullscreenCaption = "\(window.appName) · Full Screen"
        }
        if (icon.contents as AnyObject?) !== window.appIcon {
            icon.contents = window.appIcon
            substituteIcon.contents = window.appIcon
        }
        contentScale = window.contentScale
        updateCorners()
        let fontSize = min(13, max(10, window.overviewFrame.height * 0.055))
        if title.fontSize != fontSize {
            title.font = NSFont.systemFont(ofSize: fontSize)
            title.fontSize = fontSize
        }
        for layer in [title, appName] { layer.contentsScale = contentsScale }
    }

    func updateGeometry(
        _ window: OverviewWindowItem,
        frame: CGRect,
        state: OverviewRenderState,
        transition: OverviewNativeTransition? = nil,
        replacing: Bool = false,
        time: CFTimeInterval = CACurrentMediaTime()
    ) {
        let motion = transition.map { _ in motionLayers.map { OverviewLayerMotion($0) } } ?? []
        activeTransition = transition
        root.frame = frame
        root.opacity = Float(window.matchesSearch ? 1 : Self.unmatchedOpacity(state))
        updateShadow()
        updateBlack(window)
        thumbnailClip.frame = root.bounds
        updateThumbnailGeometry()
        dimming.frame = root.bounds
        dimming.isHidden = window.matchesSearch
        closeButton.frame = CGRect(
            x: root.bounds.maxX - Metrics.closeButtonSize - Metrics.closeButtonPadding,
            y: root.bounds.maxY - Metrics.closeButtonSize - Metrics.closeButtonPadding,
            width: Metrics.closeButtonSize,
            height: Metrics.closeButtonSize
        )
        updateEmphasis(window, state: state)
        if let transition {
            for snapshot in motion { snapshot.apply(transition, at: time, replacing: replacing) }
        }
    }

    func updateEmphasis(_ window: OverviewWindowItem, state: OverviewRenderState) {
        let selected = window.handle == state.selectedWindowHandle
        let hovered = window.handle == state.hoveredWindowHandle
        updateCaption(window, emphasized: selected || hovered)
        border.borderColor = OverviewRenderer.borderColor(
            isSelected: selected,
            isHovered: hovered,
            palette: state.palette
        )
        showsFocusBorder = selected && state.palette.focusBorder != nil
        border.opacity = showsFocusBorder ? 1 : Float(state.labelOpacity)
        if selected, var config = state.palette.focusBorder {
            config.width *= window.contentScale
            if config.glow != nil { config.glow?.radius *= window.contentScale }
            let geometry = config.resolvedGeometry(for: root.bounds, scale: contentsScale)
            border.frame = geometry.targetFrame.insetBy(dx: -geometry.width, dy: -geometry.width)
            border.borderWidth = geometry.width
            border.cornerRadius = root.cornerRadius + geometry.width
            let hasEffects = config.enabled && (config.gradient?.enabled == true || config.glow?.enabled == true)
            if hasEffects {
                if focusEffects == nil {
                    let effects = BorderEffectLayers()
                    root.insertSublayer(effects.root, below: border)
                    focusEffects = effects
                }
                let key = FocusEffectKey(config: config, bounds: root.bounds, contentsScale: contentsScale)
                if focusEffectKey != key {
                    focusEffectKey = key
                    focusEffects?.root.frame = geometry.surfaceFrame
                    focusEffects?.updateEffects(
                        geometry: geometry.localized(),
                        cornerRadii: WindowCornerRadii(uniform: root.cornerRadius),
                        config: config,
                        baseColor: state.palette.selectedBorder,
                        scale: contentsScale
                    )
                }
            }
            focusEffects?.root.isHidden = !hasEffects
            if config.enabled, config.gradient?.enabled == true {
                border.borderColor = CGColor(gray: 0, alpha: 0)
            }
        } else {
            border.frame = root.bounds
            border.borderWidth = selected ? Metrics.selectedBorderWidth : Metrics.windowBorderWidth
            border.cornerRadius = root.cornerRadius
            focusEffects?.root.isHidden = true
        }
        closeButton.isHidden = !hovered
        closeButton.backgroundColor = hovered && state.closeButtonHovered ? Colors.closeButtonHover : Colors
            .closeButtonBackground
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, animated: Bool = false) {
        if frame == nil || !animated { finishPreviewReveal() }
        guard preview !== frame else { return }
        let previous = preview
        let motion = activeTransition.map { _ in OverviewLayerMotion(thumbnail) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { withExtendedLifetime(previous) {} }
        preview = frame
        updateThumbnailContents()
        if let activeTransition { motion?.apply(activeTransition, at: CACurrentMediaTime(), replacing: false) }
        if previous == nil, still == nil, frame != nil, animated {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = 0
            animation.toValue = 1
            animation.duration = 0.15
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            thumbnail.add(animation, forKey: "overview.previewReveal")
        }
        CATransaction.commit()
    }

    func finishPreviewReveal() {
        thumbnail.removeAnimation(forKey: "overview.previewReveal")
    }

    var labelLayers: [CALayer] {
        [dimming, info, closeButton] + (showsFocusBorder ? [] : [border])
    }

    private var motionLayers: [CALayer] {
        var layers = [root, thumbnailClip, thumbnail, substituteIcon, dimming, border, info, closeButton]
        if let focusEffects { layers.append(focusEffects.root) }
        return layers
    }

    func cancelAnimation() {
        activeTransition = nil
        for layer in motionLayers { OverviewLayerMotion.remove(from: layer) }
        border.removeAnimation(forKey: OverviewLayerRenderer.fadeKey)
    }

    func hit(at point: CGPoint) -> Bool? {
        let frame = displayedFrame
        let bounds = OverviewLayerMotion.displayedBounds(of: root)
        guard !root.isHidden, OverviewLayerMotion.displayedOpacity(of: root) > 0,
              frame.contains(point) else { return nil }
        let local = CGPoint(
            x: point.x - frame.minX + bounds.minX,
            y: point.y - frame.minY + bounds.minY
        )
        return OverviewLayerMotion.displayedFrame(of: closeButton).contains(local)
    }

    var displayedFrame: CGRect {
        OverviewLayerMotion.displayedFrame(of: root)
    }

    var isAnimating: Bool {
        root.animation(forKey: "overview.position") != nil
            || root.animation(forKey: "overview.bounds") != nil
            || root.animation(forKey: "overview.opacity") != nil
    }

    func updateStill(_ still: OverviewStill?) {
        guard self.still !== still else { return }
        OverviewRenderer.withoutAnimation {
            self.still = still
            if let radius = still?.cornerRadius, radius != cornerRadius {
                cornerRadius = radius
                updateCorners()
                updateShadow()
            }
            finishPreviewReveal()
            updateThumbnailContents()
        }
    }

    private func updateThumbnailContents() {
        thumbnail.contents = still?.image ?? preview?.surface
        thumbnail.contentsRect = still == nil
            ? preview?.contentsRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
            : CGRect(x: 0, y: 0, width: 1, height: 1)
        let hasPicture = thumbnail.contents != nil
        root.backgroundColor = hasPicture ? nil : Colors.windowBackground
        substituteIcon.isHidden = hasPicture
        updateThumbnailGeometry()
    }

    private func updateThumbnailGeometry() {
        let tile = thumbnailClip.bounds
        let iconSize = min(tile.width, tile.height, Metrics.substituteIconSize)
        substituteIcon.frame = CGRect(
            x: tile.midX - iconSize / 2, y: tile.midY - iconSize / 2, width: iconSize, height: iconSize
        )
        if let still {
            let size = CGSize(width: still.size.width * contentScale, height: still.size.height * contentScale)
            thumbnail.frame = OverviewRenderGeometry.pictureFrame(size: size, in: tile)
                ?? OverviewRenderGeometry.aspectFitRect(contentSize: size, in: tile)
            return
        }
        let contentSize = preview.map {
            CGSize(
                width: CGFloat($0.surface.width) * $0.contentsRect.width,
                height: CGFloat($0.surface.height) * $0.contentsRect.height
            )
        } ?? .zero
        thumbnail.frame = OverviewRenderGeometry.aspectFitRect(contentSize: contentSize, in: tile)
    }

    private func updateCorners() {
        let radius = cornerRadius * contentScale
        guard root.cornerRadius != radius else { return }
        for layer in [root, thumbnailClip, dimming, info] { layer.cornerRadius = radius }
    }

    private func updateBlack(_ window: OverviewWindowItem) {
        black.isHidden = window.blackFrame == nil
        guard let area = window.blackFrame, window.originalFrame.width > 0 else { return }
        let scale = root.bounds.width / window.originalFrame.width
        black.frame = CGRect(
            x: (area.minX - window.originalFrame.minX) * scale, y: (area.minY - window.originalFrame.minY) * scale,
            width: area.width * scale, height: area.height * scale
        )
    }

    private func updateShadow() {
        root.shadowRadius = Metrics.windowShadowRadius * contentScale
        root.shadowOffset = CGSize(width: 0, height: -Metrics.windowShadowOffset * contentScale)
        root.shadowPath = CGPath(
            roundedRect: root.bounds,
            cornerWidth: min(root.cornerRadius, root.bounds.width / 2),
            cornerHeight: min(root.cornerRadius, root.bounds.height / 2),
            transform: nil
        )
    }

    private static func unmatchedOpacity(_ state: OverviewRenderState) -> Double {
        state.animation == .zoom ? 1 - 0.7 * state.progress.clamped(to: 0 ... 1) : 0.3
    }

    private func updateCaption(_ window: OverviewWindowItem, emphasized: Bool) {
        appName.isHidden = !emphasized && !window.isNativeFullscreen
        let caption = if window.isNativeFullscreen {
            emphasized ? emphasizedFullscreenCaption : Self.fullScreenCaption
        } else {
            window.appName
        }
        if appName.string as? String != caption { appName.string = caption }
        let iconSize = min(24, max(14, window.overviewFrame.height * 0.16))
        let titleHeight = ceil(title.fontSize + 4)
        let textHeight = titleHeight + (appName.isHidden ? 0 : 14)
        let contentHeight = max(iconSize, textHeight)
        info.frame = CGRect(x: 0, y: 0, width: root.bounds.width, height: min(root.bounds.height, contentHeight + 20))
        icon.frame = CGRect(x: 8, y: 6 + (contentHeight - iconSize) / 2, width: iconSize, height: iconSize)
        let textX = icon.frame.maxX + 6
        let textWidth = max(0, root.bounds.width - textX - 8)
        let textY = 6 + (contentHeight - textHeight) / 2
        title.frame = CGRect(x: textX, y: textY + (appName.isHidden ? 0 : 14), width: textWidth, height: titleHeight)
        appName.frame = CGRect(x: textX, y: textY, width: textWidth, height: 14)
    }
}
