// SPDX-License-Identifier: GPL-2.0-only

import CoreGraphics
import Foundation

/// Takes the pictures. One picture of many windows costs as much as one of a single window, so the
/// windows are photographed together and cut out, and everything is taken at the same time.
extension OpeningStage.Pictures {
    init?(of scene: OpeningStage.Scene, scale: CGFloat, capture: @escaping @Sendable ([UInt32]) -> CGImage?) {
        let open = scene.tilesInTheOpen
        let hidden = scene.tiles.filter { !open.contains($0) }
        let ids = open.compactMap { UInt32(exactly: $0.token.windowId) }
        let jobs = [scene.backdrop, ids] + hidden.compactMap { UInt32(exactly: $0.token.windowId).map { [$0] } }
        let results = Self.takeAll(jobs, capture)
        guard let backdrop = results[0] else { return nil }

        var tiles = results[1].flatMap { Self.cut(open, from: $0, scale: scale) } ?? [:]
        if tiles.count < open.count {
            // The picture of them all is missing or not as expected: slower, but each by itself.
            let single = Self.takeAll(ids.map { [$0] }, capture)
            for (tile, image) in zip(open, single) { tiles[tile.token] = image }
        }
        for (tile, image) in zip(hidden, results.dropFirst(2)) { tiles[tile.token] = image }
        // Without a picture of every window the cover would show a hole.
        guard tiles.count == scene.tiles.count else { return nil }
        self.init(backdrop: backdrop, tiles: tiles)
    }

    /// Nil when the picture has another size than these windows together: the parts would be wrong.
    private static func cut(
        _ tiles: [OpeningStage.Tile], from picture: CGImage, scale: CGFloat
    ) -> [WindowToken: CGImage]? {
        let all = tiles.dropFirst().reduce(tiles.first?.frame ?? .zero) { $0.union($1.frame) }
        guard abs(CGFloat(picture.width) - all.width * scale) <= 1,
              abs(CGFloat(picture.height) - all.height * scale) <= 1
        else { return nil }
        return tiles.reduce(into: [:]) { parts, tile in
            parts[tile.token] = picture.cropping(to: CGRect(
                x: (tile.frame.minX - all.minX) * scale, y: (all.maxY - tile.frame.maxY) * scale,
                width: tile.frame.width * scale, height: tile.frame.height * scale
            ))
        }
    }

    private static func takeAll(
        _ jobs: [[UInt32]], _ capture: @escaping @Sendable ([UInt32]) -> CGImage?
    ) -> [CGImage?] {
        let results = Results(count: jobs.count)
        DispatchQueue.concurrentPerform(iterations: jobs.count) { index in
            if !jobs[index].isEmpty { results.set(index, capture(jobs[index])) }
        }
        return results.all
    }

    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var images: [CGImage?]
        init(count: Int) { images = Array(repeating: nil, count: count) }
        func set(_ index: Int, _ image: CGImage?) { lock.withLock { images[index] = image } }
        var all: [CGImage?] { lock.withLock { images } }
    }
}
