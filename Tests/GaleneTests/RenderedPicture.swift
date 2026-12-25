// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Metal
import QuartzCore
import XCTest

struct RenderedPicture {
    let image: CGImage
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        self.image = image
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        self.bytes = bytes
    }

    func pixel(x: Int, y: Int) -> (red: Int, green: Int, blue: Int, alpha: Int) {
        let offset = ((image.height - 1 - y) * image.width + x) * 4
        return (Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2]), Int(bytes[offset + 3]))
    }

    func largestDifference(from other: RenderedPicture, inset: Int = 0) -> Int {
        differences(from: other, inset: inset).max() ?? 0
    }

    func averageDifference(from other: RenderedPicture) -> Double {
        let all = differences(from: other, inset: 0)
        return Double(all.reduce(0, +)) / Double(all.count)
    }

    func extent(of color: CGColor) -> CGRect? {
        let wanted = (color.components ?? []).prefix(3).map { Int($0 * 255) }
        var found = CGRect.null
        for y in 0 ..< image.height {
            for x in 0 ..< image.width {
                let shown = pixel(x: x, y: y)
                if zip([shown.red, shown.green, shown.blue], wanted).allSatisfy({ abs($0 - $1) < 90 }) {
                    found = found.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return found.isNull ? nil : found
    }

    private func differences(from other: RenderedPicture, inset: Int) -> [Int] {
        guard image.width == other.image.width, image.height == other.image.height else { return [255] }
        var all: [Int] = []
        for y in inset ..< image.height - inset {
            for x in inset ..< image.width - inset {
                let offset = (y * image.width + x) * 4
                all.append((0 ..< 3).map { abs(Int(bytes[offset + $0]) - Int(other.bytes[offset + $0])) }.max() ?? 0)
            }
        }
        return all
    }
}

@MainActor
final class OffscreenRenderer {
    static let behind = CGColor(gray: 0, alpha: 1)

    private let size: CGSize
    private let queue: any MTLCommandQueue
    private let texture: any MTLTexture
    private let renderer: CARenderer
    private let host = CALayer()

    init(_ layer: CALayer, size: CGSize, behind: CGColor = OffscreenRenderer.behind) throws {
        self.size = size
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw MissingTestPrerequisite("A graphics processor is required")
        }
        self.queue = queue
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        renderer = CARenderer(mtlTexture: texture, options: [
            kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpaceCreateDeviceRGB()
        ])
        host.frame = CGRect(origin: .zero, size: size)
        host.backgroundColor = behind
        host.addSublayer(layer)
        renderer.layer = host
        renderer.bounds = host.frame
        CATransaction.flush()
    }

    func picture(at time: CFTimeInterval) throws -> RenderedPicture {
        let clear = MTLRenderPassDescriptor()
        clear.colorAttachments[0].texture = texture
        clear.colorAttachments[0].loadAction = .clear
        clear.colorAttachments[0].storeAction = .store
        let clearing = try XCTUnwrap(queue.makeCommandBuffer())
        try XCTUnwrap(clearing.makeRenderCommandEncoder(descriptor: clear)).endEncoding()
        clearing.commit()
        CATransaction.flush()
        renderer.beginFrame(atTime: time, timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let finished = try XCTUnwrap(queue.makeCommandBuffer())
        finished.commit()
        finished.waitUntilCompleted()
        let row = Int(size.width) * 4
        var pixels = [UInt8](repeating: 0, count: row * Int(size.height))
        texture.getBytes(
            &pixels, bytesPerRow: row,
            from: MTLRegionMake2D(0, 0, Int(size.width), Int(size.height)), mipmapLevel: 0
        )
        let upright = stride(from: pixels.count - row, through: 0, by: -row).flatMap { pixels[$0 ..< $0 + row] }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(upright) as CFData))
        let layout = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return try RenderedPicture(XCTUnwrap(CGImage(
            width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: layout),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )))
    }
}
