// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class OpeningStageTests: XCTestCase {
    private final class Surface: OpeningStageSurface {
        struct Glide {
            let moves: [WindowToken: OpeningStage.Move], arrivals: [WindowToken: OpeningStage.Arrival], leaving: Set<WindowToken>
            let duration: TimeInterval, completion: @MainActor () -> Void
        }

        var glides: [Glide] = []
        var redrawn: [WindowToken] = []
        var removedWithFade: TimeInterval?

        func glide(
            _ moves: [WindowToken: OpeningStage.Move], arrivals: [WindowToken: OpeningStage.Arrival], leaving: Set<WindowToken>,
            duration: TimeInterval, completion: @escaping @MainActor () -> Void
        ) {
            glides.append(.init(moves: moves, arrivals: arrivals, leaving: leaving, duration: duration, completion: completion))
        }

        func redraw(_ token: WindowToken, as _: CGImage) { redrawn.append(token) }
        func remove(fade: TimeInterval) { removedWithFade = fade }
    }

    private let old = WindowToken(pid: 10, windowId: 100)
    private let new = WindowToken(pid: 20, windowId: 200)
    private let whole = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let left = CGRect(x: 0, y: 0, width: 500, height: 600)
    private let right = CGRect(x: 500, y: 0, width: 500, height: 600)
    private let workspace = WorkspaceDescriptor.ID()

    private var surfaces: [Surface] = []
    private var waits: [(duration: Duration, end: CheckedContinuation<Void, Never>)] = []
    private var canPicture = true
    private var arrived = true
    private var photographs = 0
    private var appPlace: CGRect? = CGRect(x: 300, y: 200, width: 400, height: 300)

    private func scene(_ tiles: [(WindowToken, CGRect)]) -> OpeningStage.Scene {
        .init(
            workspaceId: workspace, displayId: 1, frame: whole,
            tiles: tiles.map { .init(token: $0.0, frame: $0.1) }
        )
    }

    private var alone: OpeningStage.Scene { scene([(old, whole)]) }

    private func stage() -> OpeningStage {
        OpeningStage(system: .init(
            pictures: { [unowned self] scene in
                photographs += 1
                guard canPicture else { return nil }
                return .init(
                    backdrop: Self.image,
                    tiles: Dictionary(uniqueKeysWithValues: scene.tiles.map { ($0.token, Self.image) })
                )
            },
            arrivals: { [unowned self] places in
                places.mapValues { .init(picture: Self.image, from: appPlace, to: $0) }
            },
            picture: { _ in Self.image },
            inPlace: { [unowned self] _ in arrived },
            makeSurface: { [unowned self] _, _ in
                surfaces.append(Surface())
                return surfaces.last
            },
            sleep: { [unowned self] duration in
                await withCheckedContinuation { waits.append((duration, $0)) }
                try Task.checkCancellation()
            }
        ))
    }

    private static let image = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!.makeImage()!

    private func settle() async {
        for _ in 0 ..< 20 { await Task.yield() }
    }

    /// Ends every wait that is not longer than this.
    private func passTime(_ duration: Duration) async {
        await settle()
        let over = waits.filter { $0.duration <= duration }
        waits.removeAll { $0.duration <= duration }
        for wait in over { wait.end.resume() }
        await settle()
    }

    private func finish() async {
        for _ in 0 ..< 3 { await passTime(.seconds(60)) }
    }

    private func split(speed: Double? = 1) -> OpeningStage.Change {
        .init(frames: [old: left, new: right], speed: speed)
    }

    // MARK: a new window

    func testNothingIsShownBeforeTheWindowExists() async {
        let stage = stage()
        stage.prepare { self.alone }
        await settle()
        XCTAssertEqual(stage.phase, .prepared)
        XCTAssertTrue(surfaces.isEmpty)
        stage.cancel()
        await finish()
    }

    func testThePictureTakenAheadIsUsedAtOnce() async {
        let stage = stage()
        stage.prepare { self.alone }
        stage.cover(windowId: new.windowId, current: alone)
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(photographs, 1)
        XCTAssertTrue(stage.hidesRealWindows)
        await finish()
    }

    func testThePictureTakenAheadStaysFreshAndIsGivenUpInTheEnd() async {
        let stage = stage()
        stage.prepare { self.alone }
        await passTime(OpeningStage.refreshTime)
        await passTime(OpeningStage.refreshTime)
        XCTAssertEqual(photographs, 3)
        for _ in 0 ..< 20 { await passTime(OpeningStage.refreshTime) }
        XCTAssertEqual(stage.phase, .idle)
        XCTAssertTrue(waits.isEmpty)
    }

    func testAWindowOfARunningAppIsCoveredAtOnceToo() async {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: alone)
        XCTAssertEqual(surfaces.count, 1)
        await finish()
    }

    func testAnOldPictureIsNotUsedWhenTheWorkspaceChanged() async {
        let stage = stage()
        stage.prepare { self.alone }
        let changed = scene([(old, left)])
        stage.cover(windowId: new.windowId, current: changed)
        XCTAssertEqual(photographs, 2)
        XCTAssertEqual(stage.scene, changed)
        await finish()
    }

    func testNeighboursGlideAndTheNewWindowAppears() async throws {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: alone)
        stage.move(split(speed: 2)) { nil }
        let surface = try XCTUnwrap(surfaces.first), glide = try XCTUnwrap(surface.glides.first)
        XCTAssertEqual(glide.moves, [old: .init(from: whole, to: left)])
        XCTAssertEqual(glide.arrivals.mapValues(\.to), [new: right])
        XCTAssertEqual(glide.arrivals[new]?.from, appPlace, "it glides from where its app showed it")
        XCTAssertNotNil(glide.arrivals[new]?.picture)
        XCTAssertEqual(glide.duration, OpeningStage.glide / 2)
        await finish()
    }

    func testAnEmptyWorkspaceIsCoveredToo() async {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: scene([]))
        stage.move(.init(frames: [new: whole], speed: 1)) { nil }
        XCTAssertEqual(surfaces.first?.glides.first?.arrivals.mapValues(\.to), [new: whole])
        await finish()
    }

    func testAWindowThatIsNoTileUncoversAtOnce() async {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: alone)
        stage.cancel(windowId: 999)
        XCTAssertTrue(stage.hidesRealWindows, "another window's fate changes nothing")
        stage.cancel(windowId: new.windowId)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertFalse(stage.hidesRealWindows)
        await finish()
    }

    // MARK: closing, swapping and resizing

    func testTheOthersGlideWhenAWindowCloses() async {
        let stage = stage()
        XCTAssertTrue(stage.move(.init(frames: [old: whole], speed: 1)) { self.scene([(old, left)]) })
        XCTAssertEqual(surfaces.first?.glides.first?.moves, [old: .init(from: left, to: whole)])
        XCTAssertEqual(surfaces.first?.glides.first?.arrivals.count, 0)
        await finish()
    }

    func testAWindowTheUserClosesFadesAwayAndTheOthersFollow() async {
        let stage = stage(), both = scene([(old, left), (new, right)])
        stage.close(windowId: new.windowId, current: both)
        XCTAssertTrue(stage.hidesRealWindows, "it is covered before it vanishes")
        stage.closed(old, speed: 1)
        XCTAssertEqual(surfaces.first?.glides.count, 0, "another window")
        stage.closed(new, speed: 1)
        XCTAssertEqual(surfaces.first?.glides.first?.leaving, [new])
        stage.move(.init(frames: [old: whole], speed: 1)) { nil }
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(surfaces.first?.glides.last?.moves, [old: .init(from: left, to: whole)])
        await finish()
    }

    func testTheLastWindowFadesAwayToo() async {
        let stage = stage()
        stage.close(windowId: old.windowId, current: alone)
        stage.closed(old, speed: 1)
        surfaces.first?.glides.first?.completion()
        await passTime(OpeningStage.drawTime)
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    func testAnAppThatAsksBeforeClosingIsSeenAsking() async {
        let stage = stage()
        stage.close(windowId: old.windowId, current: alone)
        await passTime(OpeningStage.longestClosing)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertFalse(stage.hidesRealWindows)
        await finish()
    }

    func testAWindowSentToAnotherWorkspaceLeaves() async {
        let stage = stage(), elsewhere = WindowToken(pid: 30, windowId: 300)
        stage.move(.init(frames: [old: whole], leaving: [new, elsewhere], speed: 1)) {
            self.scene([(old, left), (new, right)])
        }
        XCTAssertEqual(surfaces.first?.glides.first?.leaving, [new])
        await finish()
    }

    func testNothingIsCoveredWhenNothingMoves() async {
        let stage = stage()
        XCTAssertFalse(stage.move(.init(frames: [old: whole], speed: 1)) { self.alone })
        XCTAssertFalse(stage.move(.init(frames: [new: whole], speed: 1)) { self.alone }, "another workspace appears")
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(photographs, 0)
    }

    func testTheNextChangeTakesOverFromWhereTheWindowsAre() async {
        let stage = stage()
        stage.move(split()) { self.alone }
        stage.move(.init(frames: [old: right, new: left], speed: 1)) { nil }
        let surface = surfaces.first
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(surface?.glides.last?.moves, [
            old: .init(from: left, to: right), new: .init(from: right, to: left)
        ])
        await passTime(OpeningStage.drawTime)
        surface?.glides.first?.completion()
        await settle()
        XCTAssertNil(surface?.removedWithFade, "the end of the first glide is not the end")
        surface?.glides.last?.completion()
        await settle()
        XCTAssertEqual(surface?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    // MARK: the end

    func testItFadesAwayWhenBothHaveArrived() async {
        arrived = false
        let stage = stage()
        stage.move(split()) { self.alone }
        surfaces.first?.glides.first?.completion()
        await passTime(OpeningStage.settleStep)
        XCTAssertNil(surfaces.first?.removedWithFade, "the real windows are still on their way")
        arrived = true
        await passTime(OpeningStage.settleStep)
        await passTime(OpeningStage.drawTime)
        XCTAssertEqual(Set(surfaces.first?.redrawn ?? []), [old, new])
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testAnAppThatNeverTakesItsExactSizeHoldsNothingUp() async {
        arrived = false
        let stage = stage()
        stage.move(split()) { self.alone }
        surfaces.first?.glides.first?.completion()
        for _ in 0 ..< 16 { await passTime(OpeningStage.settleStep) }
        await passTime(OpeningStage.drawTime)
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    func testItNeverStaysWhenTheWindowNeverGetsAPlace() async {
        let stage = stage()
        stage.cover(windowId: new.windowId, current: alone)
        await passTime(OpeningStage.longestCover)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testItNeverStaysWhenTheAnimationNeverReportsItsEnd() async {
        let stage = stage()
        stage.move(split()) { self.alone }
        await passTime(OpeningStage.longestCover + .seconds(OpeningStage.glide))
        XCTAssertNotNil(surfaces.first?.removedWithFade)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testWithoutAPictureNothingIsCovered() async {
        canPicture = false
        let stage = stage()
        stage.cover(windowId: new.windowId, current: alone)
        XCTAssertFalse(stage.move(split()) { self.alone })
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    // MARK: animations off

    func testWithoutAnimationsThePictureStandsStillUntilAllIsDone() async {
        arrived = false
        let stage = stage()
        stage.cover(windowId: new.windowId, current: alone)
        stage.move(split(speed: nil)) { nil }
        await passTime(OpeningStage.settleStep)
        XCTAssertTrue(stage.hidesRealWindows)
        arrived = true
        await passTime(OpeningStage.settleStep)
        await passTime(OpeningStage.drawTime)
        XCTAssertEqual(surfaces.first?.glides.count, 0)
        XCTAssertEqual(surfaces.first?.redrawn, [])
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        await finish()
    }
}
