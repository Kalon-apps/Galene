// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import XCTest

@MainActor
final class OverviewOpeningTests: XCTestCase {
    func testNothingIsShownBeforeThePicturesOfTheWorkspaceAreThere() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.overview.open()

        XCTAssertEqual(fixture.activations, 1)
        XCTAssertEqual(fixture.layers.surface.opacity, 0)
        XCTAssertTrue(fixture.transitions.isEmpty)
        for _ in 0 ..< 3 {
            XCTAssertEqual(fixture.layers.surface.opacity, 0)
            await fixture.pictures.deliverNext()
        }
        XCTAssertEqual(Set(fixture.pictures.asked.prefix(3)), ["4000 screen", "4001 screen", "wallpaper"])
        XCTAssertEqual(fixture.layers.surface.opacity, 1)
        XCTAssertEqual(fixture.transitions.map(\.target), [1])
        XCTAssertEqual(fixture.transitions.first?.from, 0)
        for handle in fixture.handles[0] { XCTAssertNotNil(fixture.layers.windowLayers[handle]?.still) }
        XCTAssertTrue(fixture.layers.sharpWallpaper === fixture.pictures.image)
    }

    func testALatePictureIsNotWaitedForLongAndItsWindowShowsTheIcon() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.overview.open()
        await fixture.pictures.deliverNext()
        await fixture.pictures.letTheWaitEnd()

        XCTAssertEqual(fixture.layers.surface.opacity, 1)
        XCTAssertEqual(fixture.transitions.map(\.target), [1])
        let late = try XCTUnwrap(fixture.handles[0].compactMap { fixture.layers.windowLayers[$0] }.first {
            $0.still == nil
        })
        XCTAssertNotNil(late.root.backgroundColor)
        await fixture.pictures.deliverAll()
        XCTAssertNotNil(late.still)
        XCTAssertNil(late.root.backgroundColor)
        XCTAssertEqual(fixture.transitions.count, 1)
    }

    func testNeighboursGetPicturesOfTheSizeTheyAreShownIn() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.overview.open()
        await fixture.pictures.deliverAll()
        XCTAssertEqual(Set(fixture.pictures.asked.dropFirst(3)), ["4100 overview", "4101 overview"])
        XCTAssertTrue(fixture.previews.streams.isEmpty)
    }

    func testTheSharpPicturesGoWhenTheOverviewIsOpenAndTheLiveOnesAreThere() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        await fixture.openCompletely()
        XCTAssertNil(fixture.layers.sharpWallpaper)
        try await fixture.previews.waitForStarts(4)
        fixture.previews.completeAllStarts()
        let handle = fixture.handles[0][0]
        fixture.view.updateLayer()
        XCTAssertNotNil(fixture.layers.windowLayers[handle]?.still)
        fixture.view.updatePreview(try makeOverviewPreviewFrame(), for: handle)
        XCTAssertNil(fixture.layers.windowLayers[handle]?.still)
        XCTAssertNotNil(fixture.layers.windowLayers[handle]?.preview)
    }

    func testAPictureThatComesTooLateIsNotKept() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.overview.open()
        await fixture.pictures.letTheWaitEnd()
        fixture.finishAnimation()
        guard case .open = fixture.overview.state else { return XCTFail("The wait is bounded") }
        fixture.view.updatePreview(try makeOverviewPreviewFrame(), for: fixture.handles[0][0])
        await fixture.pictures.deliverAll()
        XCTAssertNil(fixture.layers.sharpWallpaper)
        XCTAssertNil(fixture.layers.windowLayers[fixture.handles[0][0]]?.still)
        XCTAssertNotNil(fixture.layers.windowLayers[fixture.handles[0][1]]?.still)
    }

    func testAClosingBeforeAnythingWasShownIsImmediate() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.overview.open()
        fixture.overview.toggle()
        XCTAssertFalse(fixture.overview.isOpen)
        XCTAssertTrue(fixture.transitions.isEmpty)
        await fixture.pictures.deliverAll()
        XCTAssertFalse(fixture.overview.isOpen)
        XCTAssertTrue(fixture.transitions.isEmpty)
        XCTAssertEqual(fixture.overview.stills?.isCapturing, false)
    }

    func testAGestureBeginsAtTheScreenHoweverFarTheFingersAreAndCatchesUp() async throws {
        for waited in [60.0, 1_000] {
            let fixture = try OverviewCameraFixture()
            defer { fixture.end() }
            XCTAssertTrue(fixture.overview.beginInteractiveTransition())
            fixture.overview.updateInteractiveTransition(cumulativeUnits: 0, timestamp: 1)
            fixture.overview.updateInteractiveTransition(cumulativeUnits: waited, timestamp: 1.05)
            XCTAssertEqual(fixture.layers.surface.opacity, 0)
            await fixture.pictures.deliverAll()
            XCTAssertEqual(fixture.layers.surface.opacity, 1)
            XCTAssertEqual(fixture.layers.presentationProgress, 0, "The first picture is the screen")
            var shown = [0.0]
            for step in 1 ... 40 {
                fixture.overview.updateInteractiveTransition(
                    cumulativeUnits: waited + Double(step) * 20, timestamp: 1.05 + Double(step) * 0.01
                )
                shown.append(fixture.overview.transitionProgress)
            }
            let steps = zip(shown.dropFirst(), shown).map(-)
            XCTAssertTrue(steps.allSatisfy { $0 >= 0 })
            XCTAssertLessThan(try XCTUnwrap(steps.max()), 0.25)
            XCTAssertGreaterThan(try XCTUnwrap(shown.last), 0.95)
            XCTAssertTrue(fixture.transitions.isEmpty)
        }
    }

    func testAGestureThatWentBackEndsAtTheScreen() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        XCTAssertTrue(fixture.overview.beginInteractiveTransition())
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 0, timestamp: 1)
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 60, timestamp: 1.05)
        await fixture.pictures.deliverAll()
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 30, timestamp: 1.06)
        XCTAssertEqual(fixture.overview.transitionProgress, 0)
        fixture.overview.updateInteractiveTransition(cumulativeUnits: -30, timestamp: 1.07)
        XCTAssertLessThan(fixture.overview.transitionProgress, 0)
    }

    func testAReleasedGestureGoesOnAtTheSpeedThatIsShown() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        XCTAssertTrue(fixture.overview.beginInteractiveTransition())
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 0, timestamp: 1)
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 150, timestamp: 1.05)
        await fixture.pictures.deliverAll()
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 180, timestamp: 1.06)
        XCTAssertEqual(fixture.overview.transitionProgress, 0.2, accuracy: 0.001)
        fixture.overview.endInteractiveTransition(timestamp: 1.06)
        let transition = try XCTUnwrap(fixture.transitions.first)
        XCTAssertEqual(transition.from, 0.2, accuracy: 0.001)
        XCTAssertEqual(transition.initialVelocity, 2 * 0.6 / 0.06, accuracy: 0.5)
    }

    func testTheWholeWayOfTheFingersDecidesWhereAReleasedGestureGoes() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        XCTAssertTrue(fixture.overview.beginInteractiveTransition())
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 0, timestamp: 1)
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 200, timestamp: 1.05)
        await fixture.pictures.deliverAll()
        XCTAssertEqual(fixture.overview.transitionProgress, 0)
        fixture.overview.endInteractiveTransition(timestamp: 2)
        XCTAssertEqual(fixture.transitions.map(\.target), [1])
        XCTAssertEqual(fixture.transitions.first?.initialVelocity, 0)
    }

    func testAGestureReleasedBeforeThePicturesAreThereStartsAtTheScreen() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        XCTAssertTrue(fixture.overview.beginInteractiveTransition())
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 0, timestamp: 1)
        fixture.overview.updateInteractiveTransition(cumulativeUnits: 1_000, timestamp: 1.05)
        fixture.overview.endInteractiveTransition(timestamp: 1.06)
        XCTAssertTrue(fixture.transitions.isEmpty)
        await fixture.pictures.deliverAll()
        XCTAssertEqual(fixture.transitions.map(\.target), [1])
        XCTAssertEqual(fixture.transitions.first?.from, 0)
        XCTAssertGreaterThan(try XCTUnwrap(fixture.transitions.first?.initialVelocity), 0)
    }

    func testAWindowThatOpensLaterLiesWhereItLiesOnTheScreen() async throws {
        for (order, expected) in [
            ([4_050, 4_001, 4_000], [4_000, 4_001, 4_050]),
            ([4_001, 4_050, 4_000], [4_000, 4_050, 4_001]),
            ([4_001, 4_000], [4_000, 4_001, 4_050])
        ] {
            let fixture = try OverviewCameraFixture(stills: false)
            defer { fixture.end() }
            fixture.windowsFromFront = [4_001, 4_000]
            fixture.controller.enableDwindleLayout()
            await fixture.openCompletely()
            _ = fixture.controller.workspaceManager.addWindow(
                AXWindowRef(element: AXUIElementCreateApplication(4_050), windowId: 4_050),
                pid: 4_050, windowId: 4_050, to: fixture.workspaceIds[0], mode: .floating
            )
            fixture.windowsFromFront = order
            fixture.overview.refreshCachedOverviewProjection(affectedWorkspaceIds: [fixture.workspaceIds[0]])
            func shown() -> [Int] { fixture.view.layout.workspaceSections[0].windowsFromBack.map(\.windowId) }
            XCTAssertEqual(shown(), expected)
            fixture.overview.dismiss(reason: .selection, targetWindow: fixture.handles[0][0], animated: true)
            XCTAssertEqual(shown().last, 4_000)
        }
    }

    func testAWindowThatOpensWhileClosingDoesNotCoverTheChosenOne() async throws {
        let fixture = try OverviewCameraFixture(stills: false)
        defer { fixture.end() }
        fixture.windowsFromFront = [4_001, 4_000]
        fixture.controller.enableDwindleLayout()
        await fixture.openCompletely()
        fixture.overview.dismiss(reason: .selection, targetWindow: fixture.handles[0][0], animated: true)
        _ = fixture.controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(4_050), windowId: 4_050),
            pid: 4_050, windowId: 4_050, to: fixture.workspaceIds[0], mode: .floating
        )
        fixture.overview.refreshCachedOverviewProjection(affectedWorkspaceIds: [fixture.workspaceIds[0]])
        XCTAssertEqual(fixture.view.layout.workspaceSections[0].windowsFromBack.last?.windowId, 4_000)
    }

    func testWithoutPermissionForPicturesTheOverviewFadesAtOnce() throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.pictures.isAvailable = false
        fixture.overview.open()
        XCTAssertEqual(fixture.view.animationStyle, .fade)
        XCTAssertEqual(fixture.transitions.map(\.target), [1])
        XCTAssertTrue(fixture.pictures.asked.isEmpty)
    }

    func testWindowsKeepTheOrderTheyHaveOnTheScreen() throws {
        let fixture = try OverviewCameraFixture(stills: false)
        defer { fixture.end() }
        fixture.windowsFromFront = [4_001, 7, 4_000]
        fixture.overview.open()
        func order() -> [Int] {
            fixture.view.layout.workspaceSections[0].windowsFromBack.map(\.windowId)
        }
        XCTAssertEqual(order(), [4_000, 4_001])
        fixture.finishAnimation()
        fixture.overview.dismiss(reason: .selection, targetWindow: fixture.handles[0][0], animated: true)
        XCTAssertEqual(order(), [4_001, 4_000])
    }

    func testTheOverviewLiesAboveWindowsAndBelowTheDockAndTheBar() throws {
        let fixture = try OverviewCameraFixture(stills: false)
        defer { fixture.end() }
        fixture.overview.open()
        let level = try XCTUnwrap(fixture.overview.windowSession.primaryOverviewWindow()).level
        XCTAssertGreaterThan(level, .modalPanel)
        XCTAssertLessThan(level.rawValue, Int(CGWindowLevelForKey(.dockWindow)))
        XCTAssertLessThan(level, .mainMenu)
    }

    func testTheGroundIsOpaqueInTheColourOfTheBackdropAndGoesWithTheRest() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        await fixture.openCompletely()
        fixture.view.updateLayer()
        let ground = try XCTUnwrap(fixture.layers.groundLayer)
        XCTAssertEqual(fixture.layers.surface.opacity, 1)
        XCTAssertTrue(fixture.panel.contentView?.layer === fixture.layers.surface)
        XCTAssertEqual(ground.backgroundColor?.alpha, 1)
        XCTAssertEqual(ground.backgroundColor?.components?.prefix(3).map { ($0 * 100).rounded() }, [5, 5, 8])
        XCTAssertTrue(fixture.panel.contentView?.subviews.first?.layer === ground)
        fixture.layers.revealScreen()
        XCTAssertNotNil(fixture.layers.surface.animation(forKey: OverviewLayerRenderer.fadeKey))
    }

    func testNothingDarkShowsWhileThePictureGivesWayToTheScreen() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        await fixture.openCompletely()
        fixture.view.updateLayer()
        let white = CGColor(gray: 1, alpha: 1)
        let root = fixture.layers.root
        for layer in root.sublayers ?? [] { layer.isHidden = true }
        root.backgroundColor = white
        let surface = try XCTUnwrap(fixture.panel.contentView?.layer)
        let screen = try OffscreenRenderer(surface, size: CGSize(width: 120, height: 80), behind: white)
        XCTAssertEqual(try screen.picture(at: CACurrentMediaTime()).pixel(x: 60, y: 40).red, 255)
        fixture.layers.revealScreen()
        CATransaction.flush()
        let start = CACurrentMediaTime()
        for step in 0 ... 8 {
            let shown = try screen.picture(at: start + Double(step) * 0.005).pixel(x: 60, y: 40)
            XCTAssertGreaterThan(shown.red, 250, "after \(step * 5) ms")
        }
    }
}
