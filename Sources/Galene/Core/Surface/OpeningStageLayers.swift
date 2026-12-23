// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import QuartzCore

/// The still picture of the screen: the wallpaper, and on it every window with the shadow macOS gives it.
@MainActor
final class OpeningStageLayers {
    let root = CALayer()
    private let origin: CGPoint
    private let scale: CGFloat

    init(scene: OpeningStage.Scene, pictures: OpeningStage.Pictures, scale: CGFloat) {
        origin = scene.frame.origin
        self.scale = scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = CGRect(origin: .zero, size: scene.frame.size)
        root.masksToBounds = true
        root.addSublayer(layer(root.frame, pictures.backdrop))
        for tile in scene.tiles {
            guard let picture = pictures.tiles[tile.token] else { continue }
            let window = layer(local(tile.frame), picture)
            giveShadow(window, corner: Look.corner(of: picture))
            root.addSublayer(window)
        }
        for place in scene.parked {
            let window = layer(local(place), nil)
            giveShadow(window, corner: 0)
            root.addSublayer(window)
        }
        CATransaction.commit()
    }

    /// Everywhere else the picture is gone at once.
    func fade(over places: [CGRect], _ duration: TimeInterval, completion: @escaping @MainActor () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated(completion) }
        let path = CGMutablePath(), mask = CAShapeLayer()
        places.forEach { path.addRect(local($0)) }
        mask.path = path
        root.mask = mask
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = Float(1)
        animation.toValue = Float(0)
        animation.duration = duration
        root.opacity = 0
        root.add(animation, forKey: "opacity")
        CATransaction.commit()
    }

    func clear() {
        root.sublayers = nil
    }

    private func layer(_ frame: CGRect, _ picture: CGImage?) -> CALayer {
        let layer = CALayer()
        layer.frame = frame
        layer.contentsScale = scale
        layer.contents = picture
        return layer
    }

    /// As macOS draws it, measured. Without it everything around the windows gets brighter at once.
    private func giveShadow(_ layer: CALayer, corner: CGFloat) {
        layer.shadowColor = CGColor(gray: 0, alpha: 1)
        layer.shadowOpacity = 0.42
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: -3)
        let radius = min(corner / scale, layer.bounds.width / 2, layer.bounds.height / 2)
        layer.shadowPath = CGPath(roundedRect: layer.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func local(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -origin.x, dy: -origin.y)
    }
}

/// What a picture looks like, without looking at all of it.
enum Look {
    /// One even colour, as in a window that has not drawn itself yet.
    static func isPlain(_ picture: CGImage) -> Bool {
        let side = 16
        guard let pixels = pixels(picture, side) else { return true }
        let bright = stride(from: 0, to: pixels.count, by: 4).map { pixel in
            (0 ..< 3).reduce(0) { $0 + Double(pixels[pixel + $1]) / 765 }
        }
        let mean = bright.reduce(0, +) / Double(bright.count)
        return bright.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(bright.count) < 0.0001
    }

    /// How round its corners are, in pixels: the first one on the diagonal that belongs to the window tells.
    static func corner(of picture: CGImage) -> CGFloat {
        let side = 40
        guard let part = picture.cropping(to: CGRect(x: 0, y: 0, width: side, height: side)),
              part.width == side, part.height == side, let pixels = pixels(part, side)
        else { return 0 }
        var first = 0
        while first < side - 1, pixels[(first * side + first) * 4 + 3] < 128 { first += 1 }
        return CGFloat(Double(first) / (1 - 0.5.squareRoot()))
    }

    private static func pixels(_ picture: CGImage, _ side: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }
}
