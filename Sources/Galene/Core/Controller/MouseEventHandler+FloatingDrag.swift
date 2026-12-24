// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

struct FloatingDrag {
    struct Extent {
        let minimum: CGFloat
        let maximum: CGFloat
        private(set) var refused: CGFloat?
        private var observed: CGFloat?
        private var observedAt: TimeInterval = 0
        private var wantsMore: Bool?

        static let refusalDelay: TimeInterval = 0.15

        init(minimum: CGFloat, maximum: CGFloat?) {
            self.minimum = minimum
            self.maximum = max(minimum, maximum ?? .infinity)
        }

        func clamped(_ value: CGFloat) -> CGFloat {
            max(minimum, min(value, maximum))
        }

        mutating func note(target: CGFloat, observed value: CGFloat, at time: TimeInterval) {
            let difference = target - value
            guard abs(difference) > AXRecentFrameWriteFailure.maxAcceptedSizeSnap else {
                refused = nil
                observed = nil
                return
            }
            guard observed == value, wantsMore == (difference > 0) else {
                refused = nil
                observed = value
                observedAt = time
                wantsMore = difference > 0
                return
            }
            if time - observedAt >= Self.refusalDelay { refused = value }
        }
    }

    let token: WindowToken
    let displayId: CGDirectDisplayID
    let monitorRevision: UInt64
    let edges: ResizeEdge
    let startLocation: CGPoint
    let startFrame: CGRect
    var width: Extent
    var height: Extent
    var appliedFrame: CGRect
    var pendingLocation: CGPoint?
    var hasDisplayLink = false

    static let smallestSize = CGSize(width: 80, height: 40)

    init(
        token: WindowToken, displayId: CGDirectDisplayID, monitorRevision: UInt64, edges: ResizeEdge,
        startLocation: CGPoint, startFrame: CGRect, constraints: WindowSizeConstraints?
    ) {
        self.token = token
        self.displayId = displayId
        self.monitorRevision = monitorRevision
        self.edges = edges
        self.startLocation = startLocation
        self.startFrame = startFrame
        let known = constraints ?? .unconstrained
        width = Extent(
            minimum: max(known.minSize.width, min(Self.smallestSize.width, startFrame.width)),
            maximum: known.hasMaxWidth ? known.maxSize.width : nil
        )
        height = Extent(
            minimum: max(known.minSize.height, min(Self.smallestSize.height, startFrame.height)),
            maximum: known.hasMaxHeight ? known.maxSize.height : nil
        )
        appliedFrame = startFrame
    }

    func frame(at location: CGPoint, top: CGFloat = .infinity) -> CGRect {
        let travel = CGVector(
            dx: (location.x - startLocation.x).rounded(), dy: (location.y - startLocation.y).rounded()
        )
        guard !edges.isEmpty else {
            var frame = startFrame.offsetBy(dx: travel.dx, dy: travel.dy)
            frame.origin.y = min(frame.minY, top - frame.height)
            return frame
        }
        var size = startFrame.size
        if edges.contains(.right) { size.width = width.clamped(size.width + travel.dx) }
        if edges.contains(.left) { size.width = width.clamped(size.width - travel.dx) }
        if edges.contains(.top) {
            size.height = height.clamped(min(size.height + travel.dy, top - startFrame.minY))
        }
        if edges.contains(.bottom) { size.height = height.clamped(size.height - travel.dy) }
        return anchored(
            size: size, actual: CGSize(width: width.refused ?? size.width, height: height.refused ?? size.height)
        )
    }

    func anchored(size: CGSize, actual: CGSize) -> CGRect {
        let maxY = edges.contains(.top) ? startFrame.minY + actual.height : startFrame.maxY
        return CGRect(
            x: edges.contains(.left) ? startFrame.maxX - actual.width : startFrame.minX,
            y: maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    var acceptedFrame: CGRect {
        let size = CGSize(
            width: width.refused ?? appliedFrame.width, height: height.refused ?? appliedFrame.height
        )
        return edges.isEmpty ? appliedFrame : anchored(size: size, actual: size)
    }
}

extension MouseEventHandler {
    func beginFloatingDrag(
        _ target: ModifierMouseTarget, startFrame: CGRect, at location: CGPoint,
        source: MouseInputState.InteractionSource
    ) -> Bool {
        guard let controller else { return false }
        let manager = controller.workspaceManager
        let isMove = source == .mouse(.left)
        let edges: ResizeEdge = isMove ? [] : resizeEdges(for: location, in: startFrame)
        state.floatingDrag = FloatingDrag(
            token: target.token, displayId: target.monitorId.displayId, monitorRevision: manager.monitorRevision,
            edges: edges, startLocation: location, startFrame: startFrame,
            constraints: manager.cachedConstraints(for: target.token, maxAge: .infinity)
        )
        state.isMoving = isMove
        state.isResizing = !isMove
        state.activeInteractionSource = source
        (isMove ? NSCursor.closedHand : edges.cursor).set()
        return true
    }

    func queueFloatingDrag(at location: CGPoint) {
        guard let drag = state.floatingDrag, location != drag.pendingLocation else { return }
        if !drag.hasDisplayLink {
            guard controller?.layoutRefreshController.startModifierResizeDisplayLink(on: drag.displayId) == true
            else {
                finishFloatingDrag()
                return
            }
            state.floatingDrag?.hasDisplayLink = true
        }
        state.floatingDrag?.pendingLocation = location
    }

    func tickFloatingDrag(on displayId: CGDirectDisplayID) {
        guard let drag = state.floatingDrag, drag.displayId == displayId, let location = drag.pendingLocation
        else { return }
        guard floatingDragIsCurrent(drag) else {
            finishFloatingDrag()
            return
        }
        applyFloatingDrag(at: location)
    }

    func finishFloatingDrag(at location: CGPoint? = nil, restoring: Bool = false) {
        guard let drag = state.floatingDrag else { return }
        if floatingDragIsCurrent(drag) {
            if restoring {
                writeFloatingDragFrame(drag.startFrame)
            } else {
                if let last = location ?? drag.pendingLocation { applyFloatingDrag(at: last) }
                if let accepted = state.floatingDrag?.acceptedFrame { writeFloatingDragFrame(accepted) }
            }
            settleFloatingDrag()
        }
        clearFloatingDrag()
    }

    func clearFloatingDrag() {
        guard let drag = state.floatingDrag else { return }
        state.floatingDrag = nil
        state.isMoving = false
        clearResizeInteractionState()
        controller?.layoutRefreshController.stopModifierResizeDisplayLink(on: drag.displayId)
        NSCursor.arrow.set()
    }

    func floatingDragIsCurrent(_ drag: FloatingDrag) -> Bool {
        guard let controller, controller.isEnabled, !isInputSuppressed, !controller.isOverviewOpen()
        else { return false }
        let manager = controller.workspaceManager
        guard manager.monitorRevision == drag.monitorRevision, let entry = manager.entry(for: drag.token)
        else { return false }
        return entry.mode == .floating && controller.isManagedWindowDisplayable(entry)
            && manager.monitorIdShowingWorkspace(entry.workspaceId) != nil
            && !manager.hasPendingNativeFullscreenTransition(in: entry.workspaceId)
    }

    private func applyFloatingDrag(at location: CGPoint) {
        state.floatingDrag?.pendingLocation = nil
        noteFloatingWindowSize()
        guard let controller, let drag = state.floatingDrag else { return }
        let monitors = controller.workspaceManager.monitors
        let monitor = monitors.first { $0.frame.contains(location) } ?? location.monitorApproximation(in: monitors)
        var top = monitor?.visibleFrame.maxY ?? .infinity
        if monitor?.displayId == drag.displayId { top = max(top, drag.startFrame.maxY) }
        writeFloatingDragFrame(drag.frame(at: location, top: top))
    }

    private func noteFloatingWindowSize() {
        guard let drag = state.floatingDrag, !drag.edges.isEmpty,
              let window = controller?.workspaceManager.entry(for: drag.token)?.axRef,
              let observed = nativeWindowFrameProvider(window)
        else { return }
        let now = liveDragClock()
        state.floatingDrag?.width.note(target: drag.appliedFrame.width, observed: observed.width, at: now)
        state.floatingDrag?.height.note(target: drag.appliedFrame.height, observed: observed.height, at: now)
    }

    private func writeFloatingDragFrame(_ frame: CGRect) {
        guard let drag = state.floatingDrag, frame != drag.appliedFrame else { return }
        state.floatingDrag?.appliedFrame = frame
        writeFloatingFrame(frame, of: drag)
    }

    private func writeFloatingFrame(_ frame: CGRect, of drag: FloatingDrag, followsRefusal: Bool = true) {
        guard let controller, let entry = controller.workspaceManager.entry(for: drag.token),
              let window = entry.axRef
        else { return }
        controller.withRuntimeFrameJobCancellationSuppressed {
            controller.workspaceManager.updateFloatingGeometry(frame: frame, for: drag.token)
        }
        guard !drag.edges.isEmpty else {
            controller.axManager.applyFramesParallel(
                [.init(pid: entry.pid, window: window, frame: frame, components: .position)], verify: false
            )
            return
        }
        var observer: AXManager.FrameApplicationTerminalObserver?
        if followsRefusal {
            observer = { [weak self] result in self?.anchorRefusedSize(result, of: drag) }
        }
        controller.axManager.applyFramesParallel(
            [.init(pid: entry.pid, window: window, frame: frame)], terminalObserver: observer
        )
    }

    func anchorRefusedSize(_ result: AXFrameApplyResult, of drag: FloatingDrag) {
        guard result.writeResult.failureReason == .verificationMismatch,
              let observed = result.writeResult.observedFrame, state.floatingDrag?.token != drag.token,
              let entry = controller?.workspaceManager.entry(for: drag.token), entry.mode == .floating,
              let last = entry.floatingState?.lastFrame,
              [result.targetFrame, observed].contains(where: {
                  last.approximatelyEqual(to: $0, tolerance: FrameTolerance.frameWrite)
              })
        else { return }
        let frame = drag.anchored(size: observed.size, actual: observed.size)
        guard frame != result.targetFrame else { return }
        writeFloatingFrame(frame, of: drag, followsRefusal: false)
    }

    private func settleFloatingDrag() {
        guard let controller, let drag = state.floatingDrag, drag.appliedFrame != drag.startFrame,
              let entry = controller.workspaceManager.entry(for: drag.token)
        else { return }
        controller.axEventHandler.updateFloatingWindowGeometryAndMonitorMembership(
            entry: entry, frame: drag.appliedFrame, isUserPlaced: true
        )
    }
}
