// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import Galene
import XCTest

/// Windows are photographed together and cut out: each must get its own part.
@MainActor
final class OpeningStagePicturesTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 100, height: 60)
    private let one = WindowToken(pid: 1, windowId: 1), two = WindowToken(pid: 2, windowId: 2)

    private func scene(_ tiles: [(WindowToken, CGRect)]) -> OpeningStage.Scene {
        .init(
            workspaceId: WorkspaceDescriptor.ID(), displayId: 1, frame: screen, backdrop: [90, 91],
            tiles: tiles.map { .init(token: $0.0, frame: $0.1) }
        )
    }

    /// Red on the left half, blue on the right, with a green stripe along the top.
    private nonisolated static func drawn(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: height - 4, width: width, height: 4))
        return context.makeImage()!
    }

    private func color(_ image: CGImage?, fromTop: Int) -> [UInt8]? {
        guard let image, let row = image.cropping(to: CGRect(x: image.width / 2, y: fromTop, width: 1, height: 1))
        else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.draw(row, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(pixel.prefix(3))
    }

    func testEachWindowGetsItsOwnPart() {
        let scene = scene([(one, CGRect(x: 10, y: 10, width: 40, height: 40)), (two, CGRect(x: 50, y: 10, width: 40, height: 40))])
        let pictures = OpeningStage.Pictures(of: scene, scale: 2) { ids in
            ids == [90, 91] ? Self.drawn(200, 120) : ids == [1, 2] ? Self.drawn(160, 80) : nil
        }
        XCTAssertEqual(pictures?.tiles[one]?.width, 80)
        XCTAssertEqual(color(pictures?.tiles[one], fromTop: 40), [255, 0, 0])
        XCTAssertEqual(color(pictures?.tiles[two], fromTop: 40), [0, 0, 255])
        XCTAssertEqual(color(pictures?.tiles[two], fromTop: 1), [0, 255, 0])
    }

    func testAWindowBehindAnotherOrPartlyOffScreenIsTakenByItself() {
        let front = CGRect(x: 30, y: 10, width: 20, height: 20)
        let overlapping = scene([(one, CGRect(x: 10, y: 10, width: 40, height: 40)), (two, front)])
        XCTAssertEqual(overlapping.tilesInTheOpen.map(\.token), [two])
        let halfOut = scene([(one, CGRect(x: 80, y: 10, width: 40, height: 40)), (two, front)])
        XCTAssertEqual(halfOut.tilesInTheOpen.map(\.token), [two])
        let pictures = OpeningStage.Pictures(of: overlapping, scale: 1) { ids in
            ids == [1] ? Self.drawn(40, 40) : ids == [2] ? Self.drawn(20, 20) : Self.drawn(100, 60)
        }
        XCTAssertEqual(pictures?.tiles[one]?.width, 40)
        XCTAssertEqual(pictures?.tiles[two]?.width, 20)
    }

    func testAMissingPictureMeansNoCover() {
        let scene = scene([(one, CGRect(x: 10, y: 10, width: 40, height: 40))])
        XCTAssertNil(OpeningStage.Pictures(of: scene, scale: 1) { $0 == [1] ? nil : Self.drawn(100, 60) })
        XCTAssertNil(OpeningStage.Pictures(of: scene, scale: 1) { $0 == [1] ? Self.drawn(40, 40) : nil })
    }

    func testAStrangePictureOfAllMeansOneByOne() {
        let scene = scene([(one, CGRect(x: 10, y: 10, width: 40, height: 40)), (two, CGRect(x: 50, y: 10, width: 40, height: 40))])
        let pictures = OpeningStage.Pictures(of: scene, scale: 1) { ids in
            ids == [90, 91] ? Self.drawn(100, 60) : ids.count == 2 ? Self.drawn(2, 40) : Self.drawn(40, 40)
        }
        XCTAssertEqual(pictures?.tiles[one]?.width, 40)
        XCTAssertEqual(pictures?.tiles[two]?.width, 40)
    }
}
