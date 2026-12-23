// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class OpeningStageTests: XCTestCase {
    private final class Surface: OpeningStageSurface {
        var moves: [WindowToken: OpeningStage.Move]?
        var newWindow: CGRect?
        var duration: TimeInterval?
        var completion: (@MainActor () -> Void)?
        var removedWithFade: TimeInterval?

        func glide(
            _ moves: [WindowToken: OpeningStage.Move], newWindow: CGRect, duration: TimeInterval,
            completion: @escaping @MainActor () -> Void
        ) {
            self.moves = moves
            self.newWindow = newWindow
            self.duration = duration
            self.completion = completion
        }

        func showNewWindow(_: CGImage) {}
        func remove(fade: TimeInterval) { removedWithFade = fade }
    }

    private let old = WindowToken(pid: 10, windowId: 100)
    private let new = WindowToken(pid: 20, windowId: 200)
    private let whole = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let left = CGRect(x: 0, y: 0, width: 500, height: 600)
    private let right = CGRect(x: 500, y: 0, width: 500, height: 600)
    private let workspace = WorkspaceDescriptor.ID()

    private var surfaces: [Surface] = []
    private var limits: [(duration: Duration, end: CheckedContinuation<Void, Never>)] = []
    private var missing: Set<WindowToken> = []

    private var scene: OpeningStage.Scene {
        .init(workspaceId: workspace, displayId: 1, frame: whole, tiles: [.init(token: old, frame: whole)])
    }

    private func stage() -> OpeningStage {
        OpeningStage(
            picture: { [unowned self] in missing.contains($0) ? nil : Self.image },
            makeSurface: { [unowned self] _, _ in
                surfaces.append(Surface())
                return surfaces.last
            },
            sleep: { [unowned self] duration in
                await withCheckedContinuation { limits.append((duration, $0)) }
                try Task.checkCancellation()
            }
        )
    }

    private static let image = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!.makeImage()!

    private func settle() async {
        for _ in 0 ..< 20 { await Task.yield() }
    }

    private func passTime(_ duration: Duration) async {
        for limit in limits where limit.duration <= duration { limit.end.resume() }
        limits.removeAll { $0.duration <= duration }
        await settle()
    }

    private func finish() async { await passTime(.seconds(60)) }

    func testNothingIsShownBeforeTheWindowExists() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        XCTAssertEqual(stage.phase, .prepared)
        XCTAssertTrue(surfaces.isEmpty)
        await finish()
        XCTAssertEqual(stage.phase, .idle)
    }

    func testItCoversAtOnceWhenThePicturesAreReady() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        stage.cover(windowId: new.windowId, current: scene)
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertTrue(stage.hidesRealWindows)
        await finish()
    }

    func testAWindowOfARunningAppIsCoveredAsSoonAsThePicturesAreThere() async {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: scene)
        XCTAssertTrue(surfaces.isEmpty)
        await settle()
        XCTAssertEqual(surfaces.count, 1)
        await finish()
    }

    func testOldPicturesAreNotUsedWhenTheWorkspaceChanged() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        let changed = OpeningStage.Scene(
            workspaceId: workspace, displayId: 1, frame: whole, tiles: [.init(token: old, frame: left)]
        )
        stage.cover(windowId: new.windowId, current: changed)
        XCTAssertTrue(surfaces.isEmpty)
        await settle()
        XCTAssertEqual(stage.scene, changed)
        XCTAssertEqual(surfaces.count, 1)
        await finish()
    }

    func testNeighboursGlideAndThenItFadesAway() async throws {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        stage.cover(windowId: new.windowId, current: scene)
        stage.move(newWindow: new, to: [old: left, new: right], speed: 2)
        let surface = try XCTUnwrap(surfaces.first)
        XCTAssertEqual(surface.moves, [old: .init(from: whole, to: left)])
        XCTAssertEqual(surface.newWindow, right)
        XCTAssertEqual(surface.duration, OpeningStage.glide / 2)
        XCTAssertNil(surface.removedWithFade)
        surface.completion?()
        XCTAssertEqual(surface.removedWithFade, OpeningStage.fade)
        XCTAssertEqual(stage.phase, .idle)
        XCTAssertFalse(stage.hidesRealWindows)
        await finish()
    }

    func testAWindowThatKeepsItsPlaceIsLeftAlone() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        stage.cover(windowId: new.windowId, current: scene)
        stage.move(newWindow: new, to: [old: whole, new: right], speed: 1)
        XCTAssertEqual(surfaces.first?.moves, [:])
        await finish()
    }

    func testItNeverStaysWhenTheWindowNeverGetsAPlace() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        stage.cover(windowId: new.windowId, current: scene)
        await settle()
        await passTime(OpeningStage.longestCover)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testItNeverStaysWhenTheAnimationNeverReportsItsEnd() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        stage.cover(windowId: new.windowId, current: scene)
        stage.move(newWindow: new, to: [old: left, new: right], speed: 1)
        await settle()
        await passTime(OpeningStage.longestCover)
        XCTAssertNotNil(surfaces.first?.removedWithFade)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testAMissingPictureMeansNoCover() async {
        missing = [old]
        let stage = stage()
        stage.cover(windowId: new.windowId, current: scene)
        await settle()
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testPicturesThatComeTooLateShowNothing() async {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: scene)
        stage.move(newWindow: new, to: [old: left, new: right], speed: 1)
        await settle()
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testAWindowThatIsNoTileUncoversAtOnce() async {
        let stage = stage()
        stage.prepare(scene)
        await settle()
        stage.cover(windowId: new.windowId, current: scene)
        stage.cancel(windowId: 999)
        XCTAssertTrue(stage.hidesRealWindows, "another window's fate changes nothing")
        stage.cancel(windowId: new.windowId)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertFalse(stage.hidesRealWindows)
        await finish()
    }

    func testAnEmptyWorkspaceIsCoveredToo() async {
        let empty = OpeningStage.Scene(workspaceId: workspace, displayId: 1, frame: whole, tiles: [])
        let stage = stage()
        stage.cover(windowId: new.windowId, current: empty)
        XCTAssertEqual(surfaces.count, 1)
        stage.move(newWindow: new, to: [new: whole], speed: 1)
        XCTAssertEqual(surfaces.first?.newWindow, whole)
        await finish()
    }
}
