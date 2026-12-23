// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import QuartzCore

/// The moving pictures.
///
/// At the bottom lies the old screen, which never moves: wherever a window has left and none has come yet, its
/// colours stay and not the wallpaper, so nothing flashes. Only the gaps that stay show the wallpaper.
/// On top of it every window that moves is a box that changes its shape, and the picture in it goes along
/// while its new look blends in. All edges follow the same curve from the same moment, so the gaps between
/// them stay as they are.
@MainActor
final class OpeningStageLayers {
    let root = CALayer()
    /// What lies over what, from the bottom up.
    private static let old: CGFloat = -3, overOld: CGFloat = -2, standing: CGFloat = -1, going: CGFloat = 0
    private static let moving: CGFloat = 1, new: CGFloat = 2

    /// A window that moves: its shadow, and inside it the picture, always as large as the window.
    private struct Box {
        let layer = CALayer(), inside = CALayer()
    }

    private let origin: CGPoint
    private let scale: CGFloat
    /// The old screen, window by window.
    private var stills: [WindowToken: CALayer] = [:]
    private var boxes: [WindowToken: Box] = [:]
    /// Windows that have not drawn anything yet, and where they will be.
    private var waiting: [WindowToken: CGRect] = [:]
    private var count = 0
    /// The window in front slides over the others: a share of a step, from the back to the front.
    private let order: [WindowToken: CGFloat]
    /// The wallpaper once more, over the old windows, cut out to where no window will be.
    private let gaps: CALayer

    init(scene: OpeningStage.Scene, pictures: OpeningStage.Pictures, scale: CGFloat) {
        origin = scene.frame.origin
        self.scale = scale
        order = scene.tiles.enumerated().reduce(into: [:]) { $0[$1.element.token] = CGFloat($1.offset) / CGFloat(scene.tiles.count) }
        gaps = CALayer()
        without {
            root.frame = CGRect(origin: .zero, size: scene.frame.size)
            gaps.frame = root.frame
            gaps.contents = pictures.backdrop
            gaps.contentsScale = scale
            gaps.zPosition = Self.overOld
            root.masksToBounds = true
            root.addSublayer(still(pictures.backdrop, root.frame))
            for tile in scene.tiles {
                guard let picture = pictures.tiles[tile.token] else { continue }
                let layer = still(picture, local(tile.frame))
                giveShadow(layer, corner: Look.corner(of: picture))
                stills[tile.token] = layer
                root.addSublayer(layer)
            }
            for place in scene.parked {
                let layer = CALayer()
                layer.frame = local(place)
                layer.zPosition = Self.standing
                giveShadow(layer, corner: 0)
                root.addSublayer(layer)
            }
        }
    }

    /// A window that is new on the screen, where its app has put it.
    func add(_ token: WindowToken, _ picture: CGImage?, at frame: CGRect, appears: Bool) {
        guard let picture, !Look.isPlain(picture) else {
            waiting[token] = frame
            return
        }
        without {
            let box = box(token, picture, frame)
            if appears { animate(box.layer, "opacity", from: Float(0), to: Float(1), OpeningStage.redrawFade) }
        }
    }

    /// `places` are those of all windows when the movement is over.
    func glide(
        _ moves: [WindowToken: OpeningStage.Move], leaving: Set<WindowToken>, places: [CGRect], duration: TimeInterval,
        completion: @escaping @MainActor () -> Void
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated(completion) }
        // Also when nothing else moves, the end is reported after this time.
        animate(root, "speedOfNothing", from: 0, to: 0, duration)
        for (token, move) in moves {
            if waiting[token] != nil { waiting[token] = move.to }
            guard let box = boxes[token] ?? lift(token, from: move.from) else { continue }
            glide(box, to: local(move.to), duration)
        }
        showGaps(between: places)
        for (token, still) in stills where boxes[token] == nil && places.contains(where: { local($0) == still.frame }) {
            still.zPosition = Self.standing
        }
        for token in leaving {
            guard let layer = boxes[token]?.layer ?? stills[token] else { continue }
            layer.zPosition = Self.going
            // Those that take its place move over it. With nobody to do that, it fades.
            guard !Self.cover(layer.frame.offsetBy(dx: origin.x, dy: origin.y), moves.values.map(\.to)) else { continue }
            if layer !== stills[token] { stills[token]?.isHidden = true }
            let small = CATransform3DMakeScale(OpeningStage.endScale, OpeningStage.endScale, 1)
            animate(layer, "transform", from: CATransform3DIdentity, to: small, duration)
            animate(layer, "opacity", from: Float(1), to: Float(0), duration)
        }
        CATransaction.commit()
    }

    /// The window has drawn itself in its new size: this look blends in, wherever the movement is by now.
    func redraw(_ token: WindowToken, as picture: CGImage) {
        // An app that has only just begun shows an empty window. Better the old picture than a flash.
        if boxes[token] != nil, Look.isPlain(picture) { return }
        without {
            if let place = waiting.removeValue(forKey: token) {
                animate(box(token, picture, place).layer, "opacity", from: Float(0), to: Float(1), OpeningStage.redrawFade)
            } else if let inside = boxes[token]?.inside {
                let blend = CABasicAnimation(keyPath: "contents")
                blend.fromValue = inside.contents
                blend.toValue = picture
                blend.duration = OpeningStage.redrawFade
                inside.contents = picture
                inside.add(blend, forKey: "contents")
            }
        }
    }

    func clear() {
        root.sublayers = nil
        (stills, boxes, waiting) = ([:], [:], [:])
    }

    private static func cover(_ gone: CGRect, _ places: [CGRect]) -> Bool {
        let covered = places.map { $0.intersection(gone) }.filter { !$0.isNull }.reduce(0) { $0 + $1.width * $1.height }
        return covered >= gone.width * gone.height * 0.9
    }

    private func showGaps(between places: [CGRect]) {
        let windows = CGMutablePath()
        places.forEach { windows.addRect(local($0)) }
        let mask = CAShapeLayer()
        mask.frame = root.bounds
        mask.path = CGPath(rect: root.bounds, transform: nil).subtracting(windows, using: .winding)
        gaps.mask = mask
        if gaps.superlayer == nil { root.addSublayer(gaps) }
    }

    // MARK: boxes

    /// Takes a window out of the old screen, so that it can move over it.
    private func lift(_ token: WindowToken, from frame: CGRect) -> Box? {
        guard let contents = stills[token]?.contents else { return nil }
        let picture = contents as! CGImage // swiftlint:disable:this force_cast
        let box = box(token, picture, frame)
        box.layer.zPosition = Self.moving + (order[token] ?? 0)
        // Where it has been, only its colours stay: anything sharp would look like a second window.
        stills[token]?.contents = Look.soft(picture)
        return box
    }

    private func box(_ token: WindowToken, _ picture: CGImage, _ frame: CGRect) -> Box {
        let corner = Look.corner(of: picture), box = Box()
        box.layer.frame = local(frame)
        box.layer.zPosition = Self.new
        giveShadow(box.layer, corner: corner)
        // The size changes on the way, and the shadow with it.
        box.layer.shadowPath = nil
        box.inside.anchorPoint = .zero
        box.inside.bounds.size = frame.size
        box.inside.masksToBounds = true
        box.inside.cornerRadius = corner / scale
        box.inside.contents = picture
        box.layer.addSublayer(box.inside)
        root.addSublayer(box.layer)
        boxes[token] = box
        return box
    }

    private func still(_ picture: CGImage, _ frame: CGRect) -> CALayer {
        let layer = CALayer()
        layer.frame = frame
        layer.contentsScale = scale
        layer.contents = picture
        layer.zPosition = Self.old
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

    // MARK: movement

    private func without(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// Each glide adds what is left of the way to those still running, so one that is overtaken by the next
    /// keeps its speed and no window ever starts or stops with a jerk.
    private func glide(_ box: Box, to frame: CGRect, _ duration: TimeInterval) {
        let layer = box.layer, position = layer.position, size = layer.bounds.size
        layer.frame = frame
        box.inside.bounds.size = frame.size
        let way = CGPoint(x: position.x - layer.position.x, y: position.y - layer.position.y)
        let growth = CGSize(width: size.width - frame.width, height: size.height - frame.height)
        for (key, start, end) in [
            ("position", NSValue(point: way), NSValue(point: .zero)),
            ("bounds.size", NSValue(size: growth), NSValue(size: .zero))
        ] {
            let spring = spring(key, duration)
            spring.fromValue = start
            spring.toValue = end
            spring.isAdditive = true
            count += 1
            layer.add(spring, forKey: "\(key) \(count)")
            if key == "bounds.size" { box.inside.add(spring, forKey: "\(key) \(count)") }
        }
    }

    private func animate(_ layer: CALayer, _ key: String, from: Any, to: Any, _ duration: TimeInterval) {
        let spring = spring(key, duration)
        spring.fromValue = from
        spring.toValue = to
        if key != "speedOfNothing" { layer.setValue(to, forKeyPath: key) }
        layer.add(spring, forKey: key)
    }

    /// It starts gently, never swings, and has arrived to the pixel when `duration` is over.
    private func spring(_ key: String, _ duration: TimeInterval) -> CASpringAnimation {
        let spring = CASpringAnimation(keyPath: key), speed = OpeningStage.springEnd / duration
        spring.stiffness = speed * speed
        spring.damping = 2 * speed
        spring.duration = duration
        return spring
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

    /// A tiny, blurred copy.
    static func soft(_ picture: CGImage) -> CGImage? {
        let many = 128, few = 8, space = CGColorSpaceCreateDeviceRGB()
        guard let pixels = pixels(picture, many), let data = CFDataCreate(nil, pixels, pixels.count),
              let provider = CGDataProvider(data: data),
              let sample = CGImage(
                  width: many, height: many, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: many * 4, space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                  decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let context = CGContext(
                  data: nil, width: few, height: few, bitsPerComponent: 8, bytesPerRow: few * 4, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.interpolationQuality = .high
        // Without its rim: round corners and soft edges would let the wallpaper through.
        context.draw(sample, in: CGRect(x: 0, y: 0, width: few, height: few).insetBy(dx: -1, dy: -1))
        return context.makeImage()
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
