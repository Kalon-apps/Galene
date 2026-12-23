// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import GaleneAutomation
@testable import GaleneCtl
import GaleneIPC
import XCTest

final class NuCompletionTests: XCTestCase {
    func testGenerationIsDeterministicAndDelegatesSelectionToTheNativeCommand() {
        let script = CLICompletionGenerator.script(for: .nu)
        XCTAssertFalse(script.contains("#{{"))
        XCTAssertTrue(script.contains("^galenectl __complete nu ...$place.command | lines"))
        XCTAssertTrue(script.contains("@complete \"nu-complete galenectl\""))
        XCTAssertTrue(script.contains("export extern galenectl [...args: string]"))
        XCTAssertEqual(script, CLICompletionGenerator.script(for: .nu))
    }

    func testMissingNushellIsAnExplicitFailure() {
        XCTAssertThrowsError(try NuCompletionTestSupport.nuExecutable(path: "")) { error in
            XCTAssertTrue(error is MissingTestPrerequisite)
        }
    }

    func testNativeErrorsAreFailures() throws {
        for body in ["def broken [", "exit 7"] {
            do {
                _ = try NuCompletionTestSupport.run(body)
                XCTFail("Expected Nushell to fail: \(body)")
            } catch let missing as MissingTestPrerequisite {
                throw missing
            } catch {
                XCTAssertFalse(error is MissingTestPrerequisite)
            }
        }
    }

    func testModuleImportsOnlyTheExternalCommand() throws {
        let output = try NuCompletionTestSupport.run(
            "scope commands | where name =~ 'galenectl' | get name | to json"
        )
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: output), ["galenectl"])
    }

    func testImportedCommandPreservesSpecialCharacters() throws {
        let value = "A \"quote\", a \\ path,\n\t\r\u{0001} and $'literal' 🙂"
        let output = try NuCompletionTestSupport.run("galenectl \(NuCompletionTestSupport.literal(value))")
        XCTAssertEqual(output, Data((value + "\0").utf8))
    }

    func testTopLevelAndActionFamiliesUseCatalogChoices() throws {
        let cases: [(String, [String])] = [
            ("galenectl ", CLICompletionCatalog.topLevelCommands),
            ("galenectl query ", CLICompletionCatalog.queryNames),
            ("galenectl command ", CLICompletionCatalog.commandFirstWords),
            ("galenectl rule ", CLICompletionCatalog.ruleActionNames),
            ("galenectl capture ", CLICompletionCatalog.captureActionNames),
            ("galenectl workspace ", CLICompletionCatalog.workspaceActionNames),
            ("galenectl window ", CLICompletionCatalog.windowActionNames),
            ("galenectl completion ", CLIShell.allCases.map(\.rawValue)),
            ("galenectl que", ["query"])
        ]
        try assertCompletions(cases)
    }

    func testWindowMarkActionAndListFlagCompletions() throws {
        try assertCompletions([
            ("galenectl window mark ", CLICompletionCatalog.windowMarkActionNames),
            ("galenectl window mark list ", CLICompletionCatalog.windowMarkListFlags),
            ("galenectl window mark set saved ", [])
        ])
    }

    func testWindowGatherReachFlagAndValueCompletions() throws {
        let cases: [(String, [String])] = [
            ("galenectl window gather ", ["--from"]),
            ("galenectl window gather ow_a ", ["--from"]),
            ("galenectl window gather --from ", CLICompletionCatalog.windowGatherReaches),
            ("galenectl window gather --from mo", ["monitor"]),
            ("galenectl window gather --from all ow_a ", [])
        ]
        try assertCompletions(cases)
    }

    func testNestedCommandsAndLiteralArguments() throws {
        let cases: [(String, [String])] = [
            ("galenectl command focus ", ["left", "right", "up", "down", "previous", "down-or-left", "up-or-right"]),
            ("galenectl command scratchpad ", ["assign", "toggle"]),
            ("galenectl command scratchpad assign ", IPCScratchpadSlots.range.map(String.init)),
            ("galenectl command scratchpad toggle ", IPCScratchpadSlots.range.map(String.init)),
            ("galenectl command move-to-monitor ", ["left", "right", "up", "down"]),
            ("galenectl command resize ", ["horizontal", "vertical"]),
            ("galenectl command resize horizontal ", ["grow", "shrink"]),
            ("galenectl capture start ", ["trace", "performance"]),
            ("galenectl command resize vertical sh", ["shrink"])
        ]
        let layout = try XCTUnwrap(IPCAutomationManifest.commandDescriptors.first {
            $0.arguments.first?.kind == .layout
        })
        try assertCompletions(cases + [(
            "galenectl command \(layout.commandWords.joined(separator: " ")) ",
            ["default", "niri", "dwindle"]
        )])
    }

    func testQuerySpecificFlagsAndFields() throws {
        let remaining = IPCAutomationManifest.windowFieldCatalog.filter { $0 != "id" }.map { "id,\($0)" }
        try assertCompletions([
            ("galenectl query windows ", CLICompletionCatalog.queryFlagsByName["windows"] ?? []),
            ("galenectl query displays --fields ", IPCAutomationManifest.displayFieldCatalog),
            ("galenectl query workspaces --fields display-n", ["display-name"]),
            ("galenectl query windows --fields id,ti", ["id,title"]),
            ("galenectl query windows --fields id,", remaining)
        ])
    }

    func testRulesAndSubscriptionChoices() throws {
        let channels = IPCSubscriptionChannel.allCases.filter { $0 != .focus }.map { "focus,\($0.rawValue)" }
        try assertCompletions([
            ("galenectl rule add ", CLICompletionCatalog.ruleDefinitionFlags),
            ("galenectl rule apply ", CLICompletionCatalog.ruleApplyFlags),
            ("galenectl subscribe ", CLICompletionCatalog.subscribeTokens),
            ("galenectl watch ", CLICompletionCatalog.watchTokens),
            ("galenectl subscribe focus,work", ["focus,workspace-bar"]),
            ("galenectl watch focus,", channels)
        ])
    }

    func testGlobalAndValueTakingFlagsPreserveArgumentPositions() throws {
        let cases: [(String, [String])] = [
            ("galenectl --json command resize horizontal ", ["grow", "shrink"]),
            ("galenectl command --format json resize horizontal ", ["grow", "shrink"]),
            ("galenectl command resize horizontal --format text ", ["grow", "shrink"]),
            ("galenectl query windows --format ", ["json", "ndjson", "table", "tsv", "text"]),
            ("galenectl --for", ["--format"]),
            ("galenectl query windows --app ", []),
            ("galenectl rule add --title-substring ", []),
            ("galenectl rule add --layout ", ["auto", "tile", "float"]),
            ("galenectl rule add --layout fl", ["float"]),
            ("galenectl rule apply --pid ", []),
            ("galenectl query windows --app 'Visual Studio Code' --fields ti", ["title"])
        ]
        try assertCompletions(cases)
    }

    func testQuotedWorkspaceTargetsCountAsOneArgument() throws {
        try assertCompletions([
            (
                "galenectl workspace move-to-monitor 'Design Space' ",
                ["left", "right", "up", "down", "--force"]
            ),
            (
                "galenectl workspace move-to-monitor \"Design Space\" --force --format json ",
                ["left", "right", "up", "down"]
            )
        ])
    }

    func testFreeArgumentsAndWatchChildrenDoNotGetGaleneCompletions() throws {
        try assertCompletions([
            "galenectl window focus ",
            "galenectl workspace focus-name ",
            "galenectl command focus-column 3 ",
            "galenectl watch focus --exec ",
            "galenectl watch focus --exec nu --format ",
            "galenectl watch focus --exec nu --json "
        ].map { ($0, []) })
    }

    func testImportedCommandPreservesExternalArguments() throws {
        let cases: [(String, [String])] = [
            (
                "galenectl workspace rename 'Design Space' '' --format json",
                ["workspace", "rename", "Design Space", "", "--format", "json"]
            ),
            (
                "galenectl watch focus --exec nu -c 'print \"a b\"' --format json",
                ["watch", "focus", "--exec", "nu", "-c", "print \"a b\"", "--format", "json"]
            ),
            (
                "galenectl command set-window-primary-span '-10%' --json",
                ["command", "set-window-primary-span", "-10%", "--json"]
            )
        ]
        let marker = "@@@"
        let output = try NuCompletionTestSupport.run(
            cases.map(\.0).joined(separator: "; print -n \"\(marker)\"; ")
        )
        let text = String(decoding: output, as: UTF8.self)
        let invocations = text.components(separatedBy: marker)
        guard invocations.count == cases.count else {
            return XCTFail("expected \(cases.count) invocations, got \(invocations.count): \(text)")
        }
        for (invocation, (body, expected)) in zip(invocations, cases) {
            let arguments = invocation
                .split(separator: "\0", omittingEmptySubsequences: false).dropLast().map(String.init)
            XCTAssertEqual(arguments, expected, body)
        }
    }

    func testCompletionGenerationDoesNotOpenIPC() async {
        let environment = CLIRuntimeEnvironment(
            openConnection: {
                XCTFail("Completion generation must not open IPC")
                throw POSIXError(.ENOTCONN)
            },
            sleep: { _ in
                XCTFail("Completion generation must not wait for a connection")
            }
        )
        let result = await CLIRuntime.run(arguments: ["galenectl", "completion", "nu"], environment: environment)
        XCTAssertEqual(result, CLIExitCode.success.rawValue)
    }

    private func assertCompletions(
        _ cases: [(String, [String])],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let results = try NuCompletionTestSupport.completions(cases.map(\.0))
        for (completions, (input, expected)) in zip(results, cases) {
            XCTAssertEqual(Set(completions), Set(expected), input, file: file, line: line)
        }
    }
}
