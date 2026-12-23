// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import Galene
import XCTest

@MainActor
final class OpeningStageTests: XCTestCase {
    private final class Surface: OpeningStageSurface {
        var removedWithFade: TimeInterval?
        var fadedPlaces: [CGRect] = []

        func remove(fade: TimeInterval, over places: [CGRect]) {
            (removedWithFade, fadedPlaces) = (fade, places)
        }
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
            picture: { [unowned self] _ in hasDrawn ? Self.image : Self.empty },
            frame: { [unowned self] _ in appPlace },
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

    private func split(fade: TimeInterval = OpeningStage.fade) -> OpeningStage.Change {
        .init(frames: [old: left, new: right], fade: fade)
    }

    // MARK: a new window

    /// macOS tells about a window only after it is on the screen, but about its app before that.
    func testTheCoverIsThereBeforeTheWindowOfAStartingApp() async {
        let stage = stage()
        stage.prepare { self.alone }
        XCTAssertEqual(stage.phase, .awaiting)
        XCTAssertEqual(surfaces.count, 1)
        stage.cover(new, current: alone)
        XCTAssertEqual(stage.phase, .covering(windowId: new.windowId))
        XCTAssertEqual(surfaces.count, 1, "the same one stays")
        XCTAssertEqual(photographs, 1)
        XCTAssertNil(surfaces.first?.removedWithFade)
        await finish()
    }

    func testAnAppThatTakesLongerHoldsNothingUp() async {
        let stage = stage()
        stage.prepare { self.alone }
        await passTime(OpeningStage.longestAhead)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertFalse(stage.hidesRealWindows)
        XCTAssertEqual(stage.phase, .prepared)
        stage.cover(new, current: alone)
        XCTAssertEqual(surfaces.count, 2)
        await finish()
    }

    /// Sometimes the layout knows the window before macOS has told about it.
    func testTheLayoutMayComeFirst() async {
        let stage = stage()
        stage.prepare { self.alone }
        XCTAssertFalse(stage.follow(.init(frames: [old: whole])) { nil }, "nothing changes yet")
        XCTAssertEqual(stage.phase, .awaiting)
        XCTAssertTrue(stage.follow(split()) { nil })
        XCTAssertEqual(stage.phase, .settling)
        XCTAssertEqual(surfaces.count, 1)
        await finish()
    }

    func testTheLayoutMayComeFirstOnAnEmptyWorkspaceToo() async {
        let stage = stage()
        stage.prepare { self.scene([]) }
        XCTAssertTrue(stage.follow(.init(frames: [new: whole], fade: OpeningStage.fade)) { nil })
        await drawn()
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade, "it does not wait for the app any longer")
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
        stage.cover(new, current: alone)
        XCTAssertEqual(surfaces.count, 1)
        await finish()
    }

    func testAnOldPictureIsNotUsedWhenTheWorkspaceChanged() async {
        let stage = stage()
        stage.prepare { self.alone }
        let changed = scene([(old, left)])
        stage.cover(new, current: changed)
        XCTAssertEqual(photographs, 2)
        XCTAssertEqual(surfaces.map(\.removedWithFade), [0, nil])
        XCTAssertEqual(stage.scene?.tiles, changed.tiles)
        await finish()
    }

    /// With animations its neighbour is still where it was: only then it moves, and that is seen.
    func testThePictureFadesOnlyOverTheNewWindow() async {
        let stage = stage()
        stage.cover(new, current: alone)
        stage.follow(.init(frames: [old: whole, new: right], fade: OpeningStage.fade)) { nil }
        XCTAssertNil(surfaces.first?.removedWithFade)
        await drawn()
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        XCTAssertEqual(surfaces.first?.fadedPlaces, [right])
        XCTAssertFalse(stage.hidesRealWindows, "from now on the real windows are seen")
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    /// It begins where its app has put it, but in the size it keeps: nothing in it is ever stretched.
    func testANewWindowSlidesFromWhereItsAppHasPutIt() async {
        let stage = stage(), area = whole.insetBy(dx: 10, dy: 0)
        XCTAssertNil(stage.start(of: new, to: right, within: area), "it is seen already")
        stage.cover(new, current: alone)
        XCTAssertEqual(stage.start(of: new, to: right, within: area), CGRect(x: 250, y: 0, width: 500, height: 600))
        XCTAssertNil(stage.start(of: old, to: left, within: area), "an old one stays where it is")
        appPlace = CGRect(x: 900, y: 500, width: 300, height: 200)
        XCTAssertEqual(
            stage.start(of: new, to: CGRect(x: 10, y: 0, width: 400, height: 300), within: area),
            CGRect(x: 590, y: 300, width: 400, height: 300), "never outside"
        )
        appPlace = nil
        XCTAssertNil(stage.start(of: new, to: right, within: area))
        await finish()
    }

    /// Else a part of it would be there at once and the rest would fade in.
    func testThePictureFadesOverTheWholeWayOfTheNewWindow() async {
        let stage = stage(), start = CGRect(x: 250, y: 0, width: 500, height: 600)
        stage.cover(new, current: alone)
        stage.follow(.init(frames: [old: whole, new: start], ways: [old: left, new: right], fade: OpeningStage.fade)) { nil }
        await drawn()
        XCTAssertEqual(surfaces.first?.fadedPlaces, [CGRect(x: 250, y: 0, width: 750, height: 600)])
        await finish()
    }

    /// Where a window has been and where it is now, the screen looks different.
    func testThePictureFadesWhereverSomethingHasMoved() async {
        let stage = stage()
        stage.cover(new, current: alone)
        stage.follow(split()) { nil }
        await drawn()
        XCTAssertEqual(surfaces.first?.fadedPlaces, [whole, left, right])
        await finish()
    }

    /// The window manager often says the same thing twice.
    func testTheSameLayoutAgainChangesNothing() async {
        arrived = false
        let stage = stage()
        stage.cover(new, current: alone)
        stage.follow(split()) { nil }
        await settle()
        let asked = waits.count
        XCTAssertTrue(stage.follow(split()) { nil })
        await settle()
        XCTAssertEqual(waits.count, asked, "nothing begins once more")
        await finish()
    }

    func testAnotherLayoutIsWaitedForToo() async {
        let stage = stage(), low = CGRect(x: 500, y: 0, width: 500, height: 300)
        stage.follow(split()) { self.alone }
        stage.follow(.init(frames: [old: left, new: low], fade: OpeningStage.fade)) { nil }
        await drawn()
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(surfaces.first?.fadedPlaces, [whole, left, right, right, low])
        await finish()
    }

    func testAnEmptyWindowStaysCoveredUntilItHasContent() async {
        hasDrawn = false
        let stage = stage()
        stage.cover(new, current: alone)
        stage.follow(split()) { nil }
        await drawn()
        XCTAssertNil(surfaces.first?.removedWithFade)
        hasDrawn = true
        await passTime(OpeningStage.settleStep)
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    /// Some windows really are empty.
    func testAWindowThatStaysEmptyIsNotWaitedForLong() async {
        hasDrawn = false
        let stage = stage()
        stage.follow(split()) { self.alone }
        await drawn()
        for _ in 0 ..< 12 { await passTime(OpeningStage.settleStep) }
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    func testAWindowThatIsNoTileUncoversAtOnce() async {
        let stage = stage()
        stage.cover(new, current: alone)
        stage.cancel(windowId: 999)
        XCTAssertTrue(stage.hidesRealWindows, "another window's fate changes nothing")
        stage.cancel(windowId: new.windowId)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertFalse(stage.hidesRealWindows)
        await finish()
    }

    // MARK: closing without animations

    func testNothingIsSeenUntilTheOthersHaveTakenThePlaceOfAClosedWindow() async {
        arrived = false
        let stage = stage()
        XCTAssertTrue(stage.follow(.init(frames: [old: whole])) { self.scene([(old, left)]) })
        await passTime(OpeningStage.settleStep)
        XCTAssertNil(surfaces.first?.removedWithFade)
        arrived = true
        await passTime(OpeningStage.settleStep)
        await drawn()
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        await finish()
    }

    /// Moving, turning and resizing windows is done with the real windows, as Galene always did.
    func testOnlyAClosedWindowIsCoveredAndNoOtherChange() async {
        let stage = stage(), other = WorkspaceDescriptor.ID()
        XCTAssertFalse(stage.follows(changeIn: workspace))
        stage.windowClosed(in: workspace)
        XCTAssertTrue(stage.follows(changeIn: workspace))
        XCTAssertFalse(stage.follows(changeIn: other))
        stage.follow(.init(frames: [old: whole])) { self.scene([(old, left)]) }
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

    func testAWindowTheUserClosesIsCoveredBeforeItVanishes() async {
        let stage = stage(), both = scene([(old, left), (new, right)])
        stage.close(windowId: new.windowId, current: both)
        XCTAssertTrue(stage.hidesRealWindows)
        stage.closed(old)
        XCTAssertEqual(stage.phase, .closing(windowId: new.windowId), "another window")
        stage.closed(new)
        stage.follow(.init(frames: [old: whole])) { nil }
        XCTAssertEqual(stage.scene?.tiles, alone.tiles)
        await drawn()
        XCTAssertEqual(surfaces.map(\.removedWithFade), [0])
        await finish()
    }

    func testNobodyWaitsWhenTheLastWindowCloses() async {
        let stage = stage()
        stage.close(windowId: old.windowId, current: alone)
        stage.closed(old)
        await passTime(OpeningStage.layoutTime)
        await drawn()
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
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

    func testNothingIsCoveredWhenNothingMoves() async {
        let stage = stage()
        XCTAssertFalse(stage.follow(.init(frames: [old: whole])) { self.alone })
        XCTAssertFalse(stage.follow(.init(frames: [new: whole])) { self.alone }, "another workspace appears")
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(photographs, 0)
    }

    // MARK: the end

    func testAnAppThatNeverTakesItsExactSizeHoldsNothingUp() async {
        arrived = false
        let stage = stage()
        stage.follow(split()) { self.alone }
        for _ in 0 ..< 17 { await passTime(OpeningStage.settleStep) }
        await drawn()
        XCTAssertEqual(surfaces.first?.removedWithFade, OpeningStage.fade)
        await finish()
    }

    func testItNeverStaysWhenTheWindowNeverGetsAPlace() async {
        let stage = stage()
        stage.cover(new, current: alone)
        await passTime(OpeningStage.longestCover)
        XCTAssertEqual(surfaces.first?.removedWithFade, 0)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }

    func testWithoutAPictureNothingIsCovered() async {
        canPicture = false
        let stage = stage()
        stage.cover(new, current: alone)
        XCTAssertFalse(stage.follow(split()) { self.alone })
        XCTAssertTrue(surfaces.isEmpty)
        XCTAssertEqual(stage.phase, .idle)
        await finish()
    }
}
