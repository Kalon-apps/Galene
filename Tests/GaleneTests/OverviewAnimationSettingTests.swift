// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import QuartzCore
import XCTest

@MainActor
final class OverviewAnimationSettingTests: XCTestCase {
    func testFadeMovesNothingAndOnlyChangesOpacity() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.controller.settings.overview.animation = .fade
        fixture.overview.open()
        XCTAssertEqual(fixture.layers.surface.opacity, 0)
        await fixture.pictures.deliverAll()
        XCTAssertEqual(fixture.transitions.map(\.target), [1])
        XCTAssertFalse(fixture.pictures.asked.contains { $0.hasSuffix("screen") || $0 == "wallpaper" })
        XCTAssertTrue(CATransform3DIsIdentity(fixture.layers.stage.transform))
        XCTAssertEqual(fixture.layers.stageCamera, .still)
        fixture.finishAnimation()
        fixture.view.updateLayer()

        let places = fixture.layers.windowLayers.mapValues(\.root.frame)
        let content = fixture.layers.content.frame
        fixture.windowsAreInPlace = false
        fixture.overview.input.selectAndActivateWindow(fixture.handles[1][1])
        XCTAssertFalse(fixture.layers.holdsCover)
        XCTAssertEqual(fixture.layers.stageCamera, .still)
        XCTAssertEqual(fixture.layers.windowLayers.mapValues(\.root.frame), places)
        XCTAssertEqual(fixture.layers.content.frame, content)
        XCTAssertEqual(fixture.transitions.map(\.target), [1, 0])
        fixture.finishAnimation()
        XCTAssertFalse(fixture.overview.isOpen)
    }

    func testNoneIsThereAndGoneAtOnce() async throws {
        let fixture = try OverviewCameraFixture()
        defer { fixture.end() }
        fixture.controller.settings.overview.animation = .none
        fixture.overview.open()
        guard case .open = fixture.overview.state else { return XCTFail("None does not wait") }
        fixture.view.updateLayer()
        XCTAssertEqual(fixture.layers.surface.opacity, 1)
        XCTAssertEqual(fixture.layers.presentationProgress, 1)
        XCTAssertFalse(fixture.overview.beginInteractiveTransition())
        await fixture.pictures.deliverAll()
        XCTAssertFalse(fixture.pictures.asked.isEmpty)
        XCTAssertFalse(fixture.pictures.asked.contains { $0.hasSuffix("screen") })
        fixture.overview.input.selectAndActivateWindow(fixture.handles[0][1])
        XCTAssertFalse(fixture.overview.isOpen)
        XCTAssertTrue(fixture.transitions.isEmpty)
    }

    func testAnimationsOffMeansNoneWhateverIsChosen() throws {
        for style in OverviewAnimationStyle.allCases {
            let fixture = try OverviewCameraFixture()
            defer { fixture.end() }
            fixture.controller.settings.overview.animation = style
            fixture.controller.motionPolicy.animationsEnabled = false
            fixture.overview.open()
            guard case .open = fixture.overview.state else { return XCTFail("\(style)") }
            XCTAssertTrue(fixture.transitions.isEmpty)
        }
    }
}
