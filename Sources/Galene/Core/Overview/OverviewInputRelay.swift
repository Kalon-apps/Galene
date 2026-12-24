// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class OverviewInputRelay {
    static let longestWait: Duration = .seconds(1)
    static let check: Duration = .milliseconds(8)

    let destination: pid_t?
    private let environment: OverviewEnvironment
    private let startedByClick: Bool
    private var pressedKeys: Set<UInt16>
    private var keys: [CGEvent] = []
    private var clicks: [CGEvent] = []
    private var press: [CGEvent] = []
    private var dropsPress = false
    private var hasSeenPress = false
    private var sendsKeys = false
    private var sendsClicks = false
    private var isFinished = false
    private(set) var hasSeenResignation = false
    private var delivery: Task<Void, Never>?
    var letClicksThrough: () -> Void = {}

    init(
        destination: pid_t?, environment: OverviewEnvironment, pressedKeys: Set<UInt16>, startedByClick: Bool = false
    ) {
        self.destination = destination
        self.environment = environment
        self.pressedKeys = pressedKeys
        self.startedByClick = startedByClick
        delivery = Task {
            var waited: Duration = .zero
            while !Task.isCancelled, waited < Self.longestWait, !isDestinationInFront {
                await environment.wait(Self.check)
                waited += Self.check
            }
            if !Task.isCancelled { sendKeys() }
        }
    }

    var expectsResignation: Bool {
        guard let destination else { return false }
        return !hasSeenResignation && destination != environment.currentProcessID()
    }

    func take(_ event: NSEvent) {
        switch event.type {
        case .keyDown,
             .keyUp:
            takeKey(event)
        case .leftMouseDown,
             .rightMouseDown,
             .otherMouseDown:
            dropsPress = startedByClick && !hasSeenPress && event.clickCount == 2
            hasSeenPress = true
            if !dropsPress { hold(event) }
        case .leftMouseDragged,
             .rightMouseDragged,
             .otherMouseDragged:
            if !press.isEmpty { hold(event) }
        case .leftMouseUp,
             .rightMouseUp,
             .otherMouseUp:
            guard !press.isEmpty else { return }
            hold(event)
            clicks += press
            press = []
            if sendsClicks { sendHeldClicks() }
        case .scrollWheel:
            if sendsClicks, press.isEmpty { letClicksThrough() }
        default:
            break
        }
    }

    func applicationResigned() {
        hasSeenResignation = true
        sendKeys()
    }

    func windowsAreInPlace() {
        sendsClicks = true
        if !startedByClick || !clicks.isEmpty { sendHeldClicks() }
    }

    func finish() {
        isFinished = true
        clicks += press
        press = []
        sendHeldClicks()
    }

    func stop() {
        delivery?.cancel()
        letClicksThrough = {}
        keys = []
        clicks = []
        press = []
    }

    private var isDestinationInFront: Bool {
        guard let destination else { return isFinished }
        return hasSeenResignation || environment.frontmostApplicationPID() == destination
    }

    private func hold(_ event: NSEvent) {
        guard let source = event.cgEvent,
              let copy = CGEvent(
                  mouseEventSource: nil, mouseType: source.type, mouseCursorPosition: source.location,
                  mouseButton: CGMouseButton(rawValue: UInt32(max(0, event.buttonNumber))) ?? .left
              ) else { return }
        copy.flags = source.flags
        for field in [
            CGEventField.mouseEventClickState, .mouseEventButtonNumber, .mouseEventDeltaX, .mouseEventDeltaY
        ] {
            copy.setIntegerValueField(field, value: source.getIntegerValueField(field))
        }
        press.append(copy)
    }

    private func takeKey(_ event: NSEvent) {
        if pressedKeys.contains(event.keyCode) {
            if event.type == .keyUp { pressedKeys.remove(event.keyCode) }
            return
        }
        guard let key = event.cgEvent else { return }
        keys.append(key)
        if sendsKeys { sendKeys() }
    }

    private func sendKeys() {
        sendsKeys = true
        guard let destination = destination ?? environment.frontmostApplicationPID() else { return }
        let held = keys
        keys = []
        for key in held { environment.postKey(key, destination) }
    }

    private func sendHeldClicks() {
        letClicksThrough()
        let held = clicks
        clicks = []
        for click in held { environment.postClick(click) }
    }
}
