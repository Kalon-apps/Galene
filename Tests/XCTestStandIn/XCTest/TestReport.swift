// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

final class TestReport: @unchecked Sendable {
    static let shared = TestReport()

    private let lock = NSLock()
    private var file: FileHandle?
    private var running: String?
    private var failures = 0

    func open(_ url: URL) throws {
        file = try FileHandle(forWritingTo: url)
        try file?.seekToEnd()
    }

    func start(_ test: String) {
        lock.withLock {
            running = test
            failures = 0
            write("start", test)
        }
    }

    func record(_ message: String, file path: StaticString, line: UInt) {
        record(message, at: "\(path):\(line)")
    }

    func record(_ message: String, at place: String? = nil) {
        lock.withLock {
            failures += 1
            let text = (place.map { "\($0): " } ?? "") + message
            print("\(place ?? "<no location>"): error: \(running ?? "outside a test") : \(message)")
            write("fail", text.replacingOccurrences(of: "\n", with: "\\n"))
        }
    }

    func finish(seconds: TimeInterval) {
        lock.withLock {
            guard let test = running else { return }
            print("Test \(test) \(failures == 0 ? "passed" : "failed") (\(String(format: "%.3f", seconds)) seconds)")
            write("end", String(format: "%.3f", seconds))
            running = nil
        }
        fflush(stdout)
    }

    private func write(_ kind: String, _ text: String) {
        try? file?.write(contentsOf: Data("\(kind)\t\(text)\n".utf8))
    }
}

struct TestOutcome {
    let name: String
    var failures: [String] = []
    var isFinished = false
    var seconds = 0.0

    static func read(_ url: URL) throws -> [TestOutcome] {
        var outcomes: [TestOutcome] = []
        for row in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            let parts = row.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            let text = parts.count == 2 ? String(parts[1]) : ""
            switch parts[0] {
            case "start": outcomes.append(TestOutcome(name: text))
            case "fail" where !outcomes.isEmpty: outcomes[outcomes.count - 1].failures.append(text)
            case "end" where !outcomes.isEmpty:
                outcomes[outcomes.count - 1].isFinished = true
                outcomes[outcomes.count - 1].seconds = Double(text) ?? 0
            default: break
            }
        }
        return outcomes
    }
}
