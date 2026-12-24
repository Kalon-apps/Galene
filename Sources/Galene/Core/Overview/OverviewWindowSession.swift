// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewWindowSession {
    private let projection: OverviewViewportProjection
    private let ownedWindowRegistry: OwnedWindowRegistry
    private let motionPolicy: MotionPolicy
    var onLayoutsUpdated: (() -> Void)?
    var previewForHandle: ((WindowHandle) -> OverviewPreviewFrame?)?
    var wallpaperForDisplay: ((CGDirectDisplayID, Int) -> CGImage?)?
    var animationStyle = OverviewAnimationStyle.zoom
    var isCovering = true
    private(set) var isHandlingClick = false
    var holdsCover = false {
        didSet { for window in windows { window.overlayView.layerRenderer.holdsCover = holdsCover } }
    }

    private var dragPreview: (handle: WindowHandle, ghost: OverviewDragGhost)?

    var dragPreviewRequest: OverviewPreviewRequest? {
        guard let dragPreview else { return nil }
        let scale = dragPreview.ghost.backingScaleFactor
        return OverviewPreviewRequest(
            handle: dragPreview.handle,
            pixelWidth: Int(ceil(dragPreview.ghost.frame.width * scale)),
            pixelHeight: Int(ceil(dragPreview.ghost.frame.height * scale))
        )
    }

    func beginDragPreview(for handle: WindowHandle, originalFrame: CGRect, cursorLocation: CGPoint) {
        endDragPreview()
        let ghost = OverviewDragGhost(originalFrame: originalFrame, ownedWindowRegistry: ownedWindowRegistry)
        dragPreview = (handle, ghost)
        ghost.updatePreview(previewForHandle?(handle))
        ghost.showAt(cursorLocation: cursorLocation)
        onLayoutsUpdated?()
    }

    func updateDragPreviewPosition(cursorLocation: CGPoint) {
        dragPreview?.ghost.moveTo(cursorLocation: cursorLocation)
    }

    func updateDragPreviewFeedback(_ text: String, isValid: Bool) {
        dragPreview?.ghost.updateFeedback(text, isValid: isValid)
    }

    func endDragPreview() {
        guard let dragPreview else { return }
        self.dragPreview = nil
        dragPreview.ghost.destroy()
        onLayoutsUpdated?()
    }

    private var windows: [OverviewWindow] = []
    private var windowsByDisplayId: [CGDirectDisplayID: OverviewWindow] = [:]
    private var magnificationWindow: OverviewWindow?
    var isTabPickerOpen: Bool {
        windows.contains(where: \.isTabPickerOpen)
    }

    init(
        projection: OverviewViewportProjection,
        ownedWindowRegistry: OwnedWindowRegistry,
        motionPolicy: MotionPolicy
    ) {
        self.projection = projection
        self.ownedWindowRegistry = ownedWindowRegistry
        self.motionPolicy = motionPolicy
    }

    var displayIds: [CGDirectDisplayID] {
        windows.map(\.displayId)
    }

    func updatePalette(_ palette: OverviewRenderPalette) {
        for window in windows { window.updatePalette(palette) }
    }

    func createWindows(controller: OverviewController, monitors: [Monitor], palette: OverviewRenderPalette) {
        closeWindows()

        for monitor in monitors {
            let window = OverviewWindow(monitor: monitor, palette: palette)
            window.setAppearance(animationStyle, isCovering: isCovering)
            window.previewForHandle = previewForHandle
            window.wallpaperForDisplay = wallpaperForDisplay

            window.onWindowSelected = { [weak controller, weak self] monitorId, handle in
                self?.projection.activeInteractionMonitorId = monitorId
                self?.handlingClick { controller?.input.selectAndActivateWindow(handle) }
            }
            window.onWindowClosed = { [weak controller, weak self] monitorId, handle in
                self?.projection.activeInteractionMonitorId = monitorId
                controller?.closeWindow(handle)
            }
            bindRibbonEvents(window, controller: controller)
            window.onWorkspaceSelected = { [weak controller, weak self] monitorId, workspaceId in
                self?.projection.activeInteractionMonitorId = monitorId
                self?.handlingClick { controller?.activateWorkspace(workspaceId) }
            }
            window.onOverflowPillPressed = { [weak controller] monitorId, pill in
                controller?.input.pageStrip(pill, on: monitorId)
            }
            window.onDismiss = { [weak controller, weak self] monitorId in
                self?.projection.activeInteractionMonitorId = monitorId
                self?.handlingClick { controller?.input.dismissToSelection(animated: true) }
            }
            window.onScroll = { [weak controller] monitorId, delta in
                controller?.input.adjustScrollOffset(by: delta, on: monitorId)
            }
            window.onScrollEvent = { [weak controller] monitorId, event in
                controller?.input.handleScroll(event, on: monitorId)
            }
            window.onDragBegin = { [weak controller] monitorId, handle, start in
                controller?.drag.beginDrag(on: monitorId, handle: handle, startPoint: start)
            }
            window.onDragUpdate = { [weak controller] monitorId, point in
                controller?.drag.updateDrag(on: monitorId, at: point)
            }
            window.onDragEnd = { [weak controller] monitorId, point in
                controller?.drag.endDrag(on: monitorId, at: point)
            }

            windows.append(window)
            windowsByDisplayId[monitor.displayId] = window
        }
    }

    private func bindRibbonEvents(_ window: OverviewWindow, controller: OverviewController) {
        window.onClearSearch = { [weak controller, weak self] monitorId in
            self?.projection.activeInteractionMonitorId = monitorId
            controller?.input.updateSearchQuery("")
        }
        window.onNewWorkspace = { [weak controller, weak self] monitorId in
            self?.handlingClick { controller?.createWorkspace(on: monitorId) }
        }
        window.onTabSelected = { [weak controller] monitorId, handle in
            controller?.input.selectTab(handle, on: monitorId)
        }
        window.onStripPan = { [weak controller] monitorId, point, delta in
            controller?.input.panStrip(at: point, by: delta, on: monitorId)
        }
    }

    private func handlingClick(_ action: () -> Void) {
        isHandlingClick = true
        action()
        isHandlingClick = false
    }

    func setTakesClicks(_ takesClicks: Bool) {
        for window in windows { window.ignoresMouseEvents = !takesClicks }
    }

    func setInputPassesThrough(_ passes: Bool) {
        for window in windows {
            window.takesKeyboard = !passes
            register(window, passingInput: passes)
        }
    }

    private func register(_ window: OverviewWindow, passingInput: Bool = false) {
        ownedWindowRegistry.register(
            window,
            surfaceId: "overview-\(String(describing: window.monitorId))",
            policy: SurfacePolicy(
                kind: .overview,
                hitTestPolicy: passingInput ? .passthrough : .interactive,
                capturePolicy: .included,
                suppressesManagedFocusRecovery: !passingInput
            )
        )
    }

    func showWindows() {
        let primaryWindow = primaryOverviewWindow()

        if let primaryWindow {
            primaryWindow.show(asKeyWindow: true)
            register(primaryWindow)
        }

        for window in windows where primaryWindow == nil || window !== primaryWindow {
            window.show(asKeyWindow: false)
            register(window)
        }
    }

    func primaryOverviewWindow() -> OverviewWindow? {
        guard let primaryMonitorId = projection.activeInteractionMonitorId ?? windows.first?.monitorId
        else { return nil }
        return windows.first(where: { $0.monitorId == primaryMonitorId })
    }

    func magnify(_ pinch: OverviewPinch) -> Bool {
        if case let .began(screenPoint, _) = pinch {
            magnificationWindow = windows.first { $0.isVisible && $0.frame.contains(screenPoint) }
        }
        guard let magnificationWindow else { return false }
        switch pinch {
        case .ended,
             .cancelled:
            self.magnificationWindow = nil
        case .began,
             .changed:
            break
        }
        magnificationWindow.magnify(pinch)
        return true
    }

    func closeWindows() {
        endDragPreview()
        magnificationWindow = nil
        for window in windows {
            ownedWindowRegistry.unregister(surfaceId: "overview-\(String(describing: window.monitorId))")
            window.hide()
            window.close()
        }
        windows.removeAll()
        windowsByDisplayId.removeAll(keepingCapacity: true)
    }

    func updateWindowDisplays(
        state: OverviewState,
        palette: OverviewRenderPalette? = nil,
        update: OverviewLayoutUpdate = .preserve,
        on monitorId: Monitor.ID? = nil
    ) {
        for window in windows {
            let layout = projection.layoutsByMonitor[window.monitorId] ?? .init()
            window.updateLayout(
                layout,
                state: state,
                searchQuery: projection.searchQuery,
                selectedWindowHandle: projection.selectedWindowHandle,
                palette: palette,
                animationsEnabled: motionPolicy.animationsEnabled,
                selection: projection.selection,
                update: monitorId == nil || monitorId == window.monitorId ? update : .preserve
            )
        }
        onLayoutsUpdated?()
    }

    func updatePreview(_ frame: OverviewPreviewFrame?, for handle: WindowHandle) {
        if dragPreview?.handle === handle { dragPreview?.ghost.updatePreview(frame) }
        for window in windows where projection.layoutsByMonitor[window.monitorId]?.window(for: handle) != nil {
            window.updatePreview(frame, for: handle, animated: motionPolicy.animationsEnabled)
        }
    }

    func updateStill(_ still: OverviewStill, for handle: WindowHandle) {
        for window in windows where projection.layoutsByMonitor[window.monitorId]?.window(for: handle) != nil {
            window.overlayView.layerRenderer.updateStill(still, for: handle)
        }
    }

    func updateWallpaper(_ image: CGImage, on displayId: CGDirectDisplayID) {
        windowsByDisplayId[displayId]?.overlayView.layerRenderer.updateSharpWallpaper(image)
    }

    func releaseScreenPictures() {
        for window in windows { window.overlayView.layerRenderer.releaseScreenPictures() }
    }

    func revealScreen() {
        for window in windows { window.overlayView.layerRenderer.revealScreen() }
    }

    func coverScreen() {
        isCovering = true
        for window in windows {
            window.setAppearance(animationStyle, isCovering: true)
            window.overlayView.updateLayer()
        }
    }

    func installAnimation(
        _ transition: OverviewNativeTransition,
        on displayId: CGDirectDisplayID,
        completion: OverviewAnimationCompletion
    ) -> Bool {
        windowsByDisplayId[displayId]?.installAnimation(transition, completion: completion) ?? false
    }

    func cancelAnimations() {
        for window in windows { window.cancelAnimation() }
    }

    func presentProgress(_ progress: Double) {
        for window in windows { window.presentProgress(progress) }
    }
}
