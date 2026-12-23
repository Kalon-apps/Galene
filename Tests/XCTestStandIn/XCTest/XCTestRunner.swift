// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

public enum XCTestRunner {
    public static func main() -> Never {
        do {
            if let report = ProcessInfo.processInfo.environment[TestWorker.environmentKey] {
                try TestReport.shared.open(URL(fileURLWithPath: report))
                let names = Set(readStandardInput())
                TestWorker(tests: TestMethod.all().filter { names.contains($0.name) }).run()
                exit(0)
            }
            exit(try runAll(TestRunOptions(CommandLine.arguments.dropFirst())))
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(2)
        }
    }

    private static func readStandardInput() -> [String] {
        String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
            .split(separator: "\n").map(String.init)
    }

    private static func runAll(_ options: TestRunOptions) throws -> Int32 {
        let names = TestMethod.all().map(\.name).filter(options.includes)
        guard !options.listsOnly else {
            names.forEach { print($0) }
            return 0
        }
        guard !names.isEmpty else {
            print("No test matches.")
            return 1
        }
        let outcomes = try TestSupervisor(home: TestHome(), jobs: options.jobs).run(names)
        let failed = outcomes.filter { !$0.failures.isEmpty }.sorted { $0.name < $1.name }
        print("\n\(failed.isEmpty ? "All tests passed." : "Failing tests:")")
        for outcome in failed {
            print("  \(outcome.name)")
            for failure in outcome.failures { print("      \(failure)") }
        }
        print("Ran \(outcomes.count) of \(names.count) tests, \(failed.count) failed.")
        return failed.isEmpty && outcomes.count == names.count ? 0 : 1
    }
}

struct TestRunOptions {
    var filters: [String] = []
    var jobs = 1
    var listsOnly = false

    init(_ arguments: some Sequence<String>) throws {
        var remaining = Array(arguments)[...]
        while let argument = remaining.popFirst() {
            switch argument {
            case "--list": listsOnly = true
            case "--jobs":
                guard let count = remaining.popFirst().flatMap({ Int($0) }), count > 0 else {
                    throw TestRunError("--jobs needs a number above zero")
                }
                jobs = count
            case _ where argument.hasPrefix("-"):
                throw TestRunError("usage: [--list] [--jobs N] [Class or Class/testMethod ...]")
            default: filters.append(argument)
            }
        }
    }

    func includes(_ name: String) -> Bool {
        filters.isEmpty || filters.contains { name == $0 || name.hasPrefix("\($0)/") }
    }
}

struct TestRunError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
