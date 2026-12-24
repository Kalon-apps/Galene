// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct NiriResizeStart {
    let windowId: NodeId
    let columnId: NodeId
    let workspaceId: WorkspaceDescriptor.ID
    let viewOffset: CGFloat
    fileprivate let sizing: NiriContainerSizingState
    fileprivate let cachedSize: CGSize
    fileprivate let targetWidth: CGFloat?
    fileprivate let targetHeight: CGFloat?
    fileprivate let fittedWidth: CGFloat?
    fileprivate let fittedHeight: CGFloat?
    fileprivate let windowHeight: WeightedSize
    fileprivate let windowWidth: WeightedSize
    fileprivate let manualWidthColumnCount: Int?
    fileprivate let manualHeightColumnCount: Int?
    fileprivate let isShrunkToFit: Bool
}

extension NiriLayoutEngine {
    func resizeStart(
        for window: NiriWindow, in workspaceId: WorkspaceDescriptor.ID, viewOffset: CGFloat
    ) -> NiriResizeStart? {
        guard let column = window.parent as? NiriContainer else { return nil }
        let workspace = ensureState(for: workspaceId)
        return NiriResizeStart(
            windowId: window.id,
            columnId: column.id,
            workspaceId: workspaceId,
            viewOffset: viewOffset,
            sizing: containerSizingState(for: column),
            cachedSize: CGSize(width: column.cachedWidth, height: column.cachedHeight),
            targetWidth: column.targetWidth,
            targetHeight: column.targetHeight,
            fittedWidth: column.fittedWidth,
            fittedHeight: column.fittedHeight,
            windowHeight: window.height,
            windowWidth: window.windowWidth,
            manualWidthColumnCount: workspace.manualWidthColumnCount,
            manualHeightColumnCount: workspace.manualHeightColumnCount,
            isShrunkToFit: workspace.shrinkToFitColumnIds.contains(column.id)
        )
    }

    @discardableResult
    func restoreSizes(from start: NiriResizeStart) -> Bool {
        guard let window = findNode(by: start.windowId, in: start.workspaceId) as? NiriWindow,
              let column = window.parent as? NiriContainer, column.id == start.columnId
        else { return false }
        applyContainerSizingState(start.sizing, to: column)
        column.cachedWidth = start.cachedSize.width
        column.cachedHeight = start.cachedSize.height
        column.targetWidth = start.targetWidth
        column.targetHeight = start.targetHeight
        column.fittedWidth = start.fittedWidth
        column.fittedHeight = start.fittedHeight
        window.height = start.windowHeight
        window.windowWidth = start.windowWidth
        let workspace = ensureState(for: start.workspaceId)
        workspace.manualWidthColumnCount = start.manualWidthColumnCount
        workspace.manualHeightColumnCount = start.manualHeightColumnCount
        if start.isShrunkToFit { workspace.shrinkToFitColumnIds.insert(column.id) }
        return true
    }
}
