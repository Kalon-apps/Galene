// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import Galene
import XCTest

/// The real neighbour of a new window makes room only when the picture over it is gone: else its movement
/// would be over before anybody could see it.
@MainActor
final class OpeningWaitTests: XCTestCase {
    private final class Surface: OpeningStageSurface {
        func remove(fade _: TimeInterval, over _: [CGRect]) {}
    }

    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let old = WindowToken(pid: 981_301, windowId: 981_401), new = WindowToken(pid: 981_302, windowId: 981_402)

    private struct Desk {
        let controller: WMController, workspace: WorkspaceDescriptor.ID, monitor: Monitor

        @MainActor
        func layout() throws -> WorkspaceLayoutPlan {
            try XCTUnwrap(controller.workspaceManager.withEngineMutationScope {
                controller.dwindleLayoutHandler.layoutWithDwindleEngine(activeWorkspaces: [workspace]).first
            })
        }

        @MainActor
        func add(_ token: WindowToken) {
            _ = WindowAdmissionTestSupport.track(token, in: workspace, controller: controller)
        }

        @MainActor
        func shown(_ token: WindowToken, _ time: TimeInterval) throws -> CGRect {
            try XCTUnwrap(controller.dwindleEngine?.presentedFrame(for: token, in: workspace, at: time))
        }
    }

    private func desk(animations: Bool = true) throws -> Desk {
        let controller = WindowAdmissionTestSupport.controller()
        controller.motionPolicy.animationsEnabled = animations
        let monitor = Monitor(
            id: .init(displayId: 981_300), displayId: 981_300, frame: screen, visibleFrame: screen, hasNotch: false,
            name: "Opening"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspace = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(named: "625", layoutType: .dwindle, controller: controller)
        )
        _ = controller.workspaceManager.focusWorkspace(named: "625")
        controller.enableDwindleLayout()
        controller.layoutRefreshController.openingStage = OpeningStage(system: .init(
            pictures: { _ in .init(backdrop: Self.image, tiles: [:]) },
            picture: { _ in Self.image }, frame: { _ in CGRect(x: 500, y: 300, width: 600, height: 400) }, inPlace: { _ in false }, makeSurface: { _, _ in Surface() },
            sleep: { _ in try await Task.sleep(for: .seconds(60)) }
        ))
        return Desk(controller: controller, workspace: workspace, monitor: monitor)
    }

    private static let image = CGContext(
        data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!.makeImage()!

    private func cover(_ desk: Desk, with tiles: [OpeningStage.Tile]) {
        desk.controller.layoutRefreshController.openingStage.cover(new, current: .init(
            workspaceId: desk.workspace, displayId: desk.monitor.displayId, frame: screen, tiles: tiles
        ))
    }

    private func frame(_ token: WindowToken, in plan: WorkspaceLayoutPlan) throws -> CGRect {
        try XCTUnwrap(plan.diff.frameChanges.first { $0.token == token }).frame
    }

    func testTheNewWindowGoesToItsPlaceAndItsNeighbourWaits() throws {
        let desk = try desk()
        desk.add(old)
        let before = try frame(old, in: desk.layout())
        cover(desk, with: [.init(token: old, frame: before)])
        desk.add(new)
        let plan = try desk.layout()
        XCTAssertEqual(try frame(old, in: plan), before)
        let start = try frame(new, in: plan)
        XCTAssertLessThan(start.width, before.width * 0.6)
        XCTAssertEqual(start.midX, 800, accuracy: 1, "it begins in the middle, where its app has put it")

        let engine = try XCTUnwrap(desk.controller.dwindleEngine), handler = desk.controller.dwindleLayoutHandler
        handler.dwindleAnimationByDisplay[desk.monitor.displayId] = (desk.workspace, desk.monitor)
        let begin = CACurrentMediaTime()
        for step in 1 ... 40 {
            handler.tickDwindleAnimation(targetTime: begin + Double(step) / 120, displayId: desk.monitor.displayId)
        }
        let late = begin + 40.0 / 120
        XCTAssertEqual(try desk.shown(old, late), before, "a third of a second later")

        // The picture goes: the whole movement is still to come.
        desk.controller.layoutRefreshController.openingStage.cancel()
        XCTAssertFalse(desk.controller.layoutRefreshController.coversWindows(in: desk.workspace))
        engine.resumeAnimations(in: desk.workspace, at: late)
        XCTAssertEqual(try desk.shown(old, late), before)
        let middle = try desk.shown(old, late + 0.02).width, end = try desk.shown(old, late + 0.3).width
        XCTAssertLessThan(middle, before.width)
        XCTAssertGreaterThan(middle, end)
        XCTAssertLessThan(end, before.width * 0.6)

        let place = try desk.shown(new, late + 0.3), way = try desk.shown(new, late + 0.02)
        XCTAssertEqual(try desk.shown(new, late).integral, start.integral)
        XCTAssertGreaterThan(way.midX, start.midX)
        XCTAssertLessThan(way.midX, place.midX)
        XCTAssertEqual(way.size, place.size, "it never changes its size")
        XCTAssertEqual(place.maxX, before.maxX, accuracy: 1)
    }

    /// The picture goes when the new window is there, not only when its neighbour has moved.
    func testThePictureWaitsOnlyForTheNewWindow() throws {
        let desk = try desk()
        let stage = desk.controller.layoutRefreshController.openingStage
        desk.controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
        desk.add(old)
        let before = try frame(old, in: desk.layout())
        cover(desk, with: [.init(token: old, frame: before)])
        desk.add(new)
        let plan = try desk.layout()
        desk.controller.layoutRefreshController.openingStageFollows(plan)
        XCTAssertEqual(stage.phase, .settling)
        XCTAssertEqual(stage.scene?.tiles, [.init(token: old, frame: before), .init(token: new, frame: try frame(new, in: plan))])
        stage.cancel()
    }

    func testWindowsTheUserMovesWhileAnAppStartsAreSeenMoving() throws {
        let desk = try desk(), stage = desk.controller.layoutRefreshController.openingStage
        desk.add(old)
        desk.add(new)
        let plan = try desk.layout()
        let tiles = plan.diff.frameChanges.map { OpeningStage.Tile(token: $0.token, frame: $0.frame) }
        stage.prepare { [screen] in
            .init(workspaceId: desk.workspace, displayId: desk.monitor.displayId, frame: screen, tiles: tiles)
        }
        XCTAssertEqual(stage.phase, .awaiting)
        desk.controller.layoutRefreshController.openingStageFollows(plan)
        XCTAssertEqual(stage.phase, .awaiting, "nothing moves")
        let engine = try XCTUnwrap(desk.controller.dwindleEngine)
        desk.controller.workspaceManager.withEngineMutationScope(in: desk.workspace) {
            _ = engine.toggleOrientation(in: desk.workspace)
        }
        desk.controller.layoutRefreshController.openingStageFollows(try desk.layout())
        XCTAssertFalse(stage.hidesRealWindows)
        XCTAssertEqual(stage.phase, .idle)
    }

    func testOtherWorkspacesDoNotWait() throws {
        let desk = try desk()
        cover(desk, with: [])
        XCTAssertTrue(desk.controller.layoutRefreshController.coversWindows(in: desk.workspace))
        XCTAssertFalse(desk.controller.layoutRefreshController.coversWindows(in: WorkspaceDescriptor.ID()))
        desk.controller.layoutRefreshController.openingStage.cancel()
    }

    /// Without a picture on the screen everything moves at once, as it does when a window closes.
    func testNothingWaitsWithoutACover() throws {
        let desk = try desk()
        desk.add(old)
        let before = try frame(old, in: desk.layout())
        desk.add(new)
        _ = try desk.layout()
        XCTAssertLessThan(try desk.shown(old, CACurrentMediaTime() + 0.3).width, before.width * 0.6)
    }

    func testWithoutAnimationsEverythingGoesToItsPlaceBehindTheCover() throws {
        let desk = try desk(animations: false)
        desk.add(old)
        let before = try frame(old, in: desk.layout())
        cover(desk, with: [.init(token: old, frame: before)])
        desk.add(new)
        XCTAssertLessThan(try frame(old, in: desk.layout()).width, before.width * 0.6)
        desk.controller.layoutRefreshController.openingStage.cancel()
    }
}
