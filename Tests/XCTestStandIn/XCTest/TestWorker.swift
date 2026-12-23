// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct TestWorker {
    static let environmentKey = "OMNIWM_TEST_REPORT"
    static let defaultLimit: TimeInterval = 180
    private static let asyncSetUp = NSSelectorFromString("setUpWithCompletionHandler:")
    private static let asyncTearDown = NSSelectorFromString("tearDownWithCompletionHandler:")

    let tests: [TestMethod]

    func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        StandInScreen.install()
        var index = tests.startIndex
        while index < tests.endIndex {
            let testClass = tests[index].testClass
            testClass.setUp()
            while index < tests.endIndex, tests[index].testClass == testClass {
                autoreleasepool { run(tests[index]) }
                index += 1
            }
            testClass.tearDown()
        }
    }

    private func run(_ test: TestMethod) {
        TestReport.shared.start(test.name)
        let start = ProcessInfo.processInfo.systemUptime
        let limit = TestTimeLimit(seconds: Self.defaultLimit)
        let testCase = test.testClass.init()
        testCase.name = test.name
        let call = TestMethodCall(target: testCase)
        let isReady = attempt { try call.run(Self.asyncSetUp, form: .async) }
            && attempt { try testCase.setUpWithError() }
        if isReady {
            testCase.setUp()
            limit.extend(to: testCase.executionTimeAllowance)
            attempt { try call.run(test.selector, form: test.form) }
        }
        while let block = testCase.takeTeardownBlock() { attempt { try run(block) } }
        testCase.tearDown()
        attempt { try testCase.tearDownWithError() }
        attempt { try call.run(Self.asyncTearDown, form: .async) }
        for expectation in testCase.createdExpectations where !expectation.hasBeenWaitedOn {
            TestReport.shared.record("Failed due to unwaited expectation '\(expectation.expectationDescription)'.")
        }
        XCTestObservationCenter.shared.finished(testCase)
        limit.cancel()
        TestReport.shared.finish(seconds: ProcessInfo.processInfo.systemUptime - start)
    }

    @discardableResult
    private func attempt(_ step: () throws -> Void) -> Bool {
        do {
            try step()
            return true
        } catch is ReportedFailure {
            return false
        } catch {
            TestReport.shared.record("caught error: \"\(error)\"")
            return false
        }
    }

    private func run(_ block: @escaping () async throws -> Void) throws {
        let completion = MainThreadCompletion()
        nonisolated(unsafe) let block = block
        Task { @MainActor in
            do {
                try await block()
                completion.finish(nil)
            } catch {
                completion.finish(error)
            }
        }
        try completion.wait()
    }
}

private final class TestTimeLimit: @unchecked Sendable {
    private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
    private let start = DispatchTime.now()

    init(seconds: TimeInterval) {
        timer.setEventHandler {
            TestReport.shared.record("Test exceeded its execution time allowance.")
            _exit(1)
        }
        timer.schedule(deadline: start + seconds)
        timer.resume()
    }

    func extend(to seconds: TimeInterval) {
        guard seconds > TestWorker.defaultLimit else { return }
        timer.schedule(deadline: start + seconds)
    }

    func cancel() {
        timer.cancel()
    }
}
