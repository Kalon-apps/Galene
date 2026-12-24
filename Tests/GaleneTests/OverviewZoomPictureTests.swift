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
        try screen.saveSheet([0, 1.0 / 6, 5.0 / 12, 5.0 / 6, 1], as: "sheet-1-one-workspace-opening")
        try screen.saveSheet([1, 5.0 / 6, 5.0 / 12, 1.0 / 6, 0], as: "sheet-1-one-workspace-closing")
        for (progress, name) in [(1.0 / 6, "0.90"), (5.0 / 12, "0.75"), (5.0 / 6, "0.50")] {
            let shown = try screen.picture(progress: progress)
            try screen.save(shown.image, as: "zoom-\(name)")
            let wallpaper = screen.stage.project(rect: screen.landing)
            for window in screen.workspaces[1] where window.color != nil {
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

    func testClosingIntoAnotherWorkspaceEndsOnThatWorkspace() throws {
        let screen = try MadeUpScreen(MadeUpScreen.scrollingWorkspaces)
        XCTAssertLessThan(try screen.picture(progress: 0).largestDifference(from: try screen.itself(), inset: 1), 8)
        try screen.saveSheet([0, 1.0 / 6, 5.0 / 12, 5.0 / 6, 1], as: "sheet-2-three-workspaces-opening-from-2")
        let window = screen.workspaces[2][0].frame
        let open = try XCTUnwrap(screen.shownFrame(of: window, in: 2))
        screen.land(on: 2)
        XCTAssertEqual(try XCTUnwrap(screen.shownFrame(of: window, in: 2)), open)
        try screen.saveSheet([1, 5.0 / 6, 5.0 / 12, 1.0 / 6, 0], as: "sheet-2-three-workspaces-closing-into-3")
        XCTAssertLessThan(try screen.picture(progress: 0).largestDifference(from: try screen.itself(), inset: 1), 8)
    }

    func testAWindowInOurFullScreenKeepsTheBlackAroundIt() throws {
        let screen = try MadeUpScreen(MadeUpScreen.fullScreenWorkspaces)
        XCTAssertLessThan(try screen.picture(progress: 0).largestDifference(from: try screen.itself(), inset: 1), 8)
        try screen.saveSheet([0, 1.0 / 6, 5.0 / 12, 5.0 / 6, 1], as: "sheet-3-full-screen-with-black")
    }

    func testAWindowBeyondTheEdgeIsCutByTheScreenAndWholeInTheOverview() throws {
        let screen = try MadeUpScreen(MadeUpScreen.scrollingWorkspaces)
        let beyond = try XCTUnwrap(screen.workspaces[1].first { $0.frame.maxX > screen.bounds.maxX })
        _ = try screen.picture(progress: 0)
        XCTAssertGreaterThan(try XCTUnwrap(screen.shownFrame(of: beyond.frame, in: 1)).maxX, screen.bounds.maxX)
        let shown = try screen.picture(progress: 5.0 / 6)
        let expected = try XCTUnwrap(screen.shownFrame(of: beyond.frame, in: 1))
        let found = try XCTUnwrap(shown.extent(of: try XCTUnwrap(beyond.color)))
        XCTAssertEqual(found.minX, expected.minX, accuracy: 1.5)
        XCTAssertEqual(found.maxX, expected.maxX, accuracy: 1.5)
        XCTAssertGreaterThan(expected.maxX, screen.stage.project(rect: screen.landing).maxX)
    }

    func testAWindowIsCutAtTheSamePlaceAllAlong() throws {
        let screen = try MadeUpScreen(MadeUpScreen.scrollingWorkspaces)
        let layers = Array(screen.renderer.windowLayers.values)
        var cuts: [[CGRect]] = []
        for progress in [0, 0.5, 0.99, 1] {
            _ = try screen.picture(progress: progress)
            cuts.append(try layers.map { try XCTUnwrap($0.root.mask).frame })
        }
        XCTAssertEqual(Set(cuts.map(\.description)).count, 1)
        let section = screen.layout.workspaceSections[1]
        XCTAssertGreaterThan(section.ribbonFrame.maxX, section.visibleFrame.maxX)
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

    func testTheMovementEndsAtTheRightPlaceWhenTheContentScrollsOnTheWay() throws {
        for target in [0.0, 1] {
            let screen = try MadeUpScreen()
            let transition = try screen.start(from: 1 - target, to: target, ago: 0.05)
            let window = screen.workspaces[1][0].frame
            let before = try XCTUnwrap(screen.shownFrame(of: window, in: 1))
            screen.scroll(by: 70, during: transition)
            let after = try XCTUnwrap(screen.shownFrame(of: window, in: 1))
            XCTAssertEqual(after.minY, before.minY, accuracy: 8, "\(target)")
            let time = transition.startTime + 0.08
            let moving = try screen.picture(elapsed: 0.08, of: transition)
            let red = try XCTUnwrap(moving.extent(of: try XCTUnwrap(screen.workspaces[1][0].color)))
            let expected = screen.frame(of: window, in: 1, progress: transition.value(at: time), time)
            XCTAssertEqual(red.minX, expected.minX, accuracy: 2, "\(target)")
            XCTAssertEqual(red.minY, expected.minY, accuracy: 2, "\(target)")
            XCTAssertEqual(red.maxY, expected.maxY, accuracy: 2, "\(target)")
            guard target == 0 else { continue }
            let last = try screen.picture(
                elapsed: transition.duration - OverviewNativeTransition.closeRevealDuration - 0.001, of: transition
            )
            XCTAssertLessThan(last.averageDifference(from: try screen.itself()), 3)
        }
    }

    func testAFlickAimedAnewNeverThrowsThePicture() throws {
        let distance: CGFloat = 40
        for ago in stride(from: 0.036, through: 0.084, by: 0.004) {
            let screen = try MadeUpScreen()
            let transition = try screen.start(from: 0.8, to: 1, ago: ago, velocity: 9)
            let window = screen.workspaces[1][1]
            screen.scroll(by: distance, during: transition)
            let opened = screen.frame(of: window.frame, in: 1, progress: 1)
            let landing = try XCTUnwrap(OverviewStageCamera(landing: screen.landing, screen: screen.bounds))
            for elapsed in stride(from: ago + 0.004, to: transition.duration, by: 0.02) {
                let progress = transition.value(at: transition.startTime + elapsed)
                let planned = landing.transform(at: progress).project(rect: opened)
                let found = try screen.picture(elapsed: elapsed, of: transition).extent(of: try XCTUnwrap(window.color))
                let shown = try XCTUnwrap(found, "\(ago) \(elapsed)")
                XCTAssertLessThan(abs(shown.maxY - planned.maxY), distance + 3, "\(ago) \(elapsed)")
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
        var black: CGRect?
    }

    static let tiledWorkspaces = [[], [
        Window(
            frame: CGRect(x: 10, y: 10, width: 385, height: 480),
            color: CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        ),
        Window(
            frame: CGRect(x: 405, y: 10, width: 385, height: 235),
            color: CGColor(red: 0, green: 1, blue: 0, alpha: 1)
        ),
        Window(frame: CGRect(x: 405, y: 255, width: 385, height: 235), color: nil),
        Window(
            frame: CGRect(x: 500, y: 180, width: 200, height: 140),
            color: CGColor(red: 1, green: 0, blue: 1, alpha: 1), floats: true
        )
    ], []]
    static let fullScreenWorkspaces = [[], [
        Window(
            frame: CGRect(x: 0, y: 75, width: 800, height: 350), color: CGColor(red: 1, green: 0, blue: 0, alpha: 1),
            black: CGRect(x: 0, y: 0, width: 800, height: 470)
        )
    ], []]
    static let scrollingWorkspaces = [[
        Window(
            frame: CGRect(x: 10, y: 10, width: 780, height: 480),
            color: CGColor(red: 1, green: 1, blue: 0, alpha: 1)
        )
    ], [
        Window(frame: CGRect(x: 10, y: 10, width: 540, height: 480), color: nil),
        Window(
            frame: CGRect(x: 560, y: 10, width: 540, height: 480),
            color: CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        ),
        Window(
            frame: CGRect(x: 420, y: 200, width: 240, height: 160),
            color: CGColor(red: 1, green: 0, blue: 1, alpha: 1), floats: true
        )
    ], [
        Window(
            frame: CGRect(x: 10, y: 10, width: 385, height: 480),
            color: CGColor(red: 0, green: 1, blue: 1, alpha: 1)
        ),
        Window(frame: CGRect(x: 405, y: 10, width: 385, height: 480), color: nil)
    ]]

    private static let palette = OverviewRenderPalette(
        backdropColor: SettingsColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1),
        normalBorderColor: SettingsColor(red: 0.3, green: 0.3, blue: 0.35, alpha: 0.5),
        hoveredBorderColor: SettingsColor(red: 0.4, green: 0.6, blue: 1, alpha: 1),
        selectedBorderColor: SettingsColor(red: 0.3, green: 0.8, blue: 0.4, alpha: 1)
    )
    let bounds = CGRect(x: 0, y: 0, width: 800, height: 500)
    let workspaces: [[Window]]
    let renderer = OverviewLayerRenderer()
    private(set) var layout = OverviewLayout()
    private(set) var landed = 1
    private let wallpaper: CGImage
    private let offscreen: OffscreenRenderer
    private let workspaceIds = [UUID(), UUID(), UUID()]
    private let handles: [[WindowHandle]]

    var landing: CGRect {
        layout.workspaceSections[landed].visibleFrame.offsetBy(dx: 0, dy: -layout.scrollOffset)
    }

    var stage: SpatialCameraTransform {
        renderer.stageCamera.transform(at: renderer.presentationProgress)
    }

    init(_ workspaces: [[Window]] = MadeUpScreen.tiledWorkspaces) throws {
        self.workspaces = workspaces
        handles = workspaces.enumerated().map { workspace, windows in
            windows.indices.map { WindowHandle(id: WindowToken(pid: 1, windowId: workspace * 10 + $0 + 1)) }
        }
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
        for (windows, handles) in zip(workspaces, handles) {
            for (window, handle) in zip(windows, handles) {
                let image = try Self.draw(size: window.frame.size) { Self.fill(window, in: $0, at: .zero) }
                renderer.windowLayers[handle]?.updateStill(OverviewStill(
                    image: image, size: window.frame.size, cornerRadius: 0
                ))
            }
        }
    }

    func land(on workspace: Int) {
        landed = workspace
        layout.anchor(to: workspaceIds[workspace])
        renderer.updateLayout(layout, state: state(1), caretAnimated: false)
    }

    func shownFrame(of frame: CGRect, in workspace: Int) -> CGRect? {
        let section = layout.workspaceSections[workspace]
        let scale = section.contentScale
        return renderer.viewFrame(ofContent: CGRect(
            x: section.visibleFrame.minX + frame.minX * scale, y: section.visibleFrame.minY + frame.minY * scale,
            width: frame.width * scale, height: frame.height * scale
        ))
    }

    func itself() throws -> RenderedPicture {
        try RenderedPicture(Self.draw(size: bounds.size) { context in
            context.draw(self.wallpaper, in: self.bounds)
            for window in self.workspaces[self.landed] {
                if let black = window.black {
                    context.setFillColor(CGColor(gray: 0, alpha: 1))
                    context.fill(black)
                }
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

    func scroll(by distance: CGFloat, during transition: OverviewNativeTransition) {
        layout.scrollOffset += distance
        renderer.updateLayout(layout, state: state(transition.target), caretAnimated: false)
        renderer.updatePresentation(layout, state: state(transition.target))
    }

    func frame(of window: CGRect, in workspace: Int, progress: Double, _ time: Double = .infinity) -> CGRect {
        let section = layout.workspaceSections[workspace]
        let scale = section.contentScale
        return renderer.stageCamera.transform(at: progress, time).project(rect: CGRect(
            x: section.visibleFrame.minX + window.minX * scale,
            y: section.visibleFrame.minY + window.minY * scale - layout.scrollOffset,
            width: window.width * scale, height: window.height * scale
        ))
    }

    func start(
        from: Double, to target: Double, ago: Double = 0, velocity: Double = 0
    ) throws -> OverviewNativeTransition {
        renderer.updatePresentation(layout, state: state(from))
        let transition = OverviewNativeTransition(
            generation: 1, startTime: CACurrentMediaTime() - ago, from: from, to: target,
            initialVelocity: velocity
        )
        let unused = OverviewAnimationCompletion(animator: nil, displayId: 1, generation: 1)
        renderer.installAnimation(transition, layout: layout, state: state(target), completion: unused)
        return transition
    }

    func picture(elapsed: Double, of transition: OverviewNativeTransition) throws -> RenderedPicture {
        try offscreen.picture(at: transition.startTime + elapsed)
    }

    func saveSheet(_ steps: [Double], as name: String) throws {
        let cell = CGSize(width: bounds.width / 2 + 10, height: bounds.height / 2 + 10)
        let pictures = try steps.map { try picture(progress: $0).image }
        try save(
            Self.draw(size: CGSize(width: cell.width * CGFloat(steps.count), height: cell.height)) { context in
                context.setFillColor(CGColor(gray: 0.6, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: cell.width * CGFloat(steps.count), height: cell.height))
                for (index, picture) in pictures.enumerated() {
                    context.draw(picture, in: CGRect(
                        x: CGFloat(index) * cell.width + 5, y: 5, width: cell.width - 10, height: cell.height - 10
                    ))
                }
            }, as: name
        )
    }

    func save(_ image: CGImage, as name: String) throws {
        guard let folder = getenv("GALENE_OVERVIEW_SHEETS").map({ String(cString: $0) }) else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(file))
    }

    private func makeLayout() -> OverviewLayout {
        var data: [WindowHandle: OverviewWindowLayoutData] = [:]
        for (workspace, windows) in workspaces.enumerated() {
            for (index, window) in windows.enumerated() {
                let handle = handles[workspace][index]
                var entry = OverviewWindowLayoutData(
                    token: handle.id, workspaceId: workspaceIds[workspace], title: "Window \(index + 1)",
                    appName: "App", appIcon: nil, frame: window.frame,
                    floatingPreviewFrame: window.floats ? window.frame : nil
                )
                entry.stackOrder = index + 1
                entry.blackFrame = window.black
                data[handle] = entry
            }
        }
        var layout = OverviewLayoutCalculator(screenFrame: bounds, scale: 1).calculateLayout(
            workspaces: workspaceIds.enumerated().map {
                OverviewWorkspaceLayoutItem(id: $1, name: "\($0 + 1)", isActive: $0 == 1, displayId: 1)
            },
            windows: data, searchQuery: ""
        )
        layout.replaceWorkspaceSections(layout.workspaceSections.map { section in
            var section = section
            for index in section.windows.indices {
                section.windows[index].isTiled = data[section.windows[index].handle]?.floatingPreviewFrame == nil
            }
            return section
        })
        layout.scrollOffset = -180
        layout.anchor(to: workspaceIds[1])
        return layout
    }

    private func state(_ progress: Double) -> OverviewRenderState {
        OverviewRenderState(
            searchQuery: "", selectedWindowHandle: nil, hoveredWindowHandle: nil, closeButtonHovered: false,
            progress: progress, bounds: bounds, palette: Self.palette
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
