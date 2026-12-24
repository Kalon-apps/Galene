// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import CoreGraphics
import Foundation
@testable import Galene
import XCTest

@MainActor
final class NamedKeyModeTests: XCTestCase {
    private let keyH = UInt32(kVK_ANSI_H)
    private let keyL = UInt32(kVK_ANSI_L)
    private let keyX = UInt32(kVK_ANSI_X)
    private let keyEscape = UInt32(kVK_Escape)
    private let shift = CGEventFlags.maskShift.rawValue
    private let resizeKeys = "local resize = galene.keymap.mode('resize')\n"
        + "galene.keymap.set('H', galene.cmd.focus('left'), { mode = 'resize' })\n"

    private func key(_ code: UInt32, modifiers: Int = 0) -> KeyBinding {
        KeyBinding(keyCode: code, modifiers: UInt32(modifiers))
    }

    private func modes() -> NamedKeyModes {
        NamedKeyModes([
            NamedKeyModes.Mode(id: 1, name: "resize", entries: [
                KeyboardModeTable.Entry(binding: key(keyH), command: .focus(.left)),
                KeyboardModeTable.Entry(binding: key(keyH, modifiers: shiftKey), command: .focus(.up))
            ]),
            NamedKeyModes.Mode(id: 2, name: "move", entries: [
                KeyboardModeTable.Entry(binding: key(keyH), command: .move(.left))
            ])
        ])
    }

    private func evaluate(_ source: String) async throws -> ConfigScriptEvaluation {
        try await ConfigScriptLoader().evaluate(Data(source.utf8), hyperMask: HyperKeyModifiers.default.carbonMask)
    }

    private func refusal(_ source: String) async -> String? {
        do {
            _ = try await evaluate(source)
            return nil
        } catch let error as ConfigScriptError {
            return error.message
        } catch {
            return "\(error)"
        }
    }

    private func script(for controller: WMController) -> ConfigScriptController {
        let script = ConfigScriptController(
            fileURL: controller.settings.settingsFileURL.deletingLastPathComponent()
                .appendingPathComponent("init.luau"),
            settings: controller.settings,
            wmController: controller
        ) { [weak controller] resolution in
            guard let controller else { return }
            controller.updateHotkeyBindings(controller.settings.hotkeyBindings, scriptResolution: resolution)
        }
        controller.configScript = script
        return script
    }

    private func publish(_ source: String, into script: ConfigScriptController) async throws {
        let evaluation = try await evaluate(source)
        XCTAssertTrue(script.apply(
            ConfigScriptLoad(versions: [:], result: .success(evaluation)),
            hyperMask: HyperKeyModifiers.default.carbonMask
        ))
    }

    func testEachModeGivesTheSameKeyItsOwnCommand() {
        let modes = modes()
        for (index, expected) in [(0, HotkeyCommand.focus(.left)), (1, .move(.left))] {
            var input = KeyboardModeInput(state: .named(index))
            let decision = input.handleNamedKeyDown(keyCode: keyH, rawFlags: 0, mode: index, in: modes)
            XCTAssertEqual(decision, KeyboardModeInput.Decision(consumed: true, command: expected))
            XCTAssertEqual(input.state, .named(index))
        }
        var input = KeyboardModeInput(state: .named(0))
        XCTAssertEqual(
            input.handleNamedKeyDown(keyCode: keyH, rawFlags: shift, mode: 0, in: modes),
            KeyboardModeInput.Decision(consumed: true, command: .focus(.up))
        )
        XCTAssertEqual(
            input.handleNamedKeyDown(keyCode: keyH, rawFlags: CGEventFlags.maskAlphaShift.rawValue, mode: 0, in: modes),
            KeyboardModeInput.Decision(consumed: true, command: .focus(.left))
        )
    }

    func testUnboundKeysAndCommandChordsPassThroughAndEscapeLeaves() {
        let modes = modes()
        var input = KeyboardModeInput(state: .named(1))
        XCTAssertEqual(input.handleNamedKeyDown(keyCode: keyX, rawFlags: 0, mode: 1, in: modes), .init())
        XCTAssertEqual(input.handleNamedKeyDown(keyCode: keyH, rawFlags: shift, mode: 1, in: modes), .init())
        for flag in [CGEventFlags.maskCommand, .maskControl, .maskAlternate] {
            XCTAssertEqual(
                input.handleNamedKeyDown(keyCode: keyH, rawFlags: flag.rawValue, mode: 1, in: modes),
                .init()
            )
        }
        XCTAssertEqual(input.state, .named(1))
        XCTAssertTrue(input.capturesKeys)
        XCTAssertEqual(input.kind, .named)
        XCTAssertEqual(
            input.handleNamedKeyDown(keyCode: keyEscape, rawFlags: shift, mode: 1, in: modes),
            KeyboardModeInput.Decision(consumed: true)
        )
        XCTAssertEqual(input.state, .normal)
    }

    func testTheTableAcceptsUnsidedModifierChordsAndValidNames() {
        for modifiers in [0, shiftKey, controlKey, optionKey, cmdKey, shiftKey | controlKey | optionKey | cmdKey] {
            XCTAssertNotNil(NamedKeyModes.slot(for: key(keyH, modifiers: modifiers)))
        }
        let control = UInt32(controlKey)
        XCTAssertNil(NamedKeyModes.slot(for: KeyBinding(
            keyCode: keyH, modifiers: control, sidedModifiers: SidedModifiers(left: control)
        )))
        XCTAssertNil(NamedKeyModes.slot(for: key(keyEscape)))
        for modifier in [kVK_Shift, kVK_RightShift, kVK_Control, kVK_Option, kVK_Command, kVK_CapsLock, kVK_Function] {
            XCTAssertNil(NamedKeyModes.slot(for: key(UInt32(modifier))), "\(modifier)")
        }
        XCTAssertNil(modes().command(in: 0, keyCode: UInt32(UInt8.max), rawFlags: 0))
        for name in ["resize", "a", "move-2", "x_y", String(repeating: "m", count: NamedKeyModes.nameLimit)] {
            XCTAssertTrue(NamedKeyModes.isValidName(name), name)
        }
        for name in [
            "",
            "Resize",
            "2fast",
            "a b",
            "window",
            "normal",
            "paused",
            "prefix",
            String(repeating: "m", count: NamedKeyModes.nameLimit + 1)
        ] {
            XCTAssertFalse(NamedKeyModes.isValidName(name), name)
        }
    }

    func testEnteringNeedsACurrentModeAndCaptureAndANewTableLeavesIt() {
        let center = HotkeyCenter()
        center.start()
        defer { center.stop() }
        center.updateNamedKeyModes(modes())
        XCTAssertEqual(center.enterNamedKeyMode(Int.max), .refused)
        center.isKeyboardModeArmingBlocked = { true }
        XCTAssertEqual(center.enterNamedKeyMode(2), .refused)
        center.isKeyboardModeArmingBlocked = { false }
        let captureAvailable = center.hyperTriggerTap != nil
        XCTAssertEqual(center.enterNamedKeyMode(2), captureAvailable ? .entered : .refused)
        XCTAssertEqual(center.enterNamedKeyMode(2), captureAvailable ? .alreadyActive : .refused)
        center.keyboardModeInput.state = .named(1)
        XCTAssertEqual(center.activeNamedKeyMode?.name, "move")
        XCTAssertEqual(center.keyboardModeKind, .named)
        center.updateNamedKeyModes(NamedKeyModes())
        XCTAssertEqual(center.keyboardModeKind, .normal)
        XCTAssertNil(center.activeNamedKeyMode)
    }

    func testAnExitKeyInAModeLeavesBeforeTheNextKeyArrives() {
        let keyQ = UInt32(kVK_ANSI_Q)
        let center = HotkeyCenter()
        var routed: [HotkeyCommand] = []
        center.onCommand = { routed.append($0.command) }
        center.updateNamedKeyModes(NamedKeyModes([NamedKeyModes.Mode(id: 1, name: "move", entries: [
            KeyboardModeTable.Entry(binding: key(keyQ), command: .keyboardMode(.exit)),
            KeyboardModeTable.Entry(binding: key(keyH), command: .move(.left))
        ])]))
        center.keyboardModeInput.state = .named(0)
        XCTAssertTrue(center.dispatchCommandKeyDown(keyCode: keyQ, rawFlags: 0))
        XCTAssertEqual(center.keyboardModeKind, .normal)
        XCTAssertFalse(center.dispatchCommandKeyDown(keyCode: keyH, rawFlags: 0))
        XCTAssertEqual(routed, [])
    }

    func testAnEntryShortcutRoutesInsideTheHotkeyOwner() {
        let center = HotkeyCenter()
        var routed: [HotkeyCommand] = []
        center.onCommand = { routed.append($0.command) }
        center.updateNamedKeyModes(modes())
        center.routeHotkeyInvocation(HotkeyInvocation(command: .namedKeyMode(1)))
        center.routeHotkeyInvocation(HotkeyInvocation(command: .focus(.left)))
        XCTAssertEqual(routed, [.focus(.left)])
    }

    func testTheScriptDeclaresModesAndTheirKeys() async throws {
        let evaluation = try await evaluate(resizeKeys + """
        local move = galene.keymap.mode('move')
        galene.keymap.set('Control+Option+Shift+Y', resize)
        galene.keymap.set('H', galene.cmd.move('left'), { mode = 'move' })
        galene.keymap.set('Shift+L', function() end, { mode = 'move', reads = { 'windows' } })
        """)
        XCTAssertEqual(evaluation.namedModes.map(\.name), ["resize", "move"])
        let ids = evaluation.namedModes.map(\.id)
        let entry = try XCTUnwrap(evaluation.bindings.first { $0.mode == nil })
        XCTAssertEqual(entry.command, .namedKeyMode(ids[0]))
        let named = evaluation.bindings.filter { $0.mode != nil }
        XCTAssertEqual(named.map(\.mode), [ids[0], ids[1], ids[1]])
        XCTAssertEqual(named.map(\.modeName), ["resize", "move", "move"])
        XCTAssertEqual(named.map(\.chord), [key(keyH), key(keyH), key(keyL, modifiers: shiftKey)])
        XCTAssertEqual(named.last?.reads, [.windows])
    }

    func testALabelNamesAShortcutInSettingsAndTheModeGuide() async throws {
        let evaluation = try await evaluate("""
        local leader = galene.keymap.mode('leader')
        galene.keymap.set('Control+Option+Shift+Y', leader)
        galene.keymap.set('C', function() end, { mode = 'leader', label = 'Workspace 2' })
        galene.keymap.set('B', function() end, { mode = 'leader' })
        galene.keymap.set('H', galene.cmd.focus('left'), { mode = 'leader', label = 'Look Left' })
        galene.keymap.set('L', galene.cmd.focus('left'), { mode = 'leader', label = 'Peek Left' })
        galene.keymap.set('K', galene.cmd.focus('left'), { mode = 'leader' })
        """)
        func row(_ code: Int) throws -> ConfigScriptBinding {
            try XCTUnwrap(evaluation.bindings.first { $0.chord == key(UInt32(code)) })
        }
        XCTAssertEqual(try row(kVK_ANSI_C).label, "Workspace 2")
        XCTAssertEqual(try row(kVK_ANSI_C).commandText, "Workspace 2")
        XCTAssertNil(try row(kVK_ANSI_B).label)
        XCTAssertEqual(try row(kVK_ANSI_B).commandText, "Script Function")
        XCTAssertEqual(try row(kVK_ANSI_B).command.displayName, "Script Function")

        let settings = InputControllerTestSupport.controller(for: self).settings
        let mask = HyperKeyModifiers.default.carbonMask
        let validated = ConfigScriptValidatedShortcuts(evaluation.bindings, parsedWith: mask, hyperMask: mask)
        XCTAssertNil(validated.error)
        let resolution = validated.resolve(base: [], modes: evaluation.namedModes, settings: settings)
        let leader = try XCTUnwrap(evaluation.namedModes.first?.id)
        func label(_ code: Int) -> String? {
            resolution.commandLabels[KeyboardModeLabelKey(modeID: leader, binding: key(UInt32(code)))]
        }
        XCTAssertEqual(label(kVK_ANSI_C), "Workspace 2")
        XCTAssertNil(label(kVK_ANSI_B))
        XCTAssertEqual(label(kVK_ANSI_H), "Look Left")
        XCTAssertEqual(label(kVK_ANSI_L), "Peek Left")
        XCTAssertNil(label(kVK_ANSI_K))
    }

    func testDeclarationErrorsNameTheProblem() async {
        let cases: [(String, String)] = [
            ("galene.keymap.set('H', galene.cmd.focus('left'), { mode = 'resize' })", "isn't declared"),
            ("galene.keymap.mode('Resize')", "lowercase"),
            ("galene.keymap.mode('window')", "can't be normal, paused, prefix or window"),
            ("galene.keymap.mode('resize') galene.keymap.mode('resize')", "already declared"),
            (resizeKeys + "galene.keymap.set('H', galene.cmd.focus('right'), { mode = 'resize' })", "already bound"),
            (resizeKeys + "galene.keymap.set('Escape', galene.cmd.focus('right'), { mode = 'resize' })", "one key"),
            (
                resizeKeys + "galene.keymap.set('LeftControl+L', galene.cmd.focus('right'), { mode = 'resize' })",
                "'LeftControl+L' in mode resize must be one key other than Escape with optional unsided"
            ),
            (
                resizeKeys + "galene.keymap.set('L', galene.cmd.focus('right'), { mode = 'resize', modeKey = 'J' })",
                "modeKey or mode, not both"
            ),
            ("galene.keymap.mode('idle')", "has no keys"),
            (
                resizeKeys + "galene.keymap.set('LeftShift', galene.cmd.focus('right'), { mode = 'resize' })",
                "one key"
            )
        ]
        for (source, expected) in cases {
            let message = await refusal(source)
            XCTAssertTrue(message?.contains(expected) == true, "\(source): \(message ?? "accepted")")
        }
    }

    func testModeAndKeyLimitsComeFromTheTable() async {
        let modes = (0 ... NamedKeyModes.modeLimit).map { index in
            "galene.keymap.mode('m\(index)') galene.keymap.set('H', galene.cmd.focus('left'), { mode = 'm\(index)' })"
        }
        let tooMany = await refusal(modes.joined(separator: "\n"))
        XCTAssertTrue(tooMany?.contains("at most \(NamedKeyModes.modeLimit) modes") == true, tooMany ?? "accepted")
        let plain = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".map(String.init)
        let names = plain + plain.map { "Shift+" + $0 }
        XCTAssertGreaterThan(names.count, NamedKeyModes.keyLimit)
        let keys = names.prefix(NamedKeyModes.keyLimit + 1).map {
            "galene.keymap.set('\($0)', galene.cmd.focus('left'), { mode = 'many' })"
        }
        let full = await refusal("galene.keymap.mode('many')\n" + keys.joined(separator: "\n"))
        XCTAssertTrue(full?.contains("at most \(NamedKeyModes.keyLimit) keys") == true, full ?? "accepted")
    }

    func testPublishingHandsTheTablesToTheHotkeyOwnerAndAReloadLeavesTheMode() async throws {
        let controller = InputControllerTestSupport.controller(for: self)
        let script = script(for: controller)
        try await publish(resizeKeys, into: script)
        let modes = controller.hotkeys.namedKeyModes.modes
        XCTAssertEqual(modes.map(\.name), ["resize"])
        XCTAssertEqual(modes.first?.entries, [KeyboardModeTable.Entry(binding: key(keyH), command: .focus(.left))])
        controller.hotkeys.keyboardModeInput.state = .named(0)
        XCTAssertEqual(controller.keyboardModeName, "resize")
        try await publish(resizeKeys, into: script)
        XCTAssertEqual(controller.hotkeys.keyboardModeKind, .normal)
        XCTAssertNotEqual(controller.hotkeys.namedKeyModes.modes.first?.id, modes.first?.id)
        script.stop()
        XCTAssertTrue(controller.hotkeys.namedKeyModes.isEmpty)
    }

    func testTheRecipeLoadsOverTheDefaultShortcuts() async throws {
        let controller = InputControllerTestSupport.controller(for: self)
        controller.settings.hotkeyBindings = DefaultHotkeyBindings.all()
        let script = script(for: controller)
        try await publish(ConfigScriptWindowFixture.recipe("Resize and move with the same keys"), into: script)
        XCTAssertNil(controller.settings.configScriptLoadError)
        let modes = controller.hotkeys.namedKeyModes
        XCTAssertEqual(modes.modes.map(\.name), ["resize", "move"])
        XCTAssertEqual(modes.modes.map(\.entries.count), [2, 3])
        let resize = modes.command(in: 0, keyCode: keyH, rawFlags: 0)
        let move = modes.command(in: 1, keyCode: keyH, rawFlags: 0)
        XCTAssertNotNil(resize)
        XCTAssertEqual(move, .move(.left))
        XCTAssertNotEqual(resize, move)
    }

    func testANamedModeKeyMasksAnOverlappingSettingsShortcut() async throws {
        let controller = InputControllerTestSupport.controller(for: self)
        let script = script(for: controller)
        let name = "resize"
        let cases = ["Shift+H", "Control+Option+Command+H"].flatMap { chord in
            [(chord, chord), (chord, "Left\(chord)")]
        }
        for (chord, savedChord) in cases {
            let lines = [
                "galene.keymap.mode('\(name)')",
                "galene.keymap.set('\(chord)', galene.cmd.focus('left'), { mode = '\(name)' })"
            ]
            let key = try XCTUnwrap(KeySymbolMapper.fromHumanReadable(chord))
            let winner = KeyboardModeTable.Entry(binding: key, command: .focus(.left))
            let trigger = try XCTUnwrap(KeySymbolMapper.fromHumanReadable(savedChord))
            let saved = HotkeyBinding(id: "focus.right", command: .focus(.right), binding: trigger)
            controller.settings.hotkeyBindings = [saved]
            try await publish(lines.joined(separator: "\n"), into: script)
            let mode = try XCTUnwrap(controller.hotkeys.namedKeyModes.modes.first)
            XCTAssertEqual(mode.name, name)
            XCTAssertEqual(mode.entries, [winner])
            XCTAssertNil(controller.settings.configScriptLoadError)
            XCTAssertEqual(controller.settings.hotkeyBindings, [saved])
            XCTAssertNil(controller.hotkeys.configuration.bindings.first { $0.id == saved.id }?.binding.chordBinding)
            let conflict = try XCTUnwrap(controller.settings.configScriptShortcutConflicts)
            XCTAssertEqual(conflict.overrides.map(\.bindingID), [saved.id])
            XCTAssertEqual(conflict.overrides.map(\.field), [.shortcut])
            XCTAssertEqual(conflict.overrides.map(\.line), [lines.count])
            XCTAssertEqual(conflict.overrides.map(\.modeName), [name])
        }
    }

    func testALaterSettingsShortcutIsMaskedAndBothModesKeepTheirKey() async throws {
        let controller = InputControllerTestSupport.controller(for: self)
        controller.settings.hotkeyBindings = []
        let script = script(for: controller)
        try await publish(
            resizeKeys
                + "galene.keymap.set('L', galene.cmd.focus('right'), { mode = 'resize' })\n"
                + "local move = galene.keymap.mode('move')\n"
                + "galene.keymap.set('H', galene.cmd.move('left'), { mode = 'move' })",
            into: script
        )
        let modes = controller.hotkeys.namedKeyModes
        let resize = try XCTUnwrap(modes.modes.first { $0.name == "resize" })
        let move = try XCTUnwrap(modes.modes.first { $0.name == "move" })
        let resizeIndex = try XCTUnwrap(modes.index(of: resize.id))
        let moveIndex = try XCTUnwrap(modes.index(of: move.id))
        let saved = HotkeyBinding(id: "focus.up", command: .focus(.up), binding: key(keyH))
        controller.hotkeys.keyboardModeInput.state = .named(resizeIndex)
        controller.settings.hotkeyBindings = [saved]
        controller.updateHotkeyBindings(controller.settings.hotkeyBindings)
        XCTAssertEqual(controller.hotkeys.namedKeyModes, modes)
        XCTAssertEqual(modes.command(in: resizeIndex, keyCode: keyH, rawFlags: 0), .focus(.left))
        XCTAssertEqual(modes.command(in: moveIndex, keyCode: keyH, rawFlags: 0), .move(.left))
        XCTAssertEqual(controller.settings.hotkeyBindings, [saved])
        XCTAssertNil(controller.hotkeys.configuration.bindings.first { $0.id == saved.id }?.binding.chordBinding)
        XCTAssertEqual(controller.settings.configScriptShortcutConflicts?.overrides.map(\.bindingID), [saved.id])
        XCTAssertNil(script.diagnostic)
        XCTAssertEqual(controller.keyboardModeName, "resize")
        controller.settings.hotkeyBindings = []
        controller.updateHotkeyBindings(controller.settings.hotkeyBindings)
        XCTAssertNil(controller.settings.configScriptShortcutConflicts)
        XCTAssertEqual(controller.hotkeys.namedKeyModes, modes)
        XCTAssertEqual(controller.keyboardModeName, "resize")
    }

    func testAnEntryThatCannotArmStopsTheCallbackAtItsLine() async throws {
        let display = NiriGatherFixture.monitor(displayId: 1)
        let base = try NiriGatherFixture(
            prefix: "named-mode-entry", monitors: [display],
            workspaces: [.init(name: "1", monitor: display), .init(name: "2", monitor: display)]
        )
        let fixture = ConfigScriptWindowFixture(base: base)
        XCTAssertTrue(base.manager.setActiveWorkspace(base.workspace("1"), on: display.id))
        let lines = resizeKeys.split(separator: "\n").count
        try await fixture.load(resizeKeys + """
        galene.command('Enter', function()
            galene.dispatch(resize)
            galene.dispatch(galene.cmd.switchWorkspace('2'))
        end)
        """)
        XCTAssertFalse(base.controller.hotkeys.namedKeyModes.isEmpty)
        let enter = try XCTUnwrap(fixture.script.acceptedCommands.first { $0.name == "Enter" }?.function)
        XCTAssertEqual(
            base.controller.commandHandler.handleHotkeyInvocation(HotkeyInvocation(command: .configFunction(enter))),
            .executed
        )
        await fixture.script.callbackQueue?.waitUntilParked()
        let diagnostic = try XCTUnwrap(fixture.script.diagnostic)
        XCTAssertTrue(
            diagnostic.contains("init.luau:\(lines + 2): Key mode: keys can't be captured now"),
            diagnostic
        )
        XCTAssertEqual(base.controller.hotkeys.keyboardModeKind, .normal)
        XCTAssertEqual(base.manager.activeWorkspace(on: display.id)?.id, base.workspace("1"))
    }

    func testANamedModeKeyOverlappingAScriptGlobalShortcutStillRejectsTheReload() async throws {
        let controller = InputControllerTestSupport.controller(for: self)
        controller.settings.hotkeyBindings = []
        controller.settings.fullScreen.replacesNative = false
        let script = script(for: controller)
        for chord in ["H", "Control+Option+Command+H"] {
            let namedKeys = [
                "galene.keymap.mode('resize')",
                "galene.keymap.set('\(chord)', galene.cmd.focus('left'), { mode = 'resize' })"
            ]
            try await publish(namedKeys.joined(separator: "\n"), into: script)
            XCTAssertNil(controller.settings.configScriptLoadError)
            let originalModes = controller.hotkeys.namedKeyModes
            let global = "galene.keymap.set('\(chord)', galene.cmd.focus('right'))"
            try await publish((namedKeys + [global]).joined(separator: "\n"), into: script)
            XCTAssertTrue(
                controller.settings.configScriptLoadError?.contains("'\(chord)' in a mode conflicts with") == true
            )
            XCTAssertEqual(controller.hotkeys.namedKeyModes, originalModes)
            XCTAssertTrue(controller.hotkeys.configuration.bindings.isEmpty)
            XCTAssertNil(controller.settings.configScriptShortcutConflicts)
        }
    }

    func testDistinctModesCanDeclareTheSameModifiedChord() async throws {
        let chord = "Shift+Control+Option+Command+H"
        let lines = [
            "galene.keymap.mode('resize')",
            "galene.keymap.mode('move')",
            "galene.keymap.set('\(chord)', galene.cmd.focus('left'), { mode = 'resize' })",
            "galene.keymap.set('\(chord)', galene.cmd.move('left'), { mode = 'move' })"
        ]
        let controller = InputControllerTestSupport.controller(for: self)
        controller.settings.hotkeyBindings = []
        let script = script(for: controller)
        try await publish(lines.joined(separator: "\n"), into: script)
        XCTAssertNil(controller.settings.configScriptLoadError)
        let key = try XCTUnwrap(KeySymbolMapper.fromHumanReadable(chord))
        let modes = controller.hotkeys.namedKeyModes.modes
        XCTAssertEqual(modes.map(\.name), ["resize", "move"])
        XCTAssertEqual(modes.map(\.entries), [
            [KeyboardModeTable.Entry(binding: key, command: .focus(.left))],
            [KeyboardModeTable.Entry(binding: key, command: .move(.left))]
        ])
    }
}
