// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
@preconcurrency import CoreGraphics
import Foundation

struct PointerResizeInput {
    enum Ending {
        case kept
        case restored
    }

    struct Decision {
        var consumed = false
        var ending: Ending?
    }

    private(set) var isActive = true
    private let heldModifiers: CGEventFlags
    private var ownedKeys: [Int: Bool] = [:]

    init(holding modifiers: CGEventFlags) {
        heldModifiers = modifiers
    }

    var ownsKeys: Bool {
        !ownedKeys.isEmpty
    }

    func isHeld(in flags: CGEventFlags) -> Bool {
        flags.contains(heldModifiers)
    }

    mutating func handle(type: CGEventType, keyCode: Int, flags: CGEventFlags, isRepeat: Bool) -> Decision {
        switch type {
        case .flagsChanged:
            return Decision(ending: isActive && !isHeld(in: flags) ? .kept : nil)
        case .keyDown where isRepeat:
            return Decision(consumed: isActive || ownedKeys[keyCode] != nil)
        case .keyDown where isActive && keyCode == kVK_Escape:
            ownedKeys[keyCode] = true
            return Decision(consumed: true, ending: .restored)
        case .keyDown:
            ownedKeys[keyCode] = nil
            return Decision()
        case .keyUp:
            return Decision(consumed: ownedKeys.removeValue(forKey: keyCode) == true)
        default:
            return Decision()
        }
    }

    mutating func end(keysDown: Set<Int>) {
        guard isActive else { return }
        isActive = false
        for key in keysDown where ownedKeys[key] == nil { ownedKeys[key] = false }
    }

    mutating func releaseKeys(notIn keysDown: Set<Int>) {
        ownedKeys = ownedKeys.filter { keysDown.contains($0.key) }
    }
}

@MainActor
final class PointerResizeKeys {
    struct Operations {
        var createTap: HotkeyCenter.WindowSwitcherTapFactory = CGEvent.tapCreate
        var modifiers: @MainActor () -> CGEventFlags = { CGEventSource.flagsState(.combinedSessionState) }
        var keysDown: @MainActor () -> Set<Int> = {
            Set((0 ..< 0x80).filter {
                !PointerResizeKeys.modifierKeys.contains($0)
                    && (CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0))
                        || CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)))
            })
        }
    }

    static let modifierKeys: ClosedRange<Int> = kVK_RightCommand ... kVK_Function
    static let checkInterval: TimeInterval = 0.1
    static let longestKeyWait = 100

    private let operations: Operations
    private var input: PointerResizeInput?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var timer: Timer?
    private var checksSinceEnd = 0
    private var onEnding: ((PointerResizeInput.Ending) -> Void)?
    private var isStillWanted: (() -> Bool)?

    init(operations: Operations = Operations()) {
        self.operations = operations
    }

    var isIdle: Bool {
        input == nil && tap == nil && timer == nil
    }

    var isHolding: Bool {
        input?.isActive == true
    }

    isolated deinit {
        stop()
    }

    func begin(
        withoutModifiers: Bool = false,
        isStillWanted: @escaping () -> Bool, onEnding: @escaping (PointerResizeInput.Ending) -> Void
    ) -> Bool {
        let held = operations.modifiers().intersection(MouseEventHandler.relevantModifierFlags)
        guard withoutModifiers || !held.isEmpty else { return false }
        stop()
        guard installTap() else { return false }
        input = PointerResizeInput(holding: held)
        self.isStillWanted = isStillWanted
        self.onEnding = onEnding
        checksSinceEnd = 0
        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        return true
    }

    func end() {
        guard input?.isActive == true else { return }
        input?.end(keysDown: operations.keysDown())
        isStillWanted = nil
        onEnding = nil
        checksSinceEnd = 0
        if input?.ownsKeys != true {
            DispatchQueue.main.async { [weak self] in
                if self?.input?.isActive == false, self?.input?.ownsKeys == false { self?.stop() }
            }
        }
    }

    private func finish(_ ending: PointerResizeInput.Ending) {
        onEnding?(ending)
        end()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        input = nil
        isStillWanted = nil
        onEnding = nil
        EventTapTeardown.tearDown(tap: &tap, runLoopSource: &runLoopSource)
    }

    func check() {
        guard let input else { return }
        if input.isActive {
            if !input.isHeld(in: operations.modifiers()) || isStillWanted?() != true { finish(.kept) }
            return
        }
        checksSinceEnd += 1
        self.input?.releaseKeys(notIn: operations.keysDown())
        if self.input?.ownsKeys != true || checksSinceEnd >= Self.longestKeyWait { stop() }
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            InputTapHealth.recordTapDisabled(mouse: false, byTimeout: type == .tapDisabledByTimeout)
            finish(.kept)
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard let decision = input?.handle(
            type: type,
            keyCode: Int(event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        ) else { return Unmanaged.passUnretained(event) }
        if let ending = decision.ending { finish(ending) }
        return decision.consumed ? nil : Unmanaged.passUnretained(event)
    }

    private func installTap() -> Bool {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let keys = Unmanaged<PointerResizeKeys>.fromOpaque(userInfo).takeUnretainedValue()
            return MainActor.assumeIsolated { keys.handle(type: type, event: event) }
        }
        guard let tap = operations.createTap(
            .cgSessionEventTap, .tailAppendEventTap, .defaultTap, CGEventMask(mask), callback,
            Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.tap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }
}
