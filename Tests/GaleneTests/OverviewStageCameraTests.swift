// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import Galene
import XCTest

final class OverviewStageCameraTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let landing = CGRect(x: 480, y: -700, width: 640, height: 400)

    func testTheChosenWorkspaceFillsTheScreenAtRestAndTheOpenOverviewIsUntouched() throws {
        let camera = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen))
        assertFrame(camera.transform(at: 0).project(rect: landing), screen)
        XCTAssertEqual(camera.transform(at: 1), .identity)
    }

    func testWindowAndWallpaperKeepTheirRatioAtEveryStep() throws {
        let camera = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen))
        let window = CGRect(x: 500, y: -680, width: 300, height: 360)
        for progress in [-0.2, 0, 0.1, 0.5, 0.9, 1, 1.2] {
            let transform = camera.transform(at: progress)
            let wallpaper = transform.project(rect: landing)
            let shown = transform.project(rect: window)
            XCTAssertEqual(shown.width / wallpaper.width, window.width / landing.width, accuracy: 1e-12)
            XCTAssertEqual(shown.height / wallpaper.height, window.height / landing.height, accuracy: 1e-12)
            XCTAssertEqual(
                (shown.minX - wallpaper.minX) / wallpaper.width, (window.minX - landing.minX) / landing.width,
                accuracy: 1e-12
            )
        }
    }

    func testEveryPointRunsOnAStraightLine() throws {
        let camera = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen))
        let start = camera.transform(at: 0).project(rect: landing)
        for progress in [0.25, 0.5, 0.8] {
            let shown = camera.transform(at: progress).project(rect: landing)
            XCTAssertEqual(shown.minX, start.minX + (landing.minX - start.minX) * progress, accuracy: 1e-9)
            XCTAssertEqual(shown.maxY, start.maxY + (landing.maxY - start.maxY) * progress, accuracy: 1e-9)
        }
    }

    func testAnEmptyLandingHasNoCamera() {
        XCTAssertNil(OverviewStageCamera(landing: .zero, screen: screen))
        XCTAssertNil(OverviewStageCamera(landing: landing, screen: .zero))
        XCTAssertEqual(OverviewStageCamera.still.transform(at: 0), .identity)
    }

    func testAnInterruptedMovementGoesOnFromWhereThePictureIs() throws {
        let shown = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen)).transform(at: 0.4)
        let next = landing.offsetBy(dx: 0, dy: 500)
        var camera = try XCTUnwrap(OverviewStageCamera(landing: next, screen: screen))
        camera.grip = .init(progress: 0.4, transform: shown)
        assertFrame(camera.transform(at: 0.4).project(rect: landing), shown.project(rect: landing))
        assertFrame(camera.transform(at: 0).project(rect: next), screen)
        XCTAssertEqual(camera.transform(at: 1).scale, 1, accuracy: 1e-12)
        assertFrame(camera.transform(at: 1).project(rect: landing), landing)
    }

    func testANewAimIsReachedWithoutEverGoingFartherThanItWasOff() throws {
        let plain = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen))
        for (from, target, speed) in [(0.8, 1.0, 3.0), (0.7, 1, 9), (0.95, 1, 9), (0.95, 1, -4), (0.2, 0, -9)] {
            let transition = OverviewNativeTransition(
                generation: 1, startTime: 0, from: from, to: target, initialVelocity: speed,
                response: OverviewNativeTransition.compressedResponse(forReleaseVelocity: speed)
            )
            for aimed in stride(from: 0, to: transition.duration, by: 0.001) {
                let progress = transition.value(at: aimed)
                var camera = plain
                let shown = plain.transform(at: progress).movingContent(by: CGPoint(x: 0, y: 40))
                camera.grip = .init(progress: progress, transform: shown, steering: aimed ... transition.duration)
                XCTAssertEqual(
                    camera.transform(at: progress, aimed).translation.y, shown.translation.y, accuracy: 1e-6
                )
                let off = abs(shown.translation.y - plain.transform(at: progress).translation.y)
                for later in stride(from: aimed, through: transition.duration, by: 0.001) {
                    let now = transition.value(at: later)
                    let away = abs(camera.transform(at: now, later).translation.y - plain.transform(at: now).translation.y)
                    guard away <= off + 1e-9 else { return XCTFail("\(from) \(speed) \(aimed) \(later) \(away)") }
                }
                XCTAssertEqual(camera.transform(at: target), plain.transform(at: target))
            }
        }
    }

    func testAGripOnTheStraightLineChangesNothing() throws {
        let plain = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen))
        for grip in [0.001, 0.4, 0.999, 1] {
            var held = plain
            held.grip = .init(progress: grip, transform: plain.transform(at: grip))
            for progress in [0, 0.3, 0.7, 1] {
                assertFrame(
                    held.transform(at: progress).project(rect: landing),
                    plain.transform(at: progress).project(rect: landing)
                )
            }
        }
    }

    func testScrolledContentIsMadeUpForByTheCamera() throws {
        let transform = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen)).transform(at: 0.3)
        let offset = CGPoint(x: 0, y: 120)
        assertFrame(
            transform.movingContent(by: offset).project(rect: landing),
            transform.project(rect: landing.offsetBy(dx: offset.x, dy: offset.y))
        )
    }

    func testLabelsAppearLastAndLeaveFirst() {
        XCTAssertEqual(OverviewStageCamera.labelOpacity(at: 0), 0)
        XCTAssertEqual(OverviewStageCamera.labelOpacity(at: 0.75), 0)
        XCTAssertEqual(OverviewStageCamera.labelOpacity(at: 0.875), 0.5)
        XCTAssertEqual(OverviewStageCamera.labelOpacity(at: 1), 1)
        XCTAssertEqual(OverviewStageCamera.labelOpacity(at: 1.2), 1)
    }

    func testUnprojectingReturnsThePointUnderThePointer() throws {
        let transform = try XCTUnwrap(OverviewStageCamera(landing: landing, screen: screen)).transform(at: 0.3)
        let point = CGPoint(x: 512, y: -333)
        let shown = transform.project(rect: CGRect(origin: point, size: CGSize(width: 10, height: 20)))
        let back = transform.unproject(rect: shown)
        assertFrame(back, CGRect(origin: point, size: CGSize(width: 10, height: 20)))
    }

    private func assertFrame(_ frame: CGRect, _ expected: CGRect, line: UInt = #line) {
        XCTAssertEqual(frame.minX, expected.minX, accuracy: 1e-9, line: line)
        XCTAssertEqual(frame.minY, expected.minY, accuracy: 1e-9, line: line)
        XCTAssertEqual(frame.width, expected.width, accuracy: 1e-9, line: line)
        XCTAssertEqual(frame.height, expected.height, accuracy: 1e-9, line: line)
    }
}
