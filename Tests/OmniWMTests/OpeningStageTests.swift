// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class OpeningStageTests: XCTestCase {
    private final class Surface: OpeningStageSurface {
        struct Glide {
            let moves: [WindowToken: OpeningStage.Move], leaving: Set<WindowToken>
            let duration: TimeInterval, completion: @MainActor () -> Void
        }

        var glides: [Glide] = []
        var added: [WindowToken: CGRect] = [:]
        var appearing: [WindowToken] = []
        var glidesWhenRedrawn: [Int] = []
        var redrawn: [WindowToken] = []
        var removedWithFade: TimeInterval?

        func glide(
            _ moves: [WindowToken: OpeningStage.Move], leaving: Set<WindowToken>, places: [CGRect], duration: TimeInterval, completion: @escaping @MainActor () -> Void
        ) {
            glides.append(.init(moves: moves, leaving: leaving, duration: duration, completion: completion))
        }

        func add(_ token: WindowToken, _: CGImage?, at frame: CGRect, appears: Bool) {
            added[token] = frame
            if appears { appearing.append(token) }
        }

        func redraw(_ token: WindowToken, as _: CGImage) {
            redrawn.append(token)
            glidesWhenRedrawn.append(glides.count)
        }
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
    private var hasDrawn = true
    private var photographs = 0
    private var surfacesWhenAsked: [Int] = []
    private let appPlace = CGRect(x: 300, y: 200, width: 400, height: 300)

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
                surfacesWhenAsked.append(surfaces.count)
                return places.mapValues { .init(picture: Self.image, from: appPlace, to: $0) }
            },
            picture: { [unowned self] _ in hasDrawn ? Self.image : Self.empty },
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

    private static let image = picture(lines: true), empty = picture(lines: false)

    private static func picture(lines: Bool) -> CGImage {
        let context = CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: lines ? 1 : 2, height: 2))
        return context.makeImage()!
    }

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

    /// The pictures of the windows in their new size are there.
    private func drawn() async { await passTime(OpeningStage.drawTime) }

    private func finish() async {
        for _ in 0 ..< 3 { await passTime(.seconds(60)) }
    }

    private func split(speed: Double? = 1) -> OpeningStage.Change {
        .init(frames: [old: left, new: right], speed: speed)
    }

    // MARK: a new window

    /// macOS tells about a window only after it is on the screen, but about its app before that.
    func testTheCoverIsThereBeforeTheWindowOfAStartingApp() async {
        let stage = stage()
        stage.prepare { self.alone }
        XCTAssertEqual(stage.phase, .awaiting)
        XCTAssertEqual(surfaces.count, 1)
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertEqual(stage.phase, .covering(windowId: new.windowId))
        XCTAssertEqual(surfaces.count, 1, "the same one stays")
        XCTAssertNil(surfaces.first?.removedWithFade)
        await finish()
    }

    /// One movement: it does not appear, stand still and only then go to its place.
    func testTheWindowOfAStartingAppIsFirstSeenMoving() async {
        let stage = stage()
        stage.prepare { self.alone }
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertEqual(surfaces.first?.added, [:])
        stage.move(split()) { nil }
        XCTAssertEqual(surfaces.first?.added, [new: appPlace])
        XCTAssertEqual(surfaces.first?.appearing, [new])
        XCTAssertEqual(surfaces.first?.glides.first?.moves[new], .init(from: appPlace, to: right))
        await finish()
    }

    /// One that has been seen already must not vanish and come back.
    func testAWindowThatIsAlreadySeenStays() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
        stage.move(split()) { nil }
        XCTAssertEqual(surfaces.first?.added, [new: appPlace])
        XCTAssertEqual(surfaces.first?.appearing, [])
        await finish()
    }

    func testAnAppThatTakesLongerHoldsNothingUp() async {
        let stage = stage()
        stage.prepare { self.alone }
        await passTime(OpeningStage.longestAhead)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertFalse(stage.hidesRealWindows)
        XCTAssertEqual(stage.phase, .prepared)
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertEqual(surfaces.count, 2)
        await finish()
    }

    /// Sometimes the layout knows the window before macOS has told about it.
    func testTheLayoutMayComeFirst() async {
        let stage = stage()
        stage.prepare { self.alone }
        XCTAssertFalse(stage.move(.init(frames: [old: whole], speed: 1)) { nil }, "nothing changes yet")
        XCTAssertEqual(stage.phase, .awaiting)
        XCTAssertTrue(stage.move(split()) { nil })
        XCTAssertEqual(surfaces.count, 1)
        await passTime(OpeningStage.longestAhead)
        XCTAssertEqual(surfaces.first?.glides.count, 1)
        await finish()
    }

    /// Else the window that is there already is gone for a moment.
    func testTheNewWindowIsPhotographedBeforeItIsCovered() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertEqual(surfacesWhenAsked, [0])
        await finish()
    }

    func testThePictureTakenAheadIsUsedAtOnce() async {
        let stage = stage()
        stage.prepare { self.alone }
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(photographs, 1)
        XCTAssertTrue(stage.hidesRealWindows)
        await finish()
    }

    func testThePictureTakenAheadStaysFreshAndIsGivenUpInTheEnd() async {
        let stage = stage()
        stage.prepare { self.alone }
        await passTime(OpeningStage.longestAhead)
        await passTime(OpeningStage.refreshTime)
        XCTAssertEqual(photographs, 3)
        for _ in 0 ..< 20 { await passTime(OpeningStage.refreshTime) }
        XCTAssertEqual(stage.phase, .idle)
        XCTAssertTrue(waits.isEmpty)
    }

    func testAWindowOfARunningAppIsCoveredAtOnceToo() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertEqual(surfaces.count, 1)
        await finish()
    }

    func testAnOldPictureIsNotUsedWhenTheWorkspaceChanged() async {
        let stage = stage()
        stage.prepare { self.alone }
        let changed = scene([(old, left)])
        stage.cover(new, at: appPlace, current: changed)
        XCTAssertEqual(photographs, 2)
        XCTAssertEqual(surfaces.map(\.removedWithFade), [0, nil])
        XCTAssertEqual(stage.scene?.tiles, changed.tiles)
        await finish()
    }

    func testNeighboursGlideAndTheNewWindowAppears() async throws {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
        stage.move(split(speed: 2)) { nil }
        let surface = try XCTUnwrap(surfaces.first)
        XCTAssertEqual(surface.added, [new: appPlace], "it is in the picture from the start")
        XCTAssertEqual(surface.glides.count, 1, "nothing is waited for")
        await drawn()
        XCTAssertEqual(Set(surface.redrawn), [old, new])
        let glide = try XCTUnwrap(surface.glides.first)
        XCTAssertEqual(glide.moves, [old: .init(from: whole, to: left), new: .init(from: appPlace, to: right)])
        XCTAssertEqual(glide.duration, OpeningStage.glide / 2)
        await finish()
    }

    /// The window manager often says the same thing twice.
    func testTheSameLayoutAgainChangesNothing() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
        stage.move(split()) { nil }
        await passTime(OpeningStage.settleStep)
        XCTAssertTrue(stage.move(split()) { nil })
        XCTAssertEqual(surfaces.first?.redrawn, [], "it still waits for the pictures")
        await drawn()
        XCTAssertEqual(Set(surfaces.first?.redrawn ?? []), [old, new])
        XCTAssertEqual(surfaces.first?.glides.count, 1)
        await finish()
    }

    /// A window that is still waited for when the layout changes again gets its picture after all.
    func testAnotherLayoutForgetsNoPicture() async {
        let stage = stage(), low = CGRect(x: 500, y: 0, width: 500, height: 300)
        stage.move(split()) { self.alone }
        stage.move(.init(frames: [old: left, new: low], speed: 1)) { nil }
        await drawn()
        XCTAssertEqual(Set(surfaces.first?.redrawn ?? []), [old, new])
        await finish()
    }

    func testTheMovementBeginsBeforeTheNewPicturesAreShown() async {
        let stage = stage()
        stage.move(split()) { self.alone }
        await drawn()
        XCTAssertEqual(surfaces.first?.glidesWhenRedrawn, [1, 1], "a window that does not move yet cannot take one")
        await finish()
    }

    /// Without animations a new window is seen for the first time in its place.
    func testWithoutAnimationsTheNewWindowIsNotShownWhereItsAppPutsIt() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone, shown: false)
        XCTAssertEqual(surfaces.count, 1)
        stage.move(split(speed: nil)) { nil }
        await drawn()
        XCTAssertEqual(surfaces.first?.added, [:])
        XCTAssertEqual(surfaces.first?.glides.count, 0)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        await finish()
    }

    func testAnEmptyWindowStaysCoveredUntilItHasContent() async {
        hasDrawn = false
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone, shown: false)
        stage.move(split(speed: nil)) { nil }
        await drawn()
        XCTAssertNil(surfaces.first?.removedWithFade)
        hasDrawn = true
        await passTime(OpeningStage.settleStep)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        await finish()
    }

    /// Some windows really are empty.
    func testAWindowThatStaysEmptyIsNotWaitedForLong() async {
        hasDrawn = false
        let stage = stage()
        stage.move(split(speed: nil)) { self.alone }
        await drawn()
        for _ in 0 ..< 12 { await passTime(OpeningStage.settleStep) }
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        await finish()
    }

    func testAnEmptyWorkspaceIsCoveredToo() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: scene([]))
        stage.move(.init(frames: [new: whole], speed: 1)) { nil }
        await drawn()
        XCTAssertEqual(surfaces.first?.glides.first?.moves, [new: .init(from: appPlace, to: whole)])
        await finish()
    }

    func testAWindowThatIsNoTileUncoversAtOnce() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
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
        await drawn()
        XCTAssertEqual(surfaces.first?.glides.first?.moves, [old: .init(from: left, to: whole)])
        XCTAssertEqual(surfaces.first?.added, [:])
        await finish()
    }

    /// Moving, turning and resizing windows is done with the real windows, as OmniWM always did.
    func testOnlyAClosedWindowIsCoveredAndNoOtherChange() async {
        let stage = stage(), other = WorkspaceDescriptor.ID()
        XCTAssertFalse(stage.follows(changeIn: workspace))
        stage.windowClosed(in: workspace)
        XCTAssertTrue(stage.follows(changeIn: workspace))
        XCTAssertFalse(stage.follows(changeIn: other))
        stage.move(.init(frames: [old: whole], speed: 1)) { self.scene([(old, left)]) }
        await finish()
        XCTAssertFalse(stage.follows(changeIn: workspace), "the next change is an ordinary one")
    }

    /// It was the last window: no layout follows, and a later change has nothing to do with it.
    func testAClosedWindowIsForgottenSoon() async {
        let stage = stage()
        stage.windowClosed(in: workspace)
        await passTime(OpeningStage.closingMemory)
        XCTAssertFalse(stage.follows(changeIn: workspace))
        XCTAssertTrue(waits.isEmpty)
    }

    func testAnOpeningWindowIsFollowed() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertTrue(stage.follows(changeIn: workspace))
        await finish()
    }

    func testTheOthersMoveOverAWindowTheUserCloses() async {
        let stage = stage(), both = scene([(old, left), (new, right)])
        stage.close(windowId: new.windowId, current: both)
        XCTAssertTrue(stage.hidesRealWindows, "it is covered before it vanishes")
        stage.closed(old, speed: 1)
        XCTAssertEqual(stage.phase, .closing(windowId: new.windowId), "another window")
        stage.closed(new, speed: 1)
        stage.move(.init(frames: [old: whole], speed: 1)) { nil }
        await drawn()
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(surfaces.first?.glides.count, 1, "both in one movement")
        XCTAssertEqual(surfaces.first?.glides.first?.moves, [old: .init(from: left, to: whole)])
        XCTAssertEqual(surfaces.first?.glides.first?.leaving, [new])
        await finish()
    }

    func testTheLastWindowFadesAway() async {
        let stage = stage()
        stage.close(windowId: old.windowId, current: alone)
        stage.closed(old, speed: 1)
        XCTAssertEqual(surfaces.first?.glides.count, 0)
        await passTime(OpeningStage.layoutTime)
        XCTAssertEqual(surfaces.first?.glides.first?.leaving, [old])
        surfaces.first?.glides.first?.completion()
        await drawn()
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
        await drawn()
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
        await drawn()
        XCTAssertEqual(surface?.glides.count, 2, "no picture starts another one")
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
        await passTime(OpeningStage.settleStep)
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
        await passTime(OpeningStage.settleStep)
        surfaces.first?.glides.first?.completion()
        for _ in 0 ..< 16 { await passTime(OpeningStage.settleStep) }
        await passTime(OpeningStage.drawTime)
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    func testItNeverStaysWhenTheWindowNeverGetsAPlace() async {
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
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
        stage.cover(new, at: appPlace, current: alone)
        XCTAssertFalse(stage.move(split()) { self.alone })
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    // MARK: animations off

    func testWithoutAnimationsThePictureStandsStillUntilAllIsDone() async {
        arrived = false
        let stage = stage()
        stage.cover(new, at: appPlace, current: alone)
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
