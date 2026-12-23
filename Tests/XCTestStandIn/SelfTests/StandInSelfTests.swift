// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import XCTest

struct SelfTestError: Error {}

@MainActor
private final class Journal {
    static var steps: [String] = []
}

@MainActor
final class StandInPassingTests: XCTestCase {
    override func setUp() async throws { Journal.steps = ["setUp async"] }
    override func setUpWithError() throws { MainActor.assumeIsolated { Journal.steps.append("setUpWithError") } }

    func testPlainRunsOnTheMainThread() {
        XCTAssertTrue(Thread.isMainThread)
        XCTAssertEqual(Journal.steps, ["setUp async", "setUpWithError"])
    }

    func testThrowing() throws { XCTAssertEqual(try XCTUnwrap(Optional(1)), 1) }

    func testAsync() async {
        await Task.yield()
        XCTAssertTrue(Thread.isMainThread)
    }

    func testAsyncThrowing() async throws { try await Task.sleep(for: .milliseconds(1)) }

    func testExpectationsSyncAndAsync() async {
        let first = expectation(description: "first")
        DispatchQueue.global().async { first.fulfill() }
        await fulfillment(of: [first], timeout: 10)
        let never = XCTestExpectation(description: "never")
        let result = await XCTWaiter.fulfillment(of: [never], timeout: 0.01)
        XCTAssertEqual(result, .timedOut)
    }

    func testSyncWaitLetsTheMainQueueRun() {
        let done = expectation(description: "main queue")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 10)
    }

    func testErrorsKeepTheirType() {
        XCTAssertThrowsError(try { throw SelfTestError() }()) { XCTAssertTrue($0 is SelfTestError) }
    }

    func helperWithATestInItsName() { XCTFail("must not run") }
    func testHelper(with value: Int) { XCTFail("must not run") }
}

final class StandInFailingTests: XCTestCase {
    func testAssertion() { XCTAssertEqual(1, 2, "numbers differ") }
    func testThrownError() throws { throw SelfTestError() }
    func testAsyncThrownError() async throws {
        await Task.yield()
        throw SelfTestError()
    }

    func testUnwrap() throws { _ = try XCTUnwrap(Int?.none) }
    func testCrash() { fatalError("crash on purpose") }
    func testTeardownBlock() { addTeardownBlock { XCTFail("from the teardown block") } }
    func testTimeout() async { await fulfillment(of: [expectation(description: "never")], timeout: 0.01) }
    func testForgottenExpectation() { _ = expectation(description: "forgotten") }
    func testOverFulfilled() {
        let once = expectation(description: "once")
        once.fulfill()
        once.fulfill()
        wait(for: [once], timeout: 1)
    }
}

final class StandInAfterCrashTests: XCTestCase {
    func testRunsAfterTheCrash() { XCTAssertNil(Int?.none) }
}
