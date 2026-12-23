// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct TestSupervisor {
    let home: TestHome
    let jobs: Int

    func run(_ names: [String]) throws -> [TestOutcome] {
        defer { home.remove() }
        let classes = Dictionary(grouping: names) { $0.prefix { $0 != "/" } }
        var parts = [[String]](repeating: [], count: jobs)
        for group in classes.values.sorted(by: { $0.count > $1.count }) {
            let smallest = parts.indices.min { parts[$0].count < parts[$1].count } ?? 0
            parts[smallest] += group
        }
        let results = TestResults()
        DispatchQueue.concurrentPerform(iterations: jobs) { [parts] index in
            results.add(Result { try runPart(parts[index]) })
        }
        return try results.outcomes()
    }

    private func runPart(_ names: [String]) throws -> [TestOutcome] {
        var finished: [TestOutcome] = []
        var remaining = names
        while !remaining.isEmpty {
            let (status, outcomes) = try runWorker(remaining)
            guard !outcomes.isEmpty else { throw TestRunError("A test process ended before its first test: \(status)") }
            finished += outcomes
            if let last = finished.indices.last, !finished[last].isFinished, finished[last].failures.isEmpty {
                finished[last].failures = ["crashed: \(status)"]
                print("error: \(finished[last].name) : crashed: \(status)")
            }
            let done = Set(outcomes.map(\.name))
            remaining.removeAll(where: done.contains)
        }
        return finished
    }

    private func runWorker(_ names: [String]) throws -> (status: String, outcomes: [TestOutcome]) {
        let report = home.url.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: report.path, contents: nil) else {
            throw TestRunError("Could not create \(report.path)")
        }
        let worker = Process()
        worker.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        worker.arguments = ["-p", TestSandbox.profile(workingHome: home.url), CommandLine.arguments[0]]
        worker.environment = ProcessInfo.processInfo.environment.merging([
            TestWorker.environmentKey: report.path,
            "HOME": home.url.path,
            "CFFIXED_USER_HOME": home.url.path,
            "XCTestConfigurationFilePath": report.path
        ]) { $1 }
        let input = Pipe()
        worker.standardInput = input
        try worker.run()
        try input.fileHandleForWriting.write(contentsOf: Data(names.joined(separator: "\n").utf8))
        try input.fileHandleForWriting.close()
        worker.waitUntilExit()
        let status = worker.terminationReason == .uncaughtSignal
            ? "signal \(worker.terminationStatus)" : "exit code \(worker.terminationStatus)"
        return (status, try TestOutcome.read(report))
    }
}

struct TestHome {
    let url: URL

    init() throws {
        url = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
            .appendingPathComponent("galene-test-home-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

enum TestSandbox {
    static func profile(workingHome: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return """
        (version 1)
        (allow default)
        (deny file-write* (subpath "\(home)"))
        (deny file-read* file-write* (subpath "\(home)/.config/galene"))
        (deny file-read* file-write* (subpath "\(home)/Library/Keychains"))
        (deny mach-lookup (global-name-regex #"^com\\.apple\\.pasteboard"))
        (deny mach-lookup (global-name "com.apple.windowserver.active"))
        (deny mach-lookup (global-name "com.apple.tccd"))
        (deny network-outbound (remote ip))
        (allow network-outbound (remote ip "localhost:*"))
        """
    }
}

private final class TestResults: @unchecked Sendable {
    private let lock = NSLock()
    private var parts: [Result<[TestOutcome], any Error>] = []

    func add(_ part: Result<[TestOutcome], any Error>) {
        lock.withLock { parts.append(part) }
    }

    func outcomes() throws -> [TestOutcome] {
        try lock.withLock { try parts.flatMap { try $0.get() } }
    }
}
