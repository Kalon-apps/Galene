// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

public final class XCTestExpectation: NSObject, @unchecked Sendable {
    public let expectationDescription: String
    private let lock = NSLock()
    private var required = 1
    private var fulfilled = 0
    private var assertsOverFulfill = false
    private var observers: [@Sendable () -> Void] = []
    private var completionOrder: UInt64?
    private var waitedOn = false

    private static let orderLock = NSLock()
    nonisolated(unsafe) private static var nextOrder: UInt64 = 0

    public init(description: String) {
        expectationDescription = description
        super.init()
    }

    public var expectedFulfillmentCount: Int {
        get { lock.withLock { required } }
        set { lock.withLock { required = newValue } }
    }

    public var assertForOverFulfill: Bool {
        get { lock.withLock { assertsOverFulfill } }
        set { lock.withLock { assertsOverFulfill = newValue } }
    }

    public func fulfill(file: StaticString = #filePath, line: UInt = #line) {
        let (isOverFulfilled, waiting) = lock.withLock { () -> (Bool, [@Sendable () -> Void]) in
            fulfilled += 1
            guard fulfilled == required else { return (fulfilled > required && assertsOverFulfill, []) }
            completionOrder = Self.takeOrder()
            defer { observers = [] }
            return (false, observers)
        }
        if isOverFulfilled {
            TestReport.shared.record(
                "API violation - multiple calls made to fulfill() for \(expectationDescription).", file: file, line: line
            )
        }
        for observer in waiting { observer() }
    }

    var isFulfilled: Bool {
        lock.withLock { fulfilled >= required }
    }

    var order: UInt64? {
        lock.withLock { completionOrder }
    }

    var hasBeenWaitedOn: Bool {
        lock.withLock { waitedOn }
    }

    func observe(_ observer: @escaping @Sendable () -> Void) {
        let isDone = lock.withLock { () -> Bool in
            waitedOn = true
            guard fulfilled < required else { return true }
            observers.append(observer)
            return false
        }
        if isDone { observer() }
    }

    private static func takeOrder() -> UInt64 {
        orderLock.withLock {
            nextOrder += 1
            return nextOrder
        }
    }
}

public final class XCTWaiter: NSObject {
    public enum Result: Sendable {
        case completed
        case timedOut
        case incorrectOrder
    }

    public func wait(
        for expectations: [XCTestExpectation], timeout: TimeInterval, enforceOrder: Bool = false
    ) -> Result {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        for expectation in expectations { expectation.observe {} }
        while !expectations.allSatisfy(\.isFulfilled) {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return .timedOut }
            CFRunLoopRunInMode(.defaultMode, 0.002, true)
        }
        return Self.completion(of: expectations, enforceOrder: enforceOrder)
    }

    public static func fulfillment(
        of expectations: [XCTestExpectation], timeout: TimeInterval = .infinity, enforceOrder: Bool = false
    ) async -> Result {
        let isDone = await withCheckedContinuation { continuation in
            let pending = PendingWait(count: expectations.count, continuation: continuation)
            for expectation in expectations { expectation.observe { pending.fulfillOne() } }
            guard timeout.isFinite else { return }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { pending.expire() }
        }
        return isDone ? completion(of: expectations, enforceOrder: enforceOrder) : .timedOut
    }

    static func record(
        _ result: Result, of expectations: [XCTestExpectation], timeout: TimeInterval, file: StaticString, line: UInt
    ) {
        switch result {
        case .completed: return
        case .timedOut:
            let names = expectations.filter { !$0.isFulfilled }.map(\.expectationDescription)
            TestReport.shared.record(
                "Asynchronous wait failed: Exceeded timeout of \(timeout) seconds, with unfulfilled expectations: "
                    + names.joined(separator: ", "),
                file: file, line: line
            )
        case .incorrectOrder:
            TestReport.shared.record(
                "Asynchronous wait failed: Expectations were fulfilled out of order.", file: file, line: line
            )
        }
    }

    private static func completion(of expectations: [XCTestExpectation], enforceOrder: Bool) -> Result {
        guard enforceOrder else { return .completed }
        let order = expectations.compactMap(\.order)
        return order == order.sorted() ? .completed : .incorrectOrder
    }
}

private final class PendingWait: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: Int
    private var continuation: CheckedContinuation<Bool, Never>?

    init(count: Int, continuation: CheckedContinuation<Bool, Never>) {
        remaining = count
        self.continuation = continuation
        if count == 0 { finish(true) }
    }

    func fulfillOne() {
        let isLast = lock.withLock { () -> Bool in
            remaining -= 1
            return remaining == 0
        }
        if isLast { finish(true) }
    }

    func expire() {
        finish(false)
    }

    private func finish(_ isDone: Bool) {
        let waiting = lock.withLock { () -> CheckedContinuation<Bool, Never>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(returning: isDone)
    }
}
