// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct NiriResizeStart {
    let columnId: NodeId
    let workspaceId: WorkspaceDescriptor.ID
    let viewOffset: CGFloat
    let activeColumnIndex: Int
    fileprivate let sizing: NiriContainerSizingState
    fileprivate let cachedSize: CGSize
    fileprivate let targetWidth: CGFloat?
    fileprivate let targetHeight: CGFloat?
    fileprivate let fittedWidth: CGFloat?
    fileprivate let fittedHeight: CGFloat?
    fileprivate let windowSizes: [NodeId: (height: WeightedSize, width: WeightedSize)]
    fileprivate let manualWidthColumnCount: Int?
    fileprivate let manualHeightColumnCount: Int?
    fileprivate let isShrunkToFit: Bool
}

extension NiriLayoutEngine {
    func resizeStart(
        for window: NiriWindow, in workspaceId: WorkspaceDescriptor.ID, viewport: ViewportState
    ) -> NiriResizeStart? {
        guard let column = window.parent as? NiriContainer else { return nil }
        let workspace = ensureState(for: workspaceId)
        return NiriResizeStart(
            columnId: column.id,
            workspaceId: workspaceId,
            viewOffset: viewport.viewOffset,
            activeColumnIndex: viewport.activeColumnIndex,
            sizing: containerSizingState(for: column),
            cachedSize: CGSize(width: column.cachedWidth, height: column.cachedHeight),
            targetWidth: column.targetWidth,
            targetHeight: column.targetHeight,
            fittedWidth: column.fittedWidth,
            fittedHeight: column.fittedHeight,
            windowSizes: Dictionary(uniqueKeysWithValues: column.windowNodes.map {
                ($0.id, (height: $0.height, width: $0.windowWidth))
            }),
            manualWidthColumnCount: workspace.manualWidthColumnCount,
            manualHeightColumnCount: workspace.manualHeightColumnCount,
            isShrunkToFit: workspace.shrinkToFitColumnIds.contains(column.id)
        )
    }

    @discardableResult
    func restoreSizes(from start: NiriResizeStart) -> Bool {
        guard let column = findNode(by: start.columnId, in: start.workspaceId) as? NiriContainer
        else { return false }
        applyContainerSizingState(start.sizing, to: column)
        column.cachedWidth = start.cachedSize.width
        column.cachedHeight = start.cachedSize.height
        column.targetWidth = start.targetWidth
        column.targetHeight = start.targetHeight
        column.fittedWidth = start.fittedWidth
        column.fittedHeight = start.fittedHeight
        for window in column.windowNodes {
            guard let sizes = start.windowSizes[window.id] else { continue }
            window.height = sizes.height
            window.windowWidth = sizes.width
        }
        let workspace = ensureState(for: start.workspaceId)
        workspace.manualWidthColumnCount = start.manualWidthColumnCount
        workspace.manualHeightColumnCount = start.manualHeightColumnCount
        if start.isShrunkToFit { workspace.shrinkToFitColumnIds.insert(column.id) }
        return true
    }
}
