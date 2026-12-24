// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class OverviewInputRelay {
    static let longestWait: Duration = .milliseconds(250)

    let destination: pid_t?
    private let environment: OverviewEnvironment
    private var pressedKeys: Set<UInt16>
    private var keys: [CGEvent] = []
    private var clicks: [CGEvent] = []
    private var press: CGEvent?
    private var sendsKeys = false
    private var sendsClicks = false
    private(set) var hasSeenResignation = false
    private var deadline: Task<Void, Never>?
    var letClicksThrough: () -> Void = {}

    init(destination: pid_t?, environment: OverviewEnvironment, pressedKeys: Set<UInt16>) {
        self.destination = destination
        self.environment = environment
        self.pressedKeys = pressedKeys
        deadline = Task { [weak self] in
            await environment.wait(Self.longestWait)
            if !Task.isCancelled { self?.sendKeys() }
        }
    }

    func take(_ event: NSEvent) {
        switch event.type {
        case .keyDown,
             .keyUp:
            takeKey(event)
        case .leftMouseDown,
             .rightMouseDown,
             .otherMouseDown:
            press = event.clickCount > 1 ? nil : event.cgEvent
        case .leftMouseUp,
             .rightMouseUp,
             .otherMouseUp:
            guard let press, let release = event.cgEvent else { return }
            self.press = nil
            release.location = press.location
            clicks += [press, release]
            if sendsClicks { sendHeldClicks() }
        default:
            break
        }
    }

    func applicationResigned() {
        hasSeenResignation = true
        sendKeys()
    }

    func windowsAreInPlace(startedByClick: Bool) {
        sendsClicks = true
        if !startedByClick || !clicks.isEmpty { sendHeldClicks() }
    }

    func finish() {
        deadline?.cancel()
        sendKeys()
        sendHeldClicks()
    }

    func stop() {
        deadline?.cancel()
        sendKeys()
        letClicksThrough = {}
        clicks = []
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
        let held = keys
        keys = []
        guard let destination = destination ?? environment.frontmostApplicationPID(),
              destination != environment.currentProcessID() else { return }
        for key in held { environment.postKey(key, destination) }
    }

    private func sendHeldClicks() {
        letClicksThrough()
        let held = clicks
        clicks = []
        for click in held { environment.postClick(click) }
    }
}
