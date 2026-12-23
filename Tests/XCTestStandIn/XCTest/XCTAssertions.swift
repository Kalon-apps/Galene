// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct ReportedFailure: Error {}

private func evaluate<Value>(
    _ assertion: String, _ expression: () throws -> Value, _ message: () -> String, file: StaticString, line: UInt
) -> Value? {
    do {
        return try expression()
    } catch {
        fail("\(assertion) failed: threw error \"\(error)\"", message, file: file, line: line)
        return nil
    }
}

private func fail(_ reason: String, _ message: () -> String, file: StaticString, line: UInt) {
    let message = message()
    TestReport.shared.record(message.isEmpty ? reason : "\(reason) - \(message)", file: file, line: line)
}

private func compare<Value>(
    _ assertion: String, _ relation: String,
    _ first: () throws -> Value, _ second: () throws -> Value,
    _ message: () -> String, file: StaticString, line: UInt,
    holds: (Value, Value) -> Bool
) {
    guard let first = evaluate(assertion, first, message, file: file, line: line),
          let second = evaluate(assertion, second, message, file: file, line: line)
    else { return }
    guard !holds(first, second) else { return }
    fail("\(assertion) failed: (\"\(first)\") \(relation) (\"\(second)\")", message, file: file, line: line)
}

public func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    fail("failed", { message }, file: file, line: line)
}

public func XCTAssertTrue(
    _ expression: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard evaluate("XCTAssertTrue", expression, message, file: file, line: line) == false else { return }
    fail("XCTAssertTrue failed", message, file: file, line: line)
}

public func XCTAssertFalse(
    _ expression: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard evaluate("XCTAssertFalse", expression, message, file: file, line: line) == true else { return }
    fail("XCTAssertFalse failed", message, file: file, line: line)
}

public func XCTAssertNil(
    _ expression: @autoclosure () throws -> Any?, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let result = evaluate("XCTAssertNil", expression, message, file: file, line: line), let value = result
    else { return }
    fail("XCTAssertNil failed: \"\(value)\"", message, file: file, line: line)
}

public func XCTAssertNotNil(
    _ expression: @autoclosure () throws -> Any?, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let result = evaluate("XCTAssertNotNil", expression, message, file: file, line: line), result == nil
    else { return }
    fail("XCTAssertNotNil failed", message, file: file, line: line)
}

public func XCTUnwrap<Value>(
    _ expression: @autoclosure () throws -> Value?, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) throws -> Value {
    guard let result = evaluate("XCTUnwrap", expression, message, file: file, line: line)
    else { throw ReportedFailure() }
    if let value = result { return value }
    fail("XCTUnwrap failed: expected non-nil value of type \"\(Value.self)\"", message, file: file, line: line)
    throw ReportedFailure()
}

public func XCTAssertEqual<Value: Equatable>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertEqual", "is not equal to", first, second, message, file: file, line: line, holds: ==)
}

public func XCTAssertNotEqual<Value: Equatable>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertNotEqual", "is equal to", first, second, message, file: file, line: line, holds: !=)
}

private func isWithin<Value: FloatingPoint>(_ accuracy: Value) -> (Value, Value) -> Bool {
    { $0 == $1 || abs($0 - $1) <= accuracy }
}

public func XCTAssertEqual<Value: FloatingPoint>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value, accuracy: Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare(
        "XCTAssertEqual", "is not equal within \(accuracy) to", first, second, message, file: file, line: line,
        holds: isWithin(accuracy)
    )
}

public func XCTAssertNotEqual<Value: FloatingPoint>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value, accuracy: Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertNotEqual", "is equal within \(accuracy) to", first, second, message, file: file, line: line) {
        !isWithin(accuracy)($0, $1)
    }
}

public func XCTAssertGreaterThan<Value: Comparable>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertGreaterThan", "is not greater than", first, second, message, file: file, line: line, holds: >)
}

public func XCTAssertGreaterThanOrEqual<Value: Comparable>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertGreaterThanOrEqual", "is less than", first, second, message, file: file, line: line, holds: >=)
}

public func XCTAssertLessThan<Value: Comparable>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertLessThan", "is not less than", first, second, message, file: file, line: line, holds: <)
}

public func XCTAssertLessThanOrEqual<Value: Comparable>(
    _ first: @autoclosure () throws -> Value, _ second: @autoclosure () throws -> Value,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertLessThanOrEqual", "is greater than", first, second, message, file: file, line: line, holds: <=)
}

public func XCTAssertIdentical(
    _ first: @autoclosure () throws -> AnyObject?, _ second: @autoclosure () throws -> AnyObject?,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare(
        "XCTAssertIdentical", "is not identical to", first, second, message, file: file, line: line, holds: ===
    )
}

public func XCTAssertNotIdentical(
    _ first: @autoclosure () throws -> AnyObject?, _ second: @autoclosure () throws -> AnyObject?,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    compare("XCTAssertNotIdentical", "is identical to", first, second, message, file: file, line: line, holds: !==)
}

public func XCTAssertThrowsError(
    _ expression: @autoclosure () throws -> some Any, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line, _ errorHandler: (_ error: any Error) -> Void = { _ in }
) {
    do {
        _ = try expression()
    } catch {
        errorHandler(error)
        return
    }
    fail("XCTAssertThrowsError failed: did not throw an error", message, file: file, line: line)
}

public func XCTAssertNoThrow(
    _ expression: @autoclosure () throws -> some Any, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    _ = evaluate("XCTAssertNoThrow", expression, message, file: file, line: line)
}
