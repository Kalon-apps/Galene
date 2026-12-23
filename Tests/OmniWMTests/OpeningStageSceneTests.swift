// SPDX-License-Identifier: GPL-2.0-only

import AppKit
@testable import OmniWM
import XCTest

/// What the cover shows: exactly what is on the screen, in the same order.
@MainActor
final class OpeningStageSceneTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)

    private func window(
        _ id: Int, pid: pid_t = 10, layer: Int = 0, alpha: Double = 1, owner: String = "App",
        frame: CGRect = CGRect(x: 100, y: 100, width: 600, height: 400)
    ) -> [String: Any] {
        [
            kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid,
            kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: frame.dictionaryRepresentation
        ]
    }

    private func shown(_ windows: [[String: Any]], leavingOut: Int? = nil) -> [Int]? {
        OpeningStage.Scene(
            workspaceId: WorkspaceDescriptor.ID(), displayId: 1, frame: screen, windows: windows,
            leavingOut: leavingOut, ownPid: 99, toAppKit: { $0 }
        )?.tiles.map(\.token.windowId)
    }

    func testTheFrontWindowIsDrawnLast() {
        XCTAssertEqual(shown([window(1), window(2), window(3)]), [3, 2, 1])
    }

    func testTheNewWindowIsNotPartOfTheOldPicture() {
        XCTAssertEqual(shown([window(1), window(2)], leavingOut: 1), [2])
    }

    func testWallpaperAndDesktopIconsLieBehindAndBarsAreLeftOut() {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        let wallpaper = Int(CGWindowLevelForKey(.desktopWindow))
        let scene = OpeningStage.Scene(
            workspaceId: WorkspaceDescriptor.ID(), displayId: 1, frame: screen,
            windows: [window(1, layer: 25), window(2), window(3, layer: icons), window(4, layer: wallpaper)],
            leavingOut: nil, ownPid: 99, toAppKit: { $0 }
        )
        XCTAssertEqual(scene?.tiles.map(\.token.windowId), [2])
        XCTAssertEqual(scene?.backdrop, [4, 3])
    }

    func testOwnAndInvisibleWindowsAreLeftOut() {
        XCTAssertEqual(shown([window(1, pid: 99), window(2, alpha: 0), window(3)]), [3])
    }

    /// macOS lists a strip behind the menu bar that belongs to no app and cannot be pictured.
    func testTheStripOfTheWindowServerIsLeftOut() {
        let layer = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
        let strip = CGRect(x: 0, y: 0, width: 1500, height: 83)
        XCTAssertEqual(shown([window(1), window(2, layer: layer, owner: "Window Server", frame: strip)]), [1])
    }

    func testWindowsParkedAtTheEdgeAreLeftOut() {
        let parked = CGRect(x: 1499, y: 100, width: 600, height: 400)
        let halfVisible = CGRect(x: 1200, y: 100, width: 600, height: 400)
        XCTAssertEqual(shown([window(1, frame: parked), window(2, frame: halfVisible)]), [2])
    }

    func testOnlyTheShadowsOfWindowsParkedNearbyAreShown() {
        let parked = CGRect(x: 1499, y: 100, width: 600, height: 400), far = CGRect(x: 1600, y: 100, width: 600, height: 400)
        let scene = OpeningStage.Scene(
            workspaceId: WorkspaceDescriptor.ID(), displayId: 1, frame: screen,
            windows: [window(1), window(2, frame: parked), window(3, frame: far)], leavingOut: nil, ownPid: 99, toAppKit: { $0 }
        )
        XCTAssertEqual(scene?.parked, [parked])
    }

    func testTooManyWindowsMeanNoCover() {
        let most = OpeningStage.Scene.mostTiles
        XCTAssertEqual(shown((1 ... most).map { window($0) })?.count, most)
        XCTAssertNil(shown((1 ... most + 1).map { window($0) }))
    }
}
