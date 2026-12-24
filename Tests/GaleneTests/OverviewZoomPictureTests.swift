// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import ImageIO
import Metal
import QuartzCore
import XCTest

@MainActor
final class OverviewZoomPictureTests: XCTestCase {
    func testAtTheStartTheOverviewIsTheScreen() throws {
        let screen = try MadeUpScreen()
        let shown = try screen.picture(progress: 0)
        XCTAssertLessThan(shown.largestDifference(from: try screen.itself(), inset: 1), 8)
        try screen.save(shown.image, as: "zoom-1.00")
    }

    func testWindowsAndWallpaperKeepTheirRatioInEveryPicture() throws {
        let screen = try MadeUpScreen()
        try screen.save(try screen.picture(progress: 1).image, as: "zoom-open")
        for (progress, name) in [(1.0 / 6, "0.90"), (5.0 / 12, "0.75"), (5.0 / 6, "0.50")] {
            let shown = try screen.picture(progress: progress)
            try screen.save(shown.image, as: "zoom-\(name)")
            let wallpaper = screen.stage.project(rect: screen.landing)
            for window in screen.windows where window.color != nil {
                let expected = CGRect(
                    x: wallpaper.minX + window.frame.minX / screen.bounds.width * wallpaper.width,
                    y: wallpaper.minY + window.frame.minY / screen.bounds.height * wallpaper.height,
                    width: window.frame.width / screen.bounds.width * wallpaper.width,
                    height: window.frame.height / screen.bounds.height * wallpaper.height
                )
                let found = try XCTUnwrap(shown.extent(of: try XCTUnwrap(window.color)))
                XCTAssertEqual(found.minX, expected.minX, accuracy: 1.5, "\(name)")
                XCTAssertEqual(found.maxX, expected.maxX, accuracy: 1.5, "\(name)")
                XCTAssertEqual(found.minY, expected.minY, accuracy: 1.5, "\(name)")
                XCTAssertEqual(found.maxY, expected.maxY, accuracy: 1.5, "\(name)")
            }
        }
    }

    func testTheRunningAnimationShowsTheSamePictureAsItsProgress() throws {
        for (from, target) in [(0.0, 1.0), (1, 0), (0.4, 0), (0.6, 1)] {
            let screen = try MadeUpScreen()
            let transition = try screen.start(from: from, to: target)
            for elapsed in [0.02, 0.06, 0.12, 0.2] {
                let moving = try screen.picture(elapsed: elapsed, of: transition)
                let progress = transition.value(at: transition.startTime + elapsed)
                try screen.save(moving.image, as: "\(from)-to-\(target)-after-\(Int(elapsed * 1000))ms")
                let still = try MadeUpScreen().picture(progress: progress)
                XCTAssertLessThan(moving.averageDifference(from: still), 1.2, "\(from) \(target) \(elapsed)")
            }
        }
    }

    func testClosingEndsOnTheScreenAndThenRevealsIt() throws {
        let screen = try MadeUpScreen()
        let transition = try screen.start(from: 1, to: 0)
        let last = transition.duration - OverviewNativeTransition.closeRevealDuration
        let shown = try screen.picture(elapsed: last - 0.001, of: transition)
        try screen.save(shown.image, as: "last-before-reveal")
        XCTAssertLessThan(shown.averageDifference(from: try screen.itself()), 3)
        let revealed = try screen.picture(elapsed: transition.duration + 0.01, of: transition)
        let pixel = revealed.pixel(x: 200, y: 250)
        XCTAssertEqual([pixel.red, pixel.green, pixel.blue], [0, 0, 0])
    }
}

@MainActor
private final class MadeUpScreen {
    private typealias Metrics = OverviewRenderStyle.Metrics

    struct Window {
        let frame: CGRect
        let color: CGColor?
        var floats = false
    }

    let bounds = CGRect(x: 0, y: 0, width: 800, height: 500)
    let windows = [
        Window(frame: CGRect(x: 10, y: 10, width: 385, height: 480), color: CGColor(red: 1, green: 0, blue: 0, alpha: 1)),
        Window(frame: CGRect(x: 405, y: 10, width: 385, height: 235), color: CGColor(red: 0, green: 1, blue: 0, alpha: 1)),
        Window(frame: CGRect(x: 405, y: 255, width: 385, height: 235), color: nil),
        Window(
            frame: CGRect(x: 500, y: 180, width: 200, height: 140),
            color: CGColor(red: 1, green: 0, blue: 1, alpha: 1), floats: true
        )
    ]
    let renderer = OverviewLayerRenderer()
    private(set) var layout = OverviewLayout()
    private let wallpaper: CGImage
    private let offscreen: OffscreenRenderer
    private let workspaceIds = [UUID(), UUID(), UUID()]

    var landing: CGRect {
        layout.workspaceSections[1].visibleFrame.offsetBy(dx: 0, dy: -layout.scrollOffset)
    }

    var stage: SpatialCameraTransform {
        renderer.stageCamera.transform(at: renderer.presentationProgress)
    }

    init() throws {
        wallpaper = try Self.draw(size: bounds.size) { context in
            for row in 0 ..< 10 {
                context.setFillColor(CGColor(red: 0.1, green: 0.1 + CGFloat(row) * 0.05, blue: 0.45, alpha: 1))
                context.fill(CGRect(x: 0, y: CGFloat(row) * 50, width: 800, height: 50))
            }
        }
        offscreen = try OffscreenRenderer(renderer.root, size: bounds.size)
        layout = makeLayout()
        renderer.wallpaperForDisplay = { [wallpaper] _, _ in wallpaper }
        renderer.updateLayout(layout, state: state(0), caretAnimated: false)
        for (index, window) in windows.enumerated() {
            let image = try Self.draw(size: window.frame.size) { Self.fill(window, in: $0, at: .zero) }
            renderer.windowLayers[handle(index)]?.updateStill(OverviewStill(image: image, size: window.frame.size))
        }
    }

    func itself() throws -> RenderedPicture {
        try RenderedPicture(Self.draw(size: bounds.size) { context in
            context.draw(self.wallpaper, in: self.bounds)
            for window in self.windows {
                context.saveGState()
                context.setShadow(
                    offset: CGSize(width: 0, height: -Metrics.windowShadowOffset), blur: Metrics.windowShadowRadius * 2,
                    color: CGColor(gray: 0, alpha: CGFloat(Metrics.windowShadowOpacity))
                )
                context.fill(window.frame)
                context.restoreGState()
                Self.fill(window, in: context, at: window.frame.origin)
            }
        })
    }

    func picture(progress: Double) throws -> RenderedPicture {
        renderer.updatePresentation(layout, state: state(progress))
        return try offscreen.picture(at: CACurrentMediaTime())
    }

    func start(from: Double, to target: Double) throws -> OverviewNativeTransition {
        renderer.updatePresentation(layout, state: state(from))
        let transition = OverviewNativeTransition(
            generation: 1, startTime: CACurrentMediaTime(), from: from, to: target
        )
        let unused = OverviewAnimationCompletion(animator: nil, displayId: 1, generation: 1)
        renderer.installAnimation(transition, layout: layout, state: state(target), completion: unused)
        return transition
    }

    func picture(elapsed: Double, of transition: OverviewNativeTransition) throws -> RenderedPicture {
        try offscreen.picture(at: transition.startTime + elapsed)
    }

    func save(_ image: CGImage, as name: String) throws {
        guard let folder = getenv("GALENE_OVERVIEW_SHEETS").map({ String(cString: $0) }) else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(file))
    }

    private func handle(_ index: Int) -> WindowHandle {
        handles[index]
    }

    private lazy var handles = windows.indices.map { WindowHandle(id: WindowToken(pid: 1, windowId: $0 + 1)) }

    private func makeLayout() -> OverviewLayout {
        var data: [WindowHandle: OverviewWindowLayoutData] = [:]
        for (index, window) in windows.enumerated() {
            var entry = OverviewWindowLayoutData(
                token: handle(index).id, workspaceId: workspaceIds[1], title: "Window \(index + 1)", appName: "App",
                appIcon: nil, frame: window.frame, floatingPreviewFrame: window.floats ? window.frame : nil
            )
            entry.stackOrder = index + 1
            entry.cornerRadius = 0
            data[handle(index)] = entry
        }
        var layout = OverviewLayoutCalculator(screenFrame: bounds, scale: 1).calculateLayout(
            workspaces: workspaceIds.enumerated().map {
                OverviewWorkspaceLayoutItem(id: $1, name: "\($0 + 1)", isActive: $0 == 1, displayId: 1)
            },
            windows: data, searchQuery: ""
        )
        layout.scrollOffset = -180
        layout.anchor(to: workspaceIds[1])
        return layout
    }

    private func state(_ progress: Double) -> OverviewRenderState {
        OverviewRenderState(
            searchQuery: "", selectedWindowHandle: nil, hoveredWindowHandle: nil, closeButtonHovered: false,
            progress: progress, bounds: bounds, palette: .default
        )
    }

    private static func fill(_ window: Window, in context: CGContext, at origin: CGPoint) {
        let frame = CGRect(origin: origin, size: window.frame.size)
        context.setFillColor(window.color ?? CGColor(gray: 1, alpha: 1))
        context.fill(frame)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        guard window.color == nil else { return }
        for line in 0 ..< 8 {
            context.fill(CGRect(
                x: frame.minX + 20, y: frame.minY + 20 + CGFloat(line) * 25, width: 100 + CGFloat(line) * 25, height: 8
            ))
        }
    }

    private static func draw(size: CGSize, _ body: (CGContext) -> Void) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        body(context)
        return try XCTUnwrap(context.makeImage())
    }
}
