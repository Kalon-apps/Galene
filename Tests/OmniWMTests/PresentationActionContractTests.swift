// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
@testable import OmniWM
import OmniWMAutomation
import OmniWMIPC
import XCTest

final class PresentationActionContractTests: XCTestCase {
    private let overview = HotkeyCommand.toggleOverview

    func testOverviewMetadataAndCommandIdentityRemainStable() throws {
        XCTAssertEqual(HotkeyCommand(direct: .toggleOverview), overview)
        let spec = try XCTUnwrap(ActionCatalog.spec(for: overview))
        XCTAssertEqual(ActionCatalog.spec(for: "toggleOverview"), spec)
        XCTAssertEqual(spec.id, "toggleOverview")
        XCTAssertEqual(spec.title, "Toggle Overview")
        XCTAssertEqual(overview.displayName, spec.title)
        XCTAssertEqual(overview.layoutCompatibility, .shared)
        XCTAssertEqual(spec.layoutCompatibility, .shared)
        XCTAssertNotNil(spec.ipcDescriptor)
        XCTAssertEqual(
            spec.defaultBinding,
            KeyBinding(keyCode: UInt32(kVK_ANSI_O), modifiers: UInt32(optionKey | shiftKey))
        )
        XCTAssertEqual(spec.category, .focus)
        XCTAssertEqual(spec.visibility, .normal)
        XCTAssertEqual(spec.ipcCommandName, .toggleOverview)
        XCTAssertEqual(spec.keywords, ["overview", "Toggle Overview", "toggleOverview"])
        XCTAssertEqual(Array(ActionCatalog.allSpecs().suffix(2).map(\.id)), ["toggleWorkspaceLayout", "toggleOverview"])
    }

    func testSavedOverviewBindingEncodesOnlyActionIDAndTrigger() throws {
        let spec = try XCTUnwrap(ActionCatalog.spec(for: overview))
        let binding = HotkeyBinding(id: spec.id, command: overview, binding: spec.defaultBinding)
        let encoded = try JSONEncoder().encode(binding)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["id", "binding"])
        XCTAssertEqual(object["id"] as? String, spec.id)
        XCTAssertEqual(try JSONDecoder().decode(HotkeyBinding.self, from: encoded), binding)
        let persisted = PersistedHotkeyBinding(id: spec.id, trigger: binding.binding)
        let saved = try JSONEncoder().encode(persisted)
        XCTAssertEqual(try JSONDecoder().decode(PersistedHotkeyBinding.self, from: saved), persisted)
    }

    func testInputDiagnosticsUseRegisteredTitlesAndActionIDs() {
        let chord = KeyBinding(
            keyCode: UInt32(kVK_ANSI_A),
            modifiers: KeySymbolMapper.hyperModifiers,
            sidedModifiers: SidedModifiers(left: KeySymbolMapper.hyperModifiers)
        )
        let bindings = [
            HotkeyBinding(id: "toggleOverview", command: overview, binding: chord),
            HotkeyBinding(id: "openSettings", command: .openSettings, binding: chord)
        ]
        let facts = HotkeyCenter.bindingFacts(for: bindings)
        let titles = ["Toggle Overview", HotkeyCommand.openSettings.displayName]
        XCTAssertEqual(facts.map(\.command), titles)
        XCTAssertEqual(facts.map(\.route), Array(repeating: "unregistered(duplicateBinding)", count: titles.count))
        let issues = SidedHyperBindingDetector.issues(currentBindings: bindings)
        XCTAssertEqual(issues.map(\.id), bindings.map { "hotkey-sided-hyper:\($0.id)" })
        XCTAssertEqual(issues.map(\.title), titles.map { "Hyper shortcut may not fire: \($0)" })
    }

    func testOverviewIPCEncodingAndUnregisteredFallbackAreUnchanged() throws {
        let request = IPCCommandRequest(.toggleOverview)
        let encoded = try JSONEncoder().encode(request)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(object["name"] as? String, "toggle-overview")
        XCTAssertEqual(try JSONDecoder().decode(IPCCommandRequest.self, from: encoded), request)
        let unregistered = HotkeyCommand.workspace(.swapWithMonitor(.left))
        XCTAssertNil(ActionCatalog.spec(for: unregistered))
        XCTAssertEqual(unregistered.displayName, String(describing: unregistered))
        XCTAssertNil(ActionCatalog.spec(for: HotkeyCommand.workspace(.moveWorkspaceToMonitor(.left)))?.ipcCommandName)
    }
}
