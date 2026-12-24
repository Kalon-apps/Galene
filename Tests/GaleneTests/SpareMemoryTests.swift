// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Swarnim114

import Foundation
@testable import Galene
import XCTest

final class SpareMemoryTests: XCTestCase {
    /// A small program made of the real lines says who it is before and after them.
    func testAProgramStartsOnceMoreInItsOwnPlace() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("galene-restart-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let main = folder.appendingPathComponent("main.swift")
        let program = folder.appendingPathComponent("small")
        try """
        import Foundation
        func say(_ when: String) {
            let word = getenv("MallocSpaceEfficient") == nil ? "without" : "with"
            let line = "\\(when) \\(getpid()) \\(CommandLine.arguments.dropFirst()) \\(word)\\n"
            FileHandle.standardOutput.write(Data(line.utf8))
        }
        say("begins")
        SpareMemory.giveBack()
        say("goes on")
        """.write(to: main, atomically: true, encoding: .utf8)
        let real = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Galene/App/SpareMemory.swift")
        _ = try start("/usr/bin/swiftc", [real.path, main.path, "-o", program.path])

        let (number, said) = try start(program.path, ["--some", "two words"])

        let who = "\(number) [\"--some\", \"two words\"]"
        XCTAssertEqual(said, "begins \(who) without\nbegins \(who) with\ngoes on \(who) without\n")
    }

    /// Runs through perl, which ends whatever would go on forever.
    private func start(_ path: String, _ words: [String]) throws -> (number: pid_t, said: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", "alarm 60; exec @ARGV", path] + words
        process.environment = ProcessInfo.processInfo.environment.filter { $0.key != SpareMemory.word }
        process.standardOutput = output
        try process.run()
        let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationReason, .exit, "\(path) crashed or never ended")
        XCTAssertEqual(process.terminationStatus, 0, "\(path) failed")
        return (process.processIdentifier, said)
    }
}
