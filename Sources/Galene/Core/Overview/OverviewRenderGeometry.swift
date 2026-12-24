// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import CoreText
import Foundation

enum OverviewRenderGeometry {
    private static let pictureTolerance: CGFloat = 0.2

    static func shouldRender(frame: CGRect, visibleContentRect: CGRect) -> Bool {
        frame.intersects(visibleContentRect.insetBy(dx: -8, dy: -8))
    }

    static func sectionCullingFrame(_ section: OverviewWorkspaceSection) -> CGRect {
        section.windows.reduce(section.sectionFrame.union(section.labelFrame)) { $0.union($1.overviewFrame) }
    }

    static func pictureFrame(size: CGSize, in tile: CGRect) -> CGRect? {
        guard size.width > 0, size.height > 0, tile.width > 0, tile.height > 0,
              abs(size.width - tile.width) <= tile.width * pictureTolerance,
              abs(size.height - tile.height) <= tile.height * pictureTolerance
        else { return nil }
        return CGRect(x: tile.minX, y: tile.maxY - size.height, width: size.width, height: size.height)
    }

    static func aspectFitRect(contentSize: CGSize, in bounds: CGRect) -> CGRect {
        guard contentSize.width > 0, contentSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }

        let scale = min(bounds.width / contentSize.width, bounds.height / contentSize.height)
        let fittedSize = CGSize(width: contentSize.width * scale, height: contentSize.height * scale)
        return CGRect(
            x: bounds.minX + (bounds.width - fittedSize.width) / 2,
            y: bounds.minY + (bounds.height - fittedSize.height) / 2,
            width: fittedSize.width,
            height: fittedSize.height
        )
    }
}
