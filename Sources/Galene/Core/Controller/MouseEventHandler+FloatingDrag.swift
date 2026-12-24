// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

struct FloatingDrag {
    struct Extent {
        var minimum: CGFloat
        var maximum: CGFloat
        private var refusedAt: CGFloat = 0
        private var refusals = 0

        static let refusalsBeforeLimit = 3

        init(minimum: CGFloat, maximum: CGFloat?) {
            self.minimum = minimum
            self.maximum = max(minimum, maximum ?? .infinity)
        }

        func clamped(_ value: CGFloat) -> CGFloat {
            max(minimum, min(value, maximum))
        }

        mutating func note(target: CGFloat, observed: CGFloat) {
            guard abs(observed - target) > AXRecentFrameWriteFailure.maxAcceptedSizeSnap else {
                refusals = 0
                return
            }
            refusals = abs(observed - refusedAt) <= FrameTolerance.frameWrite ? refusals + 1 : 1
            refusedAt = observed
            guard refusals >= Self.refusalsBeforeLimit else { return }
            if observed > target {
                minimum = max(minimum, observed)
            } else {
                maximum = max(minimum, min(maximum, observed))
            }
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

    func frame(at location: CGPoint, visibleFrame: CGRect?) -> CGRect {
        let travel = CGVector(
            dx: (location.x - startLocation.x).rounded(), dy: (location.y - startLocation.y).rounded()
        )
        let top = max(visibleFrame?.maxY ?? .infinity, startFrame.maxY)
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
        return CGRect(
            x: edges.contains(.left) ? startFrame.maxX - size.width : startFrame.minX,
            y: edges.contains(.bottom) ? startFrame.maxY - size.height : startFrame.minY,
            width: size.width,
            height: size.height
        )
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
            } else if let last = location ?? drag.pendingLocation {
                applyFloatingDrag(at: last)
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
        guard let controller, let drag = state.floatingDrag else { return }
        let monitors = controller.workspaceManager.monitors
        let monitor = monitors.first { $0.frame.contains(location) } ?? location.monitorApproximation(in: monitors)
        writeFloatingDragFrame(drag.frame(at: location, visibleFrame: monitor?.visibleFrame))
    }

    private func writeFloatingDragFrame(_ frame: CGRect) {
        guard let controller, let drag = state.floatingDrag, frame != drag.appliedFrame,
              let entry = controller.workspaceManager.entry(for: drag.token), let window = entry.axRef
        else { return }
        state.floatingDrag?.appliedFrame = frame
        controller.withRuntimeFrameJobCancellationSuppressed {
            controller.workspaceManager.updateFloatingGeometry(frame: frame, for: drag.token)
        }
        let token = drag.token
        var observer: AXManager.FrameApplicationTerminalObserver?
        if !drag.edges.isEmpty {
            observer = { [weak self] result in self?.noteFloatingDragResult(result, for: token) }
        }
        controller.axManager.applyFramesParallel(
            [.init(pid: entry.pid, window: window, frame: frame)],
            terminalObserver: observer, verify: observer != nil
        )
    }

    private func noteFloatingDragResult(_ result: AXFrameApplyResult, for token: WindowToken) {
        guard let observed = result.writeResult.observedFrame, state.floatingDrag?.token == token else { return }
        state.floatingDrag?.width.note(target: result.targetFrame.width, observed: observed.width)
        state.floatingDrag?.height.note(target: result.targetFrame.height, observed: observed.height)
    }

    private func settleFloatingDrag() {
        guard let controller, let drag = state.floatingDrag, drag.appliedFrame != drag.startFrame,
              let entry = controller.workspaceManager.entry(for: drag.token)
        else { return }
        controller.axEventHandler.updateFloatingWindowGeometryAndMonitorMembership(
            entry: entry, frame: drag.appliedFrame
        )
    }
}
