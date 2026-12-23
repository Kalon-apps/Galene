// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import GaleneAutomation
@testable import GaleneCtl
import GaleneIPC
import XCTest

final class CLICompletionSelectorTests: XCTestCase {
    func testValueTakingFlagsAndQuotedArgumentsKeepTheCommandPosition() {
        assertSuggestions([
            (["galenectl", "--json", "command", "resize", "horizontal", ""], ["grow", "shrink"]),
            (["galenectl", "command", "--format", "json", "resize", "horizontal", "sh"], ["shrink"]),
            (["galenectl", "query", "windows", "--app", "Visual Studio Code", "--fields", "ti"], ["title"]),
            (["galenectl", "rule", "add", "--title-substring", ""], []),
            (["galenectl", "rule", "add", "--layout", "fl"], ["float"])
        ])
    }

    func testWorkspaceMovementCountsOnlyPositionalsAndExcludesUsedFlags() {
        let movement = ["galenectl", "workspace", CLICompletionCatalog.workspaceMoveActionName, "Design Space"]
        let directions = CLICompletionCatalog.workspaceMoveDirections
        let flags = CLICompletionCatalog.workspaceMoveOptionalFlags
        assertSuggestions([
            (movement + [""], directions + flags),
            (movement + flags + ["--format", "json", ""], directions),
            (movement + ["left", ""], flags),
            (movement + ["left", "extra", ""], [])
        ])
    }

    func testFieldsAndChannelListsPreservePrefixesWithoutRepeatingSelections() {
        let query = ["galenectl", "query", "windows", "--fields"]
        let remainingFields = IPCAutomationManifest.windowFieldCatalog.filter { $0 != "id" }.map { "id," + $0 }
        let channels = IPCSubscriptionChannel.allCases.filter { $0 != .focus }.map { "focus," + $0.rawValue }
        assertSuggestions([
            (query + ["id,ti"], ["id,title"]),
            (query + ["id,"], remainingFields),
            (["galenectl", "subscribe", "focus,work"], ["focus,workspace-bar"]),
            (["galenectl", "watch", "focus,"], channels)
        ])
    }

    func testGatherMarksAndNestedLiteralSlotsRemainSeparate() {
        let gather = ["galenectl", "window", "gather"]
        assertSuggestions([
            (gather + ["ow_a", ""], [CLICompletionCatalog.windowGatherReachFlag]),
            (gather + [CLICompletionCatalog.windowGatherReachFlag, ""], CLICompletionCatalog.windowGatherReaches),
            (gather + [CLICompletionCatalog.windowGatherReachFlag, "all", "ow_a", ""], []),
            (["galenectl", "window", "mark", "list", ""], CLICompletionCatalog.windowMarkListFlags),
            (["galenectl", "window", "mark", "set", "saved", ""], []),
            (["galenectl", "command", "scratchpad", "assign", ""], IPCScratchpadSlots.range.map(String.init)),
            (["galenectl", "command", "resize", "vertical", ""], ["grow", "shrink"])
        ])
    }

    func testGlobalFlagsAndTheirValuesComeFromTheCatalog() {
        let formats = CLICompletionCatalog.flagValuesByName["--format"] ?? []
        let sortValues = CLICompletionCatalog.flagValuesByName["--sort"] ?? []
        assertSuggestions([
            (["galenectl", "--for"], ["--format"]),
            (["galenectl", "query", "windows", "--format", ""], formats),
            (["galenectl", "query", "windows", "--sort", ""], sortValues),
            (["galenectl", "--json", "query", "windows", "--j"], []),
            (["galenectl", "completion", "n"], ["nu"])
        ])
    }

    func testWatchChildrenAndFreeArgumentsReceiveNoCandidates() {
        for words in [
            ["galenectl", "watch", "focus", "--exec", ""],
            ["galenectl", "watch", "focus", "--exec", "nu", "--format", ""],
            ["galenectl", "window", "focus", ""],
            ["galenectl", "workspace", "focus-name", ""],
            ["galenectl", "command", "focus-column", "3", ""]
        ] {
            XCTAssertEqual(CLICompletionSelector.suggestions(words: words), [], words.joined(separator: " "))
        }
    }

    func testFishAppliesItsOwnCaseInsensitiveAndSubstringMatching() throws {
        for prefix in ["uery", "QUE", "que"] {
            XCTAssertEqual(
                try CLICompletionTestSupport.complete(shell: .fish, words: ["galenectl", prefix]),
                ["query"], prefix
            )
        }
    }

    func testUnfilteredSelectionPreservesCommaListsAndUsedFlags() {
        XCTAssertEqual(
            CLICompletionSelector.suggestions(
                words: ["galenectl", "query", "windows", "--fields", "id,ti"], filterPrefix: false
            ),
            ["id,title"]
        )
        XCTAssertEqual(
            CLICompletionSelector.suggestions(
                words: ["galenectl", "subscribe", "focus,work"], filterPrefix: false
            ),
            ["focus,workspace-bar"]
        )
        let flags = CLICompletionSelector.suggestions(
            words: ["galenectl", "--json", "query", "windows", "--j"], filterPrefix: false
        )
        XCTAssertFalse(flags.contains("--json"))
        XCTAssertTrue(flags.contains("--format"))
        XCTAssertEqual(
            CLICompletionSelector.suggestions(
                words: ["galenectl", "watch", "focus", "--exec", "QUE"], filterPrefix: false
            ),
            []
        )
    }

    private func assertSuggestions(
        _ cases: [([String], [String])],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (words, expected) in cases {
            XCTAssertEqual(
                CLICompletionSelector.suggestions(words: words), expected.sorted(),
                words.joined(separator: " "), file: file, line: line
            )
        }
    }
}
