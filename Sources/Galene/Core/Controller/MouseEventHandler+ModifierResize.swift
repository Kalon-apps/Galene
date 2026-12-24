// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension MouseEventHandler {
    struct ModifierMouseTarget {
        let token: WindowToken
        let workspaceId: WorkspaceDescriptor.ID
        let monitorId: Monitor.ID
        let placement: Placement

        enum Placement {
            case tiled(ActiveLayoutKind)
            case floating(CGRect)
        }
    }

    func beginModifierMouseResize(at location: CGPoint, modifiers: CGEventFlags, windowIdUnderPointer: Int?) -> Bool {
        beginModifierMouseInteraction(
            .right,
            at: location,
            modifiers: modifiers,
            windowIdUnderPointer: windowIdUnderPointer
        )
    }

    func modifierMouseTarget(
        _ button: MouseButton, at location: CGPoint, modifiers: CGEventFlags, windowIdUnderPointer: Int?
    ) -> ModifierMouseTarget? {
        finishPointerResize()
        guard let gestures = controller?.settings.gestures else { return nil }
        let required = (button == .left ? gestures.mouseMoveModifier : gestures.mouseResizeModifier).cgEventFlags
        guard !required.isEmpty, Self.modifierFlagsMatch(modifiers, required: required) else { return nil }
        return modifierMouseTarget(.mouse(button), at: location, windowIdUnderPointer: windowIdUnderPointer)
    }

    func modifierMouseTarget(
        _ source: MouseInputState.InteractionSource, at location: CGPoint, windowIdUnderPointer: Int?
    ) -> ModifierMouseTarget? {
        eventIntake.drainNow()
        let allowedButton = source.mouseButton?.pressedMask ?? 0
        guard let controller, controller.isEnabled, !isInputSuppressed, !controller.isOverviewOpen(),
              tapInputs.capturedInteractionButton == nil, tapInputs.capturedOtherMouseButton == nil,
              !isInteractiveGestureActive, !isTrackpadSwipeSessionActive,
              pressedMouseButtonsProvider() & MouseButton.pressedMasks & ~allowedButton == 0,
              !shouldBlockOwnWindowInput(at: location, windowIdUnderPointer: windowIdUnderPointer),
              !hasPendingNativeFullscreenTransition(at: location), !isPointerDisplayShowingFullscreenSpace(at: location)
        else { return nil }

        let manager = controller.workspaceManager
        guard let monitor = location.monitorApproximation(in: manager.monitors), monitor.frame.contains(location),
              let workspace = manager.activeWorkspaceOrFirst(on: monitor.id)
        else { return nil }
        let topmost = windowIdUnderPointer ?? topmostWindowIdProvider(location)
        if let floating = floatingMouseTarget(windowId: topmost, on: monitor) {
            return source == .mouse(.right) ? nil : floating
        }
        let layout = manager.activeLayoutKind(for: workspace.id)
        guard let token = windowGestureTarget(
                  at: location, wsId: workspace.id, layoutType: layout == .dwindle ? .dwindle : .niri
              ),
              let entry = manager.entry(for: token), entry.mode == .tiling, entry.workspaceId == workspace.id,
              controller.isManagedWindowDisplayable(entry),
              source == .mouse(.left) || manager.cachedConstraints(for: token)?.isFixed != true,
              topmost == token.windowId
        else { return nil }
        return ModifierMouseTarget(
            token: token, workspaceId: workspace.id, monitorId: monitor.id, placement: .tiled(layout)
        )
    }

    private func floatingMouseTarget(windowId: Int?, on monitor: Monitor) -> ModifierMouseTarget? {
        guard let windowId, let controller,
              let entry = controller.workspaceManager.entry(forWindowId: windowId), entry.mode == .floating,
              !controller.coversDisplay(entry), controller.isManagedWindowDisplayable(entry), let window = entry.axRef,
              controller.workspaceManager.monitorIdShowingWorkspace(entry.workspaceId) != nil,
              let frame = nativeWindowFrameProvider(window)
              ?? controller.axManager.lastAppliedFrame(for: windowId) ?? entry.floatingState?.lastFrame
        else { return nil }
        return ModifierMouseTarget(
            token: entry.token, workspaceId: entry.workspaceId, monitorId: monitor.id, placement: .floating(frame)
        )
    }

    func beginModifierMouseInteraction(
        _ button: MouseButton, at location: CGPoint, modifiers: CGEventFlags, windowIdUnderPointer: Int?
    ) -> Bool {
        guard let target = modifierMouseTarget(
            button, at: location, modifiers: modifiers, windowIdUnderPointer: windowIdUnderPointer
        ) else { return false }
        if button == .left {
            state.liveDropScroll = nil
            retireNativeTitleBarDragAtInputBoundary()
            cancelScriptGeometryPress()
        }
        return beginModifierMouseInteraction(with: target, source: .mouse(button), at: location)
    }

    func beginModifierMouseInteraction(
        with target: ModifierMouseTarget, source: MouseInputState.InteractionSource, at location: CGPoint
    ) -> Bool {
        guard let controller else { return false }
        switch target.placement {
        case let .floating(frame):
            guard beginFloatingDrag(target, startFrame: frame, at: location, source: source) else { return false }
        case let .tiled(layout):
            let niriStart = source == .heldShortcut && layout == .niri ? niriResizeStart(for: target) : nil
            guard beginModifierDrag(target, layout: layout, source: source, at: location) else { return false }
            guard source != .mouse(.left) else { break }
            state.modifierMouseResize = .init(
                token: target.token, workspaceId: target.workspaceId, monitorId: target.monitorId,
                monitorRevision: controller.workspaceManager.monitorRevision,
                layout: layout, niriStart: niriStart, appliedLocation: location
            )
        }
        controller.noteUserAction()
        return true
    }

    private func niriResizeStart(for target: ModifierMouseTarget) -> NiriResizeStart? {
        guard let controller, let engine = controller.niriEngine,
              let window = engine.findNode(for: target.token, in: target.workspaceId)
        else { return nil }
        controller.niriLayoutHandler.cancelActiveAnimations(for: target.workspaceId, finishFocusWarp: false)
        return engine.resizeStart(
            for: window, in: target.workspaceId,
            viewport: controller.workspaceManager.niriViewportState(for: target.workspaceId)
        )
    }

    private func beginModifierDrag(
        _ target: ModifierMouseTarget, layout: ActiveLayoutKind, source: MouseInputState.InteractionSource,
        at location: CGPoint
    ) -> Bool {
        let token = target.token
        let workspaceId = target.workspaceId
        let isMove = source == .mouse(.left)
        switch layout {
        case .dwindle:
            guard let engine = controller?.dwindleEngine else { return false }
            if isMove {
                return beginDwindleGestureMove(
                    token: token, engine: engine, wsId: workspaceId, at: location, source: source
                )
            }
            return beginDwindleResize(
                token: token, engine: engine, wsId: workspaceId, at: location, edgePolicy: .nearestMovable,
                source: source
            )
        case .niri:
            guard let engine = controller?.niriEngine, let window = engine.findNode(for: token, in: workspaceId)
            else { return false }
            if isMove {
                return beginNiriGestureMove(
                    window: window, engine: engine, wsId: workspaceId, at: location, source: source
                )
            }
            return beginNiriResize(
                window: window, engine: engine, wsId: workspaceId, at: location,
                edgePolicy: source == .heldShortcut ? .nearestMovable : .exact, source: source
            )
        }
    }

    func handleModifierMouseMove(at location: CGPoint, released: Bool) {
        if state.floatingDrag != nil {
            if released {
                finishFloatingDrag(at: location)
            } else {
                queueFloatingDrag(at: location)
            }
            return
        }
        guard state.isMoving, state.activeInteractionSource == .mouse(.left), let controller else { return }
        let showingDrop = state.modifierDropFrame != nil
        let workspace = state.moveLayout == .dwindle
            ? controller.dwindleEngine?.liveMoveWorkspaceId
            : controller.niriEngine?.liveColumnMove?.workspaceId
        let manager = controller.workspaceManager
        guard !isInputSuppressed, controller.isEnabled, !controller.isOverviewOpen(),
              let workspace, let monitorId = manager.monitorIdShowingWorkspace(workspace),
              let monitor = manager.monitor(byId: monitorId),
              state.moveLayout == .dwindle || manager.activeLayoutKind(for: workspace) == .niri,
              !manager.hasPendingNativeFullscreenTransition(in: workspace)
        else {
            cancelActiveMouseInteraction()
            return
        }
        let frame = monitor.frame
        var point = location
        if !frame.contains(location) {
            let monitors = manager.monitors
            for index in monitors.indices where monitors[index].frame.contains(location) {
                handleModifierCrossing(
                    at: location, released: released, from: workspace, to: monitors[index], controller: controller
                )
                return
            }
            point.x = location.x.clamped(to: frame.minX ... (frame.maxX - 1))
            point.y = location.y.clamped(to: frame.minY ... (frame.maxY - 1))
        }
        if showingDrop { hideModifierDrop() }
        if released {
            completeActiveMove(at: point)
        } else {
            updateActiveMove(at: point, on: monitor)
        }
    }

    func queueModifierMouseResize(at location: CGPoint) {
        guard let resize = state.modifierMouseResize,
              location != (resize.pendingLocation ?? resize.appliedLocation)
        else { return }
        if !resize.hasDisplayLink {
            guard controller?.layoutRefreshController
                .startModifierResizeDisplayLink(on: resize.monitorId.displayId) == true
            else {
                cancelModifierMouseResize()
                return
            }
            state.modifierMouseResize?.hasDisplayLink = true
        }
        state.modifierMouseResize?.pendingLocation = location
    }

    func tickModifierMouseResize(on displayId: CGDirectDisplayID) {
        if state.activeInteractionSource == .heldShortcut, let location = controller?.currentMouseLocation() {
            queueFloatingDrag(at: location)
            queueModifierMouseResize(at: location)
        }
        tickFloatingDrag(on: displayId)
        guard let resize = state.modifierMouseResize, resize.monitorId.displayId == displayId,
              let location = resize.pendingLocation
        else { return }
        guard modifierMouseResizeTargetIsCurrent(resize) else {
            cancelModifierMouseResize()
            return
        }
        applyModifierResize(at: location)
    }

    func endModifierMouseResize(at location: CGPoint) {
        guard let resize = state.modifierMouseResize else { return }
        if modifierMouseResizeTargetIsCurrent(resize) { applyModifierResize(at: location) }
        cancelModifierMouseResize()
    }

    func cancelModifierMouseResize(settles: Bool = true) {
        guard let resize = state.modifierMouseResize else { return }
        if settles, resize.didChange, modifierMouseResizeTargetIsCurrent(resize) {
            completeActiveResize()
            return
        }
        switch resize.layout {
        case .niri: controller?.niriEngine?.clearInteractiveResize()
        case .dwindle: controller?.dwindleEngine?.clearInteractiveResize()
        }
        clearResizeInteractionState()
        NSCursor.arrow.set()
    }

    private func applyModifierResize(at location: CGPoint) {
        state.modifierMouseResize?.pendingLocation = nil
        guard state.modifierMouseResize?.appliedLocation != location else { return }
        state.modifierMouseResize?.appliedLocation = location
        if updateManagedResize(at: location) { state.modifierMouseResize?.didChange = true }
    }

    func modifierMouseResizeTargetIsCurrent(_ resize: MouseInputState.ModifierMouseResize) -> Bool {
        guard let controller, controller.isEnabled, !isInputSuppressed,
              !controller.isOverviewOpen() else { return false }
        let manager = controller.workspaceManager
        return manager.monitorRevision == resize.monitorRevision
            && manager.monitorIdShowingWorkspace(resize.workspaceId) == resize.monitorId
            && manager.activeLayoutKind(for: resize.workspaceId) == resize.layout
            && !manager.hasPendingNativeFullscreenTransition(in: resize.workspaceId)
            && manager.entry(for: resize.token).map {
                $0.workspaceId == resize.workspaceId && $0.mode == .tiling && $0.layoutReason == .standard
                    && !manager.isWindowSuppressedByMacOS($0)
            } == true
    }
}
