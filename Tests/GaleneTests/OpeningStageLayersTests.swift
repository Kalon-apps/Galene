// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import Galene
import Metal
import QuartzCore
import XCTest

/// Films the cover into memory, 120 pictures a second, and looks at every one of them.
/// The wallpaper is white and the windows are dark: the worst case for a flash.
@MainActor
final class OpeningStageLayersTests: XCTestCase {
    private static let screen = CGRect(x: 0, y: 0, width: 300, height: 180)
    private let one = WindowToken(pid: 1, windowId: 1), two = WindowToken(pid: 2, windowId: 2)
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
        let empty = [UInt8](repeating: 0, count: width * height * 4)
        for step in 0 ... Int(seconds / every) {
            // Else a picture that has gone would still be seen from the one before.
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: empty, bytesPerRow: width * 4
            )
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

    func testTheCoverLooksLikeTheScreen() throws {
        _ = try layers([(one, left), (two, right)])
        let film = try film(0)
        XCTAssertGreaterThan(film.pixel(0, 149, 90)[1], 120, "the gap")
        XCTAssertEqual(film.pixel(0, 20, 165)[2], 128, "the mark is at the top left")
        XCTAssertLessThan(film.pixel(0, 20, 20)[2], 40)
    }

    /// The shadows of macOS, from a film: how much darker the wallpaper is this far from a window.
    func testShadowsLookLikeThoseOfTheSystem() throws {
        _ = try layers([(one, CGRect(x: 60, y: 60, width: 180, height: 80))])
        let film = try film(0)
        func dark(_ x: CGFloat, _ y: CGFloat) -> Double { 1 - Double(film.pixel(0, x, y)[1]) / 255 }
        XCTAssertEqual(dark(56, 100), 0.13, accuracy: 0.03, "left")
        XCTAssertEqual(dark(53, 100), 0.06, accuracy: 0.03)
        XCTAssertEqual(dark(150, 56), 0.185, accuracy: 0.03, "below")
        XCTAssertEqual(dark(150, 53), 0.131, accuracy: 0.03)
        XCTAssertEqual(dark(150, 143), 0.069, accuracy: 0.03, "above")
    }

    /// The windows beside the new one begin to move at that moment, so nothing may lie over them.
    func testItFadesOverTheNewWindowAndIsGoneElsewhereAtOnce() throws {
        let layers = try layers([(one, whole)], picture: picture(whole.size, red: 0.8))
        layers.fade(over: [right], OpeningStage.fade) {}
        let film = try film(0.12), there = film.frames.indices.map { film.pixel($0, 220, 90)[0] }
        XCTAssertTrue(film.frames.indices.allSatisfy { film.pixel($0, 60, 90)[0] == 0 })
        XCTAssertGreaterThan(there[0], 180)
        XCTAssertEqual(there, there.sorted(by: >), "it never comes back")
        XCTAssertEqual(there.last, 0)
    }

    func testRoundCornersAreSeen() throws {
        let size = CGSize(width: 141, height: 168), context = CGContext(
            data: nil, width: 141, height: 168, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        XCTAssertEqual(Look.corner(of: context.makeImage()!), 20, accuracy: 3.5)
        XCTAssertEqual(Look.corner(of: picture(size)), 0)
    }
}
