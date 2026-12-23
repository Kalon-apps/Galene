// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@_exported import Foundation

@objcMembers
open class XCTestCase: NSObject {
    open var executionTimeAllowance: TimeInterval = 0
    open internal(set) var name = ""

    private(set) var teardownBlocks: [() async throws -> Void] = []
    private(set) var createdExpectations: [XCTestExpectation] = []

    override public required init() {
        super.init()
    }

    open class func setUp() {}
    open class func tearDown() {}

    nonisolated(nonsending) open func setUp() async throws {}
    open func setUpWithError() throws {}
    open func setUp() {}

    open func tearDown() {}
    open func tearDownWithError() throws {}
    nonisolated(nonsending) open func tearDown() async throws {}

    @nonobjc
    public func addTeardownBlock(_ block: @escaping () async throws -> Void) {
        teardownBlocks.append(block)
    }

    func takeTeardownBlock() -> (() async throws -> Void)? {
        teardownBlocks.popLast()
    }

    @nonobjc
    public func expectation(description: String) -> XCTestExpectation {
        let expectation = XCTestExpectation(description: description)
        expectation.assertForOverFulfill = true
        createdExpectations.append(expectation)
        return expectation
    }

    @nonobjc
    public func wait(
        for expectations: [XCTestExpectation], timeout: TimeInterval, enforceOrder: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let result = XCTWaiter().wait(for: expectations, timeout: timeout, enforceOrder: enforceOrder)
        XCTWaiter.record(result, of: expectations, timeout: timeout, file: file, line: line)
    }

    @nonobjc
    nonisolated(nonsending) public func fulfillment(
        of expectations: [XCTestExpectation], timeout: TimeInterval = .infinity, enforceOrder: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        let result = await XCTWaiter.fulfillment(of: expectations, timeout: timeout, enforceOrder: enforceOrder)
        XCTWaiter.record(result, of: expectations, timeout: timeout, file: file, line: line)
    }
}

@objc
public protocol XCTestObservation: NSObjectProtocol {
    @objc
    optional func testCaseDidFinish(_ testCase: XCTestCase)
}

public final class XCTestObservationCenter: @unchecked Sendable {
    public static let shared = XCTestObservationCenter()

    private let lock = NSLock()
    private var observers: [any XCTestObservation] = []

    public func addTestObserver(_ observer: any XCTestObservation) {
        lock.withLock { observers.append(observer) }
    }

    func finished(_ testCase: XCTestCase) {
        for observer in lock.withLock({ observers }) { observer.testCaseDidFinish?(testCase) }
    }
}
