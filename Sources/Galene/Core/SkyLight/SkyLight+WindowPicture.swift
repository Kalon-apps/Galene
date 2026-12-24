// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension SkyLight {
    func windowPictureDeferred(for token: WindowToken) async throws -> CGImage? {
        try Task.checkCancellation()
        guard let wid = UInt32(exactly: token.windowId), wid != 0,
              let connection = windowInfoConnection(),
              let captureWindowList = surfaces.captureWindowList
        else { return nil }
        return try await connection.perform { [
            windowQueryWindows = queries.windowQueryWindows,
            windowQueryResultCopyWindows = queries.windowQueryResultCopyWindows,
            windowIteratorAdvance = queries.windowIteratorAdvance,
            windowIteratorGetWindowID = queries.windowIteratorGetWindowID,
            windowIteratorGetPID = queries.windowIteratorGetPID
        ] cid in
            guard let query = windowQueryWindows(cid, [NSNumber(value: wid)] as CFArray, 0)?.takeRetainedValue(),
                  let iterator = windowQueryResultCopyWindows(query)?.takeRetainedValue(),
                  windowIteratorAdvance(iterator),
                  windowIteratorGetWindowID(iterator) == wid,
                  windowIteratorGetPID(iterator) == token.pid
            else { return nil }
            var windowId = wid
            let fullBackingCaptureOptions: UInt32 = (1 << 11) | (1 << 15)
            guard let images = captureWindowList(cid, &windowId, 1, fullBackingCaptureOptions)?.takeRetainedValue()
            else { return nil }
            return Self.firstCapturedImage(in: images)
        }
    }

    func windowStillDeferred(for token: WindowToken, detail: OverviewStill.Detail) async throws -> OverviewStill? {
        try Task.checkCancellation()
        guard let wid = UInt32(exactly: token.windowId), wid != 0,
              let connection = windowInfoConnection(),
              let captureWindowList = surfaces.captureWindowList
        else { return nil }
        return try await connection.perform { [queries] cid in
            guard let query = queries.windowQueryWindows(cid, [NSNumber(value: wid)] as CFArray, 0)?
                .takeRetainedValue(),
                let iterator = queries.windowQueryResultCopyWindows(query)?.takeRetainedValue(),
                queries.windowIteratorAdvance(iterator),
                queries.windowIteratorGetWindowID(iterator) == wid,
                queries.windowIteratorGetPID(iterator) == token.pid
            else { return nil }
            let size = queries.windowIteratorGetBounds(iterator).size
            let corners = Self.cornerSample(
                resolved: queries.windowIteratorGetResolvedCornerRadii?(iterator, 0)?.takeRetainedValue(),
                raw: queries.windowIteratorGetCornerRadii(iterator, 0)?.takeRetainedValue(), observedSize: size
            )
            var windowId = wid
            guard size.hasFinitePositiveDimensions(),
                  let images = captureWindowList(cid, &windowId, 1, detail.captureOptions)?.takeRetainedValue(),
                  let image = Self.firstCapturedImage(in: images)
            else { return nil }
            return OverviewStill(image: image, size: size, cornerRadius: corners?.radii.topLeft)
        }
    }
}
