// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import CoreGraphics
@testable import Galene
import XCTest

@MainActor
final class PointerResizeKeysTests: XCTestCase {
    private let z = kVK_ANSI_Z
    private let escape = kVK_Escape

    func testLettingTheModifierGoKeepsTheSizeAndTheHeldKeyTypesNothing() {
        var input = PointerResizeInput(holding: .maskAlternate)
        XCTAssertTrue(key(&input, z, .maskAlternate, isRepeat: true).consumed)
        XCTAssertNil(change(&input, [.maskAlternate, .maskShift]).ending)
        XCTAssertEqual(change(&input, .maskShift).ending, .kept)
        input.end(keysDown: [z])
        XCTAssertNil(change(&input, []).ending)
        XCTAssertTrue(key(&input, z, [], isRepeat: true).consumed)
        XCTAssertFalse(key(&input, kVK_ANSI_A, [], isRepeat: true).consumed)
        XCTAssertFalse(up(&input, z).consumed)
        XCTAssertFalse(input.ownsKeys)
        XCTAssertFalse(key(&input, z, [], isRepeat: true).consumed)
    }

    func testAFreshPressAlwaysReachesTheApp() {
        var input = PointerResizeInput(holding: .maskAlternate)
        XCTAssertFalse(key(&input, kVK_ANSI_A, .maskAlternate).consumed)
        XCTAssertFalse(up(&input, kVK_ANSI_A).consumed)
        input.end(keysDown: [z])
        XCTAssertFalse(key(&input, z, []).consumed)
        XCTAssertFalse(key(&input, z, [], isRepeat: true).consumed)
        XCTAssertFalse(key(&input, escape, []).consumed)
    }

    func testEscapeRestoresTheSizeAndIsSwallowedWithItsRelease() {
        var input = PointerResizeInput(holding: .maskAlternate)
        let press = key(&input, escape, .maskAlternate)
        XCTAssertTrue(press.consumed)
        XCTAssertEqual(press.ending, .restored)
        input.end(keysDown: [z, escape])
        XCTAssertTrue(key(&input, escape, .maskAlternate, isRepeat: true).consumed)
        XCTAssertTrue(up(&input, escape).consumed)
        XCTAssertFalse(up(&input, z).consumed)
        XCTAssertFalse(up(&input, escape).consumed)
        XCTAssertFalse(input.ownsKeys)
    }

    func testNothingStartsWithoutAModifierOrWithoutATap() {
        let fixture = Fixture()
        fixture.modifiers = .maskAlphaShift
        XCTAssertFalse(fixture.begin())
        fixture.modifiers = .maskAlternate
        fixture.tapIsAvailable = false
        XCTAssertFalse(fixture.begin())
        XCTAssertTrue(fixture.keys.isIdle)
    }

    func testAMissedReleaseEndsAtTheNextCheck() {
        let fixture = Fixture()
        XCTAssertTrue(fixture.begin())
        fixture.keys.check()
        XCTAssertTrue(fixture.endings.isEmpty)
        fixture.modifiers = []
        fixture.keys.check()
        XCTAssertEqual(fixture.endings, [.kept])
    }

    func testAResizeThatIsNoLongerWantedEndsAtTheNextCheck() {
        let fixture = Fixture()
        XCTAssertTrue(fixture.begin())
        fixture.isWanted = false
        fixture.keys.check()
        XCTAssertEqual(fixture.endings, [.kept])
    }

    func testTheTapGoesAwayWithTheLastHeldKeyEvenWhenItsReleaseIsMissed() async throws {
        let fixture = Fixture()
        fixture.keysDown = [z]
        XCTAssertTrue(fixture.begin())
        let tap = try XCTUnwrap(fixture.tap)
        fixture.keys.end()
        fixture.keys.check()
        XCTAssertTrue(CFMachPortIsValid(tap))
        let again = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(z), keyDown: true))
        again.flags = []
        again.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        XCTAssertNil(fixture.keys.handle(type: .keyDown, event: again))
        fixture.keysDown = []
        fixture.keys.check()
        XCTAssertFalse(CFMachPortIsValid(tap))
        XCTAssertTrue(fixture.keys.isIdle)
    }

    func testAKeyReportedAsHeldForeverDoesNotKeepTheTap() {
        let fixture = Fixture()
        fixture.keysDown = [z]
        XCTAssertTrue(fixture.begin())
        fixture.keys.end()
        for _ in 0 ..< PointerResizeKeys.longestKeyWait { fixture.keys.check() }
        XCTAssertTrue(fixture.keys.isIdle)
    }

    func testWithoutAHeldKeyTheTapGoesAwayRightAfterTheEnd() async {
        let fixture = Fixture()
        XCTAssertTrue(fixture.begin())
        fixture.keys.end()
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertTrue(fixture.keys.isIdle)
    }

    func testADisabledTapKeepsTheSizeAndEnds() throws {
        let fixture = Fixture()
        XCTAssertTrue(fixture.begin())
        let event = try XCTUnwrap(CGEvent(source: nil))
        XCTAssertNotNil(fixture.keys.handle(type: .tapDisabledByTimeout, event: event))
        XCTAssertEqual(fixture.endings, [.kept])
    }

    private func key(
        _ input: inout PointerResizeInput, _ code: Int, _ flags: CGEventFlags, isRepeat: Bool = false
    ) -> PointerResizeInput.Decision {
        input.handle(type: .keyDown, keyCode: code, flags: flags, isRepeat: isRepeat)
    }

    private func up(_ input: inout PointerResizeInput, _ code: Int) -> PointerResizeInput.Decision {
        input.handle(type: .keyUp, keyCode: code, flags: [], isRepeat: false)
    }

    private func change(_ input: inout PointerResizeInput, _ flags: CGEventFlags) -> PointerResizeInput.Decision {
        input.handle(type: .flagsChanged, keyCode: kVK_Option, flags: flags, isRepeat: false)
    }

    @MainActor
    private final class Fixture {
        var modifiers = CGEventFlags.maskAlternate
        var keysDown: Set<Int> = []
        var tapIsAvailable = true
        var isWanted = true
        var tap: CFMachPort?
        var endings: [PointerResizeInput.Ending] = []
        private(set) lazy var keys = PointerResizeKeys(operations: .init(
            createTap: { [unowned self] _, _, _, _, _, _ in
                tap = tapIsAvailable ? CFMachPortCreate(kCFAllocatorDefault, nil, nil, nil) : nil
                return tap
            },
            modifiers: { [unowned self] in modifiers },
            keysDown: { [unowned self] in keysDown }
        ))

        func begin() -> Bool {
            keys.begin(
                isStillWanted: { [unowned self] in isWanted },
                onEnding: { [unowned self] in
                    endings.append($0)
                    keys.end()
                }
            )
        }
    }
}
