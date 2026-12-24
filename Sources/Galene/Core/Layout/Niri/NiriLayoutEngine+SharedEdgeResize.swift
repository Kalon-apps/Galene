// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

extension NiriLayoutEngine {
    func movableStackEdges(
        _ edges: ResizeEdge, of target: borrowing InteractiveResizeTarget, orientation: Monitor.Orientation
    ) -> (ResizeEdge, InteractiveResize.WindowBaseline?) {
        let window = target.window
        let column = target.column
        let workspaceId = target.workspaceId
        let stackEdges: ResizeEdge = orientation == .horizontal ? [.top, .bottom] : [.left, .right]
        let others = column.isTabbed
            ? [] : projectedWindows(in: column, workspaceId: workspaceId).filter { $0 !== window }
        guard !others.isEmpty else {
            let isAlone = singleWindowLayoutContext(
                in: workspaceId, excluding: projectionExclusions(in: workspaceId)
            )?.container === column
            return (orientation == .vertical && isAlone ? edges : edges.subtracting(stackEdges), nil)
        }
        let low: ResizeEdge = orientation == .horizontal ? .bottom : .left
        let high: ResizeEdge = orientation == .horizontal ? .top : .right
        guard let position = stackRange(of: window, orientation: orientation) else { return (edges, nil) }
        let ranges = others.compactMap { other in
            stackRange(of: other, orientation: orientation).map { (window: other, range: $0) }
        }
        let below = ranges.filter { $0.range.lowerBound < position.lowerBound }
            .max { $0.range.lowerBound < $1.range.lowerBound }
        let above = ranges.filter { $0.range.lowerBound > position.lowerBound }
            .min { $0.range.lowerBound < $1.range.lowerBound }
        let usesLow = edges.contains(low) ? below != nil : above == nil
        guard let neighbour = usesLow ? below : above,
              let own = stackSpan(of: window, range: position, orientation: orientation),
              let other = stackSpan(of: neighbour.window, range: neighbour.range, orientation: orientation)
        else { return (edges.subtracting(stackEdges), nil) }
        return (
            edges.subtracting(stackEdges).union(usesLow ? low : high),
            .shared(own, neighbour: other)
        )
    }

    func resizeSharedEdge(
        of window: NiriWindow, in column: NiriContainer, context: ResizeUpdateContext
    ) -> Bool {
        guard case let .shared(own, neighbour)? = context.resize.originalWindowBaseline,
              let other = column.windowNodes.first(where: { $0.id == neighbour.windowId })
        else { return false }
        let horizontal = context.resize.orientation == .horizontal
        let travel = horizontal ? context.delta.y : context.delta.x
        let movesLow = context.resize.edges.contains(horizontal ? .bottom : .left)
        let total = own.length + neighbour.length
        let lower = max(own.limits.lowerBound, total - neighbour.limits.upperBound)
        let upper = min(own.limits.upperBound, total - neighbour.limits.lowerBound)
        guard lower <= upper else { return false }
        let length = (own.length + (movesLow ? -travel : travel)).clamped(to: lower ... upper)
        let size = own.resized(to: length)
        let otherSize = neighbour.resized(to: total - length)
        if horizontal {
            window.height = size
            other.height = otherSize
        } else {
            window.windowWidth = size
            other.windowWidth = otherSize
        }
        return true
    }

    private func stackRange(of window: NiriWindow, orientation: Monitor.Orientation) -> ClosedRange<CGFloat>? {
        guard let frame = window.frame ?? window.renderedFrame else { return nil }
        return orientation == .horizontal ? frame.minY ... frame.maxY : frame.minX ... frame.maxX
    }

    private func stackSpan(
        of window: NiriWindow, range: ClosedRange<CGFloat>, orientation: Monitor.Orientation
    ) -> InteractiveResize.StackSpan? {
        let length = range.upperBound - range.lowerBound
        guard length > 0 else { return nil }
        let constraints = window.constraints.normalized()
        let horizontal = orientation == .horizontal
        let size = horizontal ? window.height : window.windowWidth
        let smallest = horizontal ? constraints.minSize.height : constraints.minSize.width
        let share = size.weight > 0 ? resizeConfiguration.minWindowWeight * length / size.weight : 1
        let largest: CGFloat = horizontal
            ? (constraints.hasMaxHeight ? constraints.maxSize.height : .infinity)
            : (constraints.hasMaxWidth ? constraints.maxSize.width : .infinity)
        return .init(
            windowId: window.id, size: size, length: length,
            limits: min(length, max(smallest, share)) ... max(length, largest)
        )
    }
}
