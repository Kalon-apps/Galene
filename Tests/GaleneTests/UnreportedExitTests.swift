// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Swarnim114

import AppKit
@testable import Galene
import XCTest

/// Stands for a program without a Dock icon: macOS sends no message when it ends, but its app object knows.
private final class QuietApplication: NSRunningApplication, @unchecked Sendable {
    let process: Process

    init(_ process: Process) {
        self.process = process
        super.init()
    }

    override var isTerminated: Bool { !process.isRunning }
    override var localizedName: String? { "Quiet" }
    override var bundleIdentifier: String? { nil }
}

@MainActor
final class UnreportedExitTests: XCTestCase {
    func testTheWorkerOfAProgramThatEndsQuietlyLeaves() async throws {
        let manager = AXManager()
        manager.unreportedExitDelay = .milliseconds(100)
        defer { manager.cleanup() }
        let (ending, staying) = try (sleeper(), sleeper())
        defer { staying.terminate() }
        for process in [ending, staying] {
            let context = try await AppAXContextRegistry.getOrCreate(
                QuietApplication(process), pid: process.processIdentifier
            )
            XCTAssertNotNil(context)
        }

        ending.terminate()

        try await wait { AppAXContextRegistry.contexts[ending.processIdentifier] == nil }
        XCTAssertNil(AppAXContextRegistry.contexts[ending.processIdentifier])
        XCTAssertNotNil(AppAXContextRegistry.contexts[staying.processIdentifier], "a program that runs keeps its worker")
    }

    func testAProgramThatEndedBeforeItsWorkerWasReadyIsNoticed() async throws {
        let manager = AXManager()
        manager.unreportedExitDelay = .milliseconds(100)
        defer { manager.cleanup() }
        let ended = try sleeper()
        ended.terminate()
        ended.waitUntilExit()

        _ = try await AppAXContextRegistry.getOrCreate(QuietApplication(ended), pid: ended.processIdentifier)

        try await wait { AppAXContextRegistry.contexts[ended.processIdentifier] == nil }
        XCTAssertNil(AppAXContextRegistry.contexts[ended.processIdentifier])
    }

    func testAReportThatComesIsHandledFirst() async throws {
        let manager = AXManager()
        manager.unreportedExitDelay = .seconds(30)
        defer { manager.cleanup() }
        let ending = try sleeper()
        _ = try await AppAXContextRegistry.getOrCreate(QuietApplication(ending), pid: ending.processIdentifier)

        ending.terminate()
        ending.waitUntilExit()
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertNotNil(AppAXContextRegistry.contexts[ending.processIdentifier])
    }

    func testNothingIsCollectedAfterCleanup() async throws {
        let manager = AXManager()
        manager.unreportedExitDelay = .seconds(1)
        defer { manager.cleanup() }
        let (first, second) = try (sleeper(), sleeper())
        _ = try await AppAXContextRegistry.getOrCreate(QuietApplication(first), pid: first.processIdentifier)
        first.terminate()
        first.waitUntilExit()
        try await Task.sleep(for: .milliseconds(200))

        manager.cleanup()
        second.terminate()
        second.waitUntilExit()
        _ = try await AppAXContextRegistry.getOrCreate(QuietApplication(second), pid: second.processIdentifier)
        XCTAssertNotNil(AppAXContextRegistry.contexts[second.processIdentifier])
        try await Task.sleep(for: .milliseconds(1300))

        XCTAssertNotNil(AppAXContextRegistry.contexts[second.processIdentifier])
    }

    private func sleeper() throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        return process
    }

    private func wait(until done: () -> Bool) async throws {
        for _ in 0 ..< 100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }
}
