// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import Galene
import GaleneIPC
import XCTest

@MainActor
final class OpenSettingsCommandTests: XCTestCase {
    func testOneCatalogCommandReachesShortcutsTheCLIAndLuau() async throws {
        let request = try XCTUnwrap(IPCCommandRequest(commandWords: ["open-settings"]))
        XCTAssertEqual(request, .init(.openSettings))
        XCTAssertNil(IPCCommandRequest(commandWords: ["open-settings", "hotkeys"]))
        XCTAssertEqual(HotkeyCommand(direct: request.command), .openSettings)
        XCTAssertTrue(IPCAutomationManifest.commandDescriptors.contains {
            $0.name == .openSettings && $0.arguments.isEmpty
        })
        let spec = try XCTUnwrap(ActionCatalog.allSpecs().first { $0.command == .openSettings })
        XCTAssertEqual(spec.ipcCommandName, .openSettings)
        XCTAssertEqual(spec.layoutCompatibility, .shared)
        XCTAssertEqual(spec.defaultBinding, .unassigned)
        XCTAssertEqual(HotkeyBindingRegistry.defaultBinding(for: spec.id)?.binding, .unassigned)
        let hyperComma = KeyBinding(keyCode: UInt32(kVK_ANSI_Comma), modifiers: HyperKeyModifiers.default.carbonMask)
        let savedBindings = try HotkeyBindingRegistry.resolve([.init(id: spec.id, binding: hyperComma)])
        XCTAssertEqual(savedBindings.first { $0.id == spec.id }?.binding, .chord(hyperComma))
        let evaluation = try await ConfigScriptLoader().evaluate(
            Data("omniwm.keymap.set('Hyper+Comma', omniwm.cmd.openSettings())".utf8),
            hyperMask: HyperKeyModifiers.default.carbonMask
        )
        XCTAssertEqual(evaluation.bindings.map(\.command), [.openSettings])
        XCTAssertEqual(evaluation.bindings.map(\.chord), [hyperComma])
    }

    func testTheCommandKeepsTheSharedGuards() throws {
        XCTAssertTrue(CommandHandler.shouldIgnoreCommand(.openSettings, isOverviewOpen: true))
        XCTAssertFalse(CommandHandler.shouldIgnoreCommand(.openSettings, isOverviewOpen: false))
        let controller = WindowAdmissionTestSupport.controller(prefix: "OpenSettingsCommandTests")
        controller.isEnabled = false

        XCTAssertEqual(controller.commandHandler.performCommand(.openSettings), .ignoredDisabled)
        XCTAssertNil(controller.settingsWindowController.window)
    }
}
