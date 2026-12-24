// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import SwiftUI
import XCTest

@MainActor
final class AboutSettingsPageTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testThePageIsTheLastDestinationAndIsFoundBySearch() {
        XCTAssertEqual(SettingsSectionGroup.support.sections.last, .about)
        for word in ["about", "version", "license", "credits"] {
            XCTAssertTrue(SettingsSearchIndex.results(for: word).contains { $0.route.section == .about }, word)
        }
    }

    func testItNamesTheVersionTheLicenseAndTheOrigin() {
        XCTAssertEqual(AboutSettingsPage.version("0.9.6", build: "92", commit: "abc1234"), "0.9.6, build 92 (abc1234)")
        XCTAssertTrue(AboutSettingsPage.license.contains("v2.0 only"))
        XCTAssertTrue(AboutSettingsPage.origin.contains("OmniNull"))
        XCTAssertEqual(AboutSettingsPage.source.absoluteString, "https://github.com/Kalon-apps/Galene")
        for part in ["Luau", "Lua", "swift-toml", "toml++"] { XCTAssertTrue(AboutSettingsPage.parts.contains(part)) }
    }

    func testThePicturesAreThereAndOldOnesAreGone() throws {
        let icon = try XCTUnwrap(OwnPicture.icon(resources: root.appendingPathComponent("Resources")))
        XCTAssertTrue(Set(icon.representations.map(\.pixelsWide)).isSuperset(of: [32, 64, 128, 256, 512, 1024]))
        for app in ["galene"] + AboutSettingsPage.family.map(\.mark) {
            XCTAssertEqual(OwnPicture.mark(app)?.isTemplate, true, app)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Scripts/make-icon.swift").path))
    }

    func testThePageAndThePermissionsWindowAreDrawnInLightAndDark() throws {
        let icon = OwnPicture.icon(resources: root.appendingPathComponent("Resources"))
        let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: state) }
        let model = LaunchPermissionsModel(
            environment: LaunchPermissionEnvironment(
                accessibilityGranted: { true }, requestAccessibility: {},
                inputMonitoringGranted: { false }, requestInputMonitoring: {},
                screenRecordingGranted: { false }, requestScreenRecording: {}
            ),
            runtimeState: RuntimeStateStore(directory: state, deferSaves: false)
        )
        for dark in [false, true] {
            let shade = dark ? "dark" : "light"
            try draw(AboutSettingsPage(icon: icon), CGSize(width: 820, height: 660), dark, "about-\(shade)")
            try draw(AboutSettingsPage(icon: icon), CGSize(width: 540, height: 660), dark, "about-narrow-\(shade)")
            try draw(
                LaunchPermissionsView(model: model, icon: icon, onStart: {}, onQuit: {}),
                CGSize(width: 640, height: 500), dark, "permissions-\(shade)"
            )
        }
    }

    private func draw(_ content: some View, _ size: CGSize, _ dark: Bool, _ name: String) throws {
        let view = NSHostingView(rootView: content.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)))
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false
        )
        window.appearance = view.appearance
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        XCTAssertGreaterThan(bitmap.pixelsWide, 0)
        if let path = ProcessInfo.processInfo.environment["GALENE_ABOUT_PREVIEW_DIR"] {
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: path).appendingPathComponent("galene-\(name).png"))
        }
        withExtendedLifetime(window) {}
    }
}
