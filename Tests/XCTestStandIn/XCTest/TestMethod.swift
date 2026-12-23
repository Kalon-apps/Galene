// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import ObjectiveC

struct TestMethod {
    enum Form {
        case plain
        case throwing
        case async
    }

    let testClass: XCTestCase.Type
    let selector: Selector
    let name: String
    let form: Form

    private static let throwingSuffix = "AndReturnError:"
    private static let asyncSuffix = "WithCompletionHandler:"

    static func all() -> [TestMethod] {
        guard let image = class_getImageName(XCTestCase.self) else { return [] }
        var count: UInt32 = 0
        guard let names = objc_copyClassNamesForImage(image, &count) else { return [] }
        defer { free(UnsafeMutableRawPointer(mutating: names)) }
        return (0 ..< Int(count))
            .compactMap { objc_getClass(names[$0]) as? AnyClass }
            .compactMap { inheritsFromTestCase($0) ? $0 as? XCTestCase.Type : nil }
            .flatMap(methods(of:))
            .sorted { $0.name < $1.name }
    }

    private static func inheritsFromTestCase(_ candidate: AnyClass) -> Bool {
        var ancestor: AnyClass? = class_getSuperclass(candidate)
        while let current = ancestor {
            if current == XCTestCase.self { return true }
            ancestor = class_getSuperclass(current)
        }
        return false
    }

    private static func methods(of testClass: XCTestCase.Type) -> [TestMethod] {
        var methods: [Selector: TestMethod] = [:]
        var owner: AnyClass? = testClass
        while let current = owner, current != XCTestCase.self {
            var count: UInt32 = 0
            let list = class_copyMethodList(current, &count)
            for index in 0 ..< Int(count) {
                guard let selector = list.map({ method_getName($0[index]) }), methods[selector] == nil else { continue }
                methods[selector] = TestMethod(testClass: testClass, selector: selector)
            }
            free(list)
            owner = class_getSuperclass(current)
        }
        return Array(methods.values)
    }

    private init?(testClass: XCTestCase.Type, selector: Selector) {
        let text = NSStringFromSelector(selector)
        guard text.hasPrefix("test") else { return nil }
        let method: String
        if text.hasSuffix(Self.throwingSuffix) {
            form = .throwing
            method = String(text.dropLast(Self.throwingSuffix.count))
        } else if text.hasSuffix(Self.asyncSuffix) {
            form = .async
            method = String(text.dropLast(Self.asyncSuffix.count))
        } else {
            form = .plain
            method = text
        }
        guard !method.contains(":") else { return nil }
        let className = String(reflecting: testClass).split(separator: ".").dropFirst().joined(separator: ".")
        self.testClass = testClass
        self.selector = selector
        name = "\(className)/\(method)"
    }
}

struct TestMethodCall {
    let target: XCTestCase

    func run(_ selector: Selector, form: TestMethod.Form) throws {
        let implementation = target.method(for: selector)
        switch form {
        case .plain:
            typealias Call = @convention(c) (AnyObject, Selector) -> Void
            unsafeBitCast(implementation, to: Call.self)(target, selector)
        case .throwing:
            typealias Call = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<Unmanaged<NSError>?>) -> Bool
            var error: Unmanaged<NSError>?
            guard !unsafeBitCast(implementation, to: Call.self)(target, selector, &error) else { return }
            throw error?.takeUnretainedValue() ?? NSError(domain: "XCTestStandIn", code: 0)
        case .async:
            try runAsync(selector, implementation: implementation)
        }
    }

    private func runAsync(_ selector: Selector, implementation: IMP?) throws {
        typealias Completion = @convention(block) (UnsafeRawPointer?) -> Void
        typealias Call = @convention(c) (AnyObject, Selector, @escaping Completion) -> Void
        let canThrow = Self.canThrow(target, selector)
        let completion = MainThreadCompletion()
        unsafeBitCast(implementation, to: Call.self)(target, selector) { error in
            let error = canThrow ? error.map { Unmanaged<NSError>.fromOpaque($0).takeUnretainedValue() } : nil
            completion.finish(error)
        }
        try completion.wait()
    }

    private static func canThrow(_ target: XCTestCase, _ selector: Selector) -> Bool {
        guard let method = class_getInstanceMethod(type(of: target), selector),
              let types = method_getTypeEncoding(method)
        else { return true }
        return String(cString: types).contains("NSError")
    }
}

final class MainThreadCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var isFinished = false
    private var error: (any Error)?

    func finish(_ error: (any Error)?) {
        lock.withLock {
            self.error = error
            isFinished = true
        }
    }

    func wait() throws {
        while !lock.withLock({ isFinished }) {
            CFRunLoopRunInMode(.defaultMode, 0.001, true)
        }
        if let error = lock.withLock({ error }) { throw error }
    }
}
