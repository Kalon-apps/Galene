// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import Metal
@testable import OmniWM
import QuartzCore
import XCTest

/// Films the animation into memory, 120 pictures a second, and looks at every one of them.
/// The wallpaper is white and the windows are dark: the worst case for a flash.
@MainActor
final class OpeningStageLayersTests: XCTestCase {
    private static let screen = CGRect(x: 0, y: 0, width: 300, height: 180)
    private static let gap: CGFloat = 6
    private let one = WindowToken(pid: 1, windowId: 1), two = WindowToken(pid: 2, windowId: 2)
    private let three = WindowToken(pid: 3, windowId: 3)
    private let whole = CGRect(x: 6, y: 6, width: 288, height: 168)
    private let left = CGRect(x: 6, y: 6, width: 141, height: 168)
    private let right = CGRect(x: 153, y: 6, width: 141, height: 168)

    /// A dark window with a mark in its top left corner. `plain` is one that has not drawn itself yet.
    private func picture(_ size: CGSize, red: CGFloat = 0.1, plain: CGFloat? = nil) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: plain ?? red, green: plain ?? 0.1, blue: plain ?? 0.1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        if plain == nil {
            context.setFillColor(red: red, green: 0.1, blue: 0.5, alpha: 1)
            context.fill(CGRect(x: 0, y: size.height - 40, width: 40, height: 40))
        }
        return context.makeImage()!
    }

    private func layers(_ tiles: [(WindowToken, CGRect)], picture own: CGImage? = nil) throws -> OpeningStageLayers {
        let layers = OpeningStageLayers(
            scene: .init(
                workspaceId: WorkspaceDescriptor.ID(), displayId: 1, frame: Self.screen,
                tiles: tiles.map { .init(token: $0.0, frame: $0.1) }
            ),
            pictures: .init(
                backdrop: picture(Self.screen.size, plain: 1),
                tiles: Dictionary(uniqueKeysWithValues: tiles.map { ($0.0, own ?? picture($0.1.size)) })
            ),
            scale: 1
        )
        try watch(layers)
        return layers
    }

    private struct Film {
        let frames: [[UInt8]]
        let width: Int, height: Int

        func pixel(_ frame: Int, _ x: CGFloat, _ y: CGFloat) -> [UInt8] {
            let start = (Int(y) * width + Int(x)) * 4
            return [frames[frame][start + 2], frames[frame][start + 1], frames[frame][start]]
        }

        /// How much of these places is bright, as a share of the screen, in the worst picture.
        func brightest(in places: [CGRect]) -> Double {
            frames.map { frame in
                var bright = 0
                for y in 0 ..< height {
                    for x in 0 ..< width where frame[(y * width + x) * 4 + 1] > 110 {
                        let point = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                        if places.contains(where: { $0.insetBy(dx: 1, dy: 1).contains(point) }) { bright += 1 }
                    }
                }
                return Double(bright) / Double(width * height)
            }.max() ?? 0
        }
    }

    private var camera: (CARenderer, MTLTexture, MTLCommandQueue)?

    /// Before anything moves: Core Animation throws away the animations of layers that nobody draws.
    private func watch(_ layers: OpeningStageLayers) throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let width = Int(Self.screen.width), height = Int(Self.screen.height)
        let kind = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        kind.usage = [.renderTarget, .shaderRead]
        kind.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: kind))
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = layers.root
        renderer.bounds = Self.screen
        CATransaction.flush()
        camera = (renderer, texture, queue)
    }

    private func film(_ seconds: Double = 0.4, every: Double = 1 / 120) throws -> Film {
        let (renderer, texture, queue) = try XCTUnwrap(camera)
        let width = Int(Self.screen.width), height = Int(Self.screen.height)
        CATransaction.flush()
        let start = CACurrentMediaTime()
        var frames: [[UInt8]] = []
        for step in 0 ... Int(seconds / every) {
            renderer.beginFrame(atTime: start + Double(step) * every, timeStamp: nil)
            renderer.addUpdate(Self.screen)
            renderer.render()
            renderer.endFrame()
            let wait = try XCTUnwrap(queue.makeCommandBuffer())
            wait.commit()
            wait.waitUntilCompleted()
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            texture.getBytes(
                &pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0
            )
            frames.append(pixels)
        }
        return Film(frames: frames, width: width, height: height)
    }

    private func move(
        _ layers: OpeningStageLayers, _ moves: [WindowToken: (CGRect, CGRect)], leaving: Set<WindowToken> = [], places: [CGRect]? = nil
    ) {
        layers.glide(
            moves.mapValues { .init(from: $0.0, to: $0.1) }, leaving: leaving, places: places ?? moves.values.map(\.1), duration: OpeningStage.glide
        ) {}
    }

    func testTheCoverLooksLikeTheScreen() throws {
        _ = try layers([(one, left), (two, right)])
        let film = try film(0)
        XCTAssertGreaterThan(film.pixel(0, 149, 90)[1], 120, "the gap")
        XCTAssertEqual(film.pixel(0, 20, 165)[2], 128, "the mark is at the top left")
        XCTAssertLessThan(film.pixel(0, 20, 20)[2], 40)
    }

    func testNoFlashWhenAWindowOpens() throws {
        let layers = try layers([(one, whole)]), place = CGRect(x: 60, y: 60, width: 120, height: 80)
        layers.add(two, picture(place.size), at: place, appears: false)
        move(layers, [one: (whole, left), two: (place, right)])
        layers.redraw(two, as: picture(right.size, plain: 1))
        let film = try film()
        XCTAssertEqual(film.brightest(in: [left, right]), 0)
        XCTAssertLessThan(film.pixel(0, 149, 90)[1], 60)
        XCTAssertGreaterThan(film.pixel(film.frames.count - 1, 149, 90)[1], 120, "the new gap shows the wallpaper")
    }

    /// The shadows of macOS, from a film: how much darker the wallpaper is this far from a window.
    func testShadowsLookLikeThoseOfTheSystemAlsoOnTheWay() throws {
        let window = CGRect(x: 60, y: 60, width: 180, height: 80), wide = CGRect(x: 60, y: 60, width: 200, height: 80)
        for moves in [false, true] {
            let layers = try layers([(one, window), (two, CGRect(x: 0, y: 160, width: 300, height: 20))])
            if moves { move(layers, [one: (window, wide)], places: [wide, CGRect(x: 0, y: 160, width: 300, height: 20)]) }
            let film = try film(moves ? 0.4 : 0), last = film.frames.count - 1
            func dark(_ x: CGFloat, _ y: CGFloat) -> Double { 1 - Double(film.pixel(last, x, y)[1]) / 255 }
            XCTAssertEqual(dark(56, 100), 0.13, accuracy: 0.03, "left")
            XCTAssertEqual(dark(53, 100), 0.06, accuracy: 0.03)
            XCTAssertEqual(dark(150, 56), 0.185, accuracy: 0.03, "below")
            XCTAssertEqual(dark(150, 53), 0.131, accuracy: 0.03)
            XCTAssertEqual(dark(150, 143), 0.069, accuracy: 0.03, "above")
        }
    }

    func testRoundCornersStayRound() throws {
        let size = CGSize(width: 141, height: 168), context = CGContext(
            data: nil, width: 141, height: 168, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        XCTAssertEqual(Look.corner(of: context.makeImage()!), 20, accuracy: 3.5)
        XCTAssertEqual(Look.corner(of: picture(size)), 0)
    }

    func testNoFlashWhenAWindowCloses() throws {
        let layers = try layers([(one, left), (two, right)])
        move(layers, [one: (left, whole)], leaving: [two])
        XCTAssertEqual(try film().brightest(in: [left, right]), 0)
    }

    func testNoFlashWhenWindowsSwap() throws {
        let layers = try layers([(one, left), (two, right)])
        move(layers, [one: (left, right), two: (right, left)])
        XCTAssertEqual(try film().brightest(in: [left, right]), 0)
    }

    func testTheLastWindowFadesAway() throws {
        let layers = try layers([(one, whole)])
        move(layers, [:], leaving: [one])
        let film = try film()
        XCTAssertLessThan(film.pixel(0, 150, 90)[1], 60)
        XCTAssertGreaterThan(film.pixel(film.frames.count - 1, 150, 90)[1], 245)
    }

    /// Many layouts: a tile is split and the new window comes from anywhere; then the same backwards.
    func testNoFlashInAnyLayout() throws {
        var dice = Dice(state: 7)
        for round in 0 ..< 24 {
            var tiles = [whole]
            for _ in 0 ..< Int.random(in: 0 ... 3, using: &dice) {
                let parts = split(tiles.removeLast())
                tiles += [parts.0, parts.1]
            }
            let tokens = tiles.indices.map { WindowToken(pid: 9, windowId: $0 + 10) }
            let old = tiles.removeLast(), parts = split(old)
            let layers = try layers(Array(zip(tokens, tiles + [old])))
            if round.isMultiple(of: 2) {
                let place = CGRect(
                    x: .random(in: 0 ... 150, using: &dice), y: .random(in: 0 ... 80, using: &dice), width: 120, height: 80
                ).integral
                layers.add(two, picture(place.size), at: place, appears: false)
                move(layers, [tokens.last!: (old, parts.0), two: (place, parts.1)], places: tiles + [parts.0, parts.1])
            } else if let neighbour = tokens.dropLast().last, let place = tiles.last {
                move(layers, [neighbour: (place, place.union(old))], leaving: [tokens.last!], places: tiles.dropLast() + [place.union(old)])
            }
            let film = try film(0.4, every: 1 / 40)
            XCTAssertEqual(film.brightest(in: tiles + [parts.0, parts.1]), 0, "layout \(round)")
        }
    }

    private func split(_ tile: CGRect) -> (CGRect, CGRect) {
        let gap = Self.gap
        if tile.width >= tile.height {
            let half = ((tile.width - gap) / 2).rounded()
            return (
                CGRect(x: tile.minX, y: tile.minY, width: half, height: tile.height),
                CGRect(x: tile.minX + half + gap, y: tile.minY, width: tile.width - half - gap, height: tile.height)
            )
        }
        let half = ((tile.height - gap) / 2).rounded()
        return (
            CGRect(x: tile.minX, y: tile.minY + half + gap, width: tile.width, height: tile.height - half - gap),
            CGRect(x: tile.minX, y: tile.minY, width: tile.width, height: half)
        )
    }

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 31)
        }
    }

    // MARK: how it moves

    /// Where the right edge of the first window is in each picture: its red is stronger than that of the rest.
    private func edges(_ film: Film, y: CGFloat = 60) -> [Int] {
        film.frames.indices.map { frame in
            (0 ..< film.width).last { film.pixel(frame, CGFloat($0), y)[0] > 100 } ?? 0
        }
    }

    private func redLayers(_ place: CGRect? = nil) throws -> OpeningStageLayers {
        let layers = OpeningStageLayers(
            scene: .init(
                workspaceId: WorkspaceDescriptor.ID(), displayId: 1, frame: Self.screen,
                tiles: [.init(token: one, frame: place ?? left)] + (place == nil ? [.init(token: two, frame: right)] : [])
            ),
            pictures: .init(
                backdrop: picture(Self.screen.size, plain: 0),
                tiles: [one: picture((place ?? left).size, red: 0.8), two: picture(right.size)]
            ), scale: 1
        )
        try watch(layers)
        return layers
    }

    func testItStartsGentlyNeverTurnsBackAndArrives() throws {
        let layers = try redLayers()
        move(layers, [one: (left, whole)], leaving: [two])
        let edges = try edges(film()), steps = zip(edges.dropFirst(), edges).map { $0 - $1 }
        XCTAssertLessThanOrEqual(abs(edges[0] - 146), 2)
        XCTAssertLessThan(steps[0], 10, "the first step is a small one")
        XCTAssertGreaterThanOrEqual(steps.min() ?? -1, 0)
        XCTAssertEqual(edges.last, 293)
    }

    func testATurnOnTheWayHasNoJump() async throws {
        let layers = try redLayers()
        move(layers, [one: (left, whole)], leaving: [two])
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(80))
        move(layers, [one: (whole, left)])
        let edges = try edges(film(0.45)), steps = zip(edges.dropFirst(), edges).map { $0 - $1 }
        XCTAssertGreaterThan(edges[0], 160, "it goes on from where it is")
        XCTAssertGreaterThan(steps[0], 0, "and with the speed it had")
        XCTAssertLessThan(steps.map(abs).max() ?? 99, 24)
        XCTAssertLessThanOrEqual(abs((edges.last ?? 0) - 146), 1)
    }

    func testPicturesAreCutAndNotStretched() throws {
        let layers = try layers([(one, whole)])
        move(layers, [one: (whole, left)])
        let film = try film(), last = film.frames.count - 1
        XCTAssertEqual(film.pixel(last, 44, 140)[2], 128, "the mark is as wide as before")
        XCTAssertLessThan(film.pixel(last, 48, 140)[2], 40)
    }

    /// The finished window is what is seen growing, from the very first picture.
    func testAWindowThatGrowsShowsItsNewSelfAtOnce() throws {
        let layers = try redLayers()
        move(layers, [one: (left, whole)], leaving: [two])
        layers.redraw(one, as: picture(whole.size, red: 0.6))
        let film = try film()
        for frame in film.frames.indices {
            XCTAssertEqual(Double(film.pixel(frame, 100, 60)[0]), 153, accuracy: 3, "picture \(frame)")
        }
        let edge = edges(film)
        XCTAssertEqual(Double(film.pixel(10, CGFloat(edge[10] - 3), 60)[0]), 153, accuracy: 3, "up to its moving edge")
    }

    /// Its new self is too small at first: the edge would be seen in the middle.
    func testAWindowThatShrinksShowsItsNewSelfWhenItHasNearlyArrived() throws {
        let layers = try redLayers(whole)
        move(layers, [one: (whole, left)])
        layers.redraw(one, as: picture(left.size, red: 0.6))
        let film = try film()
        XCTAssertEqual(Double(film.pixel(6, 100, 60)[0]), 204, accuracy: 3)
        XCTAssertEqual(Double(film.pixel(film.frames.count - 1, 100, 60)[0]), 153, accuracy: 3)
    }

    /// Until then its own edge is drawn out, not a plain area.
    func testAWindowThatGrowsWithoutANewPictureIsContinued() throws {
        let context = CGContext(
            data: nil, width: 141, height: 168, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        for (height, red) in [(0, 0.2), (84, 0.8)] {
            context.setFillColor(red: red, green: 0.1, blue: 0.1, alpha: 1)
            context.fill(CGRect(x: 0, y: height, width: 141, height: 84))
        }
        let layers = try layers([(one, left)], picture: context.makeImage()!)
        move(layers, [one: (left, whole)])
        let film = try film(), last = film.frames.count - 1
        XCTAssertEqual(Double(film.pixel(last, 220, 30)[0]), 51, accuracy: 3)
        XCTAssertEqual(Double(film.pixel(last, 220, 150)[0]), 204, accuracy: 3)
    }

    /// A line at the edge stays one line: it must not be drawn out over the new part.
    func testLinesAtTheEdgeDoNotBecomeStripes() throws {
        let context = CGContext(
            data: nil, width: 141, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 141, height: 80))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        for line in stride(from: 5, to: 141, by: 20) { context.fill(CGRect(x: line, y: 0, width: 1, height: 80)) }
        for line in stride(from: 5, to: 80, by: 20) { context.fill(CGRect(x: 0, y: line, width: 141, height: 1)) }
        let layers = try layers([(one, CGRect(x: 6, y: 94, width: 141, height: 80))], picture: context.makeImage()!)
        move(layers, [one: (CGRect(x: 6, y: 94, width: 141, height: 80), whole)])
        let film = try film(), last = film.frames.count - 1
        let new = (15 ..< 85).map { film.pixel(last, 60, CGFloat($0))[0] } + (155 ..< 285).map { film.pixel(last, CGFloat($0), 130)[0] }
        XCTAssertLessThan(Int(new.max() ?? 255) - Int(new.min() ?? 0), 40)
        XCTAssertGreaterThan(new.min() ?? 0, 20, "and it is not empty")
    }

    func testTheTopOfAWindowThatGrowsStaysAsItIs() throws {
        let low = CGRect(x: 6, y: 94, width: 288, height: 80)
        let layers = try layers([(one, low)])
        move(layers, [one: (low, whole)])
        let film = try film(), last = film.frames.count - 1
        XCTAssertEqual(film.pixel(last, 20, 138)[2], 128, "the mark is as high as before")
        XCTAssertLessThan(film.pixel(last, 20, 130)[2], 40)
        XCTAssertLessThan(film.pixel(last, 20, 20)[2], 40)
    }

    func testAFreshPictureReplacesTheOldOneButAnEmptyOneDoesNot() throws {
        let layers = try layers([(one, whole)])
        move(layers, [one: (whole, left)])
        layers.redraw(one, as: picture(left.size, plain: 1))
        XCTAssertLessThan(try film(0.3).pixel(36, 100, 60)[0], 60)
        layers.redraw(one, as: picture(left.size, red: 0.8))
        XCTAssertGreaterThan(try film(0.3).pixel(36, 100, 60)[0], 180)
    }

    func testAWindowWithoutAPictureComesWhenItHasDrawnItself() throws {
        let layers = try layers([(one, whole)])
        layers.add(two, picture(right.size, plain: 1), at: right, appears: false)
        move(layers, [one: (whole, left)], places: [left, right])
        XCTAssertEqual(try film(0.1).brightest(in: [right]), 0)
        layers.redraw(two, as: picture(right.size, red: 0.8))
        XCTAssertGreaterThan(try film(0.3).pixel(36, 220, 60)[0], 180)
    }
}
