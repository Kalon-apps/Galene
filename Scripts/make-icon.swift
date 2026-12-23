// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM
//
// Draws the app icon: three tiles standing still on a calm sea.
//   swift Scripts/make-icon.swift           writes Resources/AppIcon.icns and docs/icon.png

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let parts = [16, 8, 0].map { CGFloat(hex >> $0 & 0xFF) / 255 }
    return CGColor(colorSpace: space, components: parts + [alpha])!
}

/// All lengths are parts of the whole picture, with the origin at the bottom left.
func icon(pixels: Int) -> CGImage {
    let side = CGFloat(pixels)
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let small = pixels <= 32
    // Edges on whole pixels keep a small icon sharp.
    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        let left = (x * side).rounded(), bottom = (y * side).rounded()
        return CGRect(
            x: left, y: bottom,
            width: ((x + width) * side).rounded() - left, height: ((y + height) * side).rounded() - bottom
        )
    }
    func fade(_ colors: [CGColor], from top: CGFloat, to bottom: CGFloat) {
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: top * side), end: CGPoint(x: 0, y: bottom * side), options: []
        )
    }

    let margin: CGFloat = small ? 0.0625 : 0.098
    let body = rect(margin, margin, 1 - 2 * margin, 1 - 2 * margin)
    context.addPath(CGPath(
        roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil
    ))
    context.clip()

    let horizon: CGFloat = 0.375
    fade([color(0xF6D9B8), color(0xF3ECDF)], from: 1 - margin, to: horizon)
    let sea = rect(0, 0, 1, horizon)
    context.saveGState()
    context.clip(to: sea)
    fade([color(0x3E8E96), color(0x1B4A5E)], from: horizon, to: margin)
    context.restoreGState()

    let gap: CGFloat = small ? 0.0625 : 0.034
    let left: CGFloat = small ? 0.1875 : 0.215
    let width = 1 - 2 * left
    let tall = (width - gap) * 0.5
    let height: CGFloat = 0.4
    let tiles: [(CGRect, CGColor)] = [
        (rect(left, horizon, tall, height), color(0x1F5C6E)),
        (rect(left + tall + gap, horizon, width - tall - gap, height * 0.46), color(0xE08A5B)),
        (
            rect(left + tall + gap, horizon + height * 0.46 + gap, width - tall - gap, height * 0.54 - gap),
            color(0x3E8E96)
        )
    ]
    let round = small ? 0 : side * 0.022
    for (tile, fill) in tiles {
        context.setFillColor(fill)
        context.addPath(CGPath(roundedRect: tile, cornerWidth: round, cornerHeight: round, transform: nil))
        context.fillPath()
    }
    if !small {
        // The water is so calm that the lowest tiles are mirrored in it, only paler and shorter.
        context.clip(to: sea)
        for (tile, fill) in tiles.prefix(2) {
            for line in 0 ..< 3 {
                let depth = 0.022 + CGFloat(line) * 0.05
                let inset = tile.width * CGFloat(line) * 0.13
                context.setFillColor(fill.copy(alpha: 0.75 - CGFloat(line) * 0.2)!)
                let band = CGRect(
                    x: tile.minX + inset, y: (horizon - depth - 0.026) * side, width: tile.width - 2 * inset,
                    height: 0.026 * side
                )
                context.addPath(CGPath(
                    roundedRect: band, cornerWidth: band.height / 2, cornerHeight: band.height / 2, transform: nil
                ))
                context.fillPath()
            }
        }
    }
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, image, nil)
    guard CGImageDestinationFinalize(file) else { fatalError("Could not write \(url.path)") }
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for points in [16, 32, 128, 256, 512] {
    write(icon(pixels: points), to: set.appendingPathComponent("icon_\(points)x\(points).png"))
    write(icon(pixels: points * 2), to: set.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
write(icon(pixels: 256), to: root.appendingPathComponent("docs/icon.png"))
let maker = try Process.run(
    URL(fileURLWithPath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", set.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
)
maker.waitUntilExit()
exit(maker.terminationStatus)
