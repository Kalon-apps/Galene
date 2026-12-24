// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class OverviewInputRelay {
    static let longestWait: Duration = .seconds(1)
    static let check: Duration = .milliseconds(8)
    static let doubleClickReach: CGFloat = 8
    static let doubleClickTime: Duration = .milliseconds(500)

    let destination: pid_t?
    private let environment: OverviewEnvironment
    private var pressedKeys: Set<UInt16>
    private var keys: [CGEvent] = []
    private var sendsKeys = false
    private var expectsMoreOfTheClick: Bool
    private var clickLocation: CGPoint?
    private var doWindowsStand = false
    private var isFinished = false
    private(set) var hasSeenResignation = false
    private var delivery: Task<Void, Never>?
    private var clickEnd: Task<Void, Never>?
    var letClicksThrough: () -> Void = {}

    init(
        destination: pid_t?, environment: OverviewEnvironment, pressedKeys: Set<UInt16>, startedByClick: Bool = false
    ) {
        self.destination = destination
        self.environment = environment
        self.pressedKeys = pressedKeys
        expectsMoreOfTheClick = startedByClick
        delivery = Task {
            await wait(atMost: Self.longestWait) { isDestinationInFront }
            if !Task.isCancelled { sendKeys() }
        }
        guard startedByClick else { return }
        clickEnd = Task {
            await wait(atMost: Self.doubleClickTime) { !expectsMoreOfTheClick }
            if !Task.isCancelled { clickIsOver() }
        }
    }

    private func wait(atMost longest: Duration, until isReached: () -> Bool) async {
        var waited: Duration = .zero
        while !Task.isCancelled, waited < longest, !isReached() {
            await environment.wait(Self.check)
            waited += Self.check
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
            if event.clickCount == 1 { clickIsOver() }
        case .mouseMoved:
            pointerMoved(to: event.cgEvent?.location)
        case .scrollWheel:
            clickIsOver()
        default:
            break
        }
    }

    func applicationResigned() {
        hasSeenResignation = true
        sendKeys()
    }

    func windowsAreInPlace() {
        doWindowsStand = true
        if !expectsMoreOfTheClick { letClicksThrough() }
    }

    func finish() {
        isFinished = true
        stopClicks()
    }

    func stop() {
        delivery?.cancel()
        stopClicks()
        keys = []
    }

    private func stopClicks() {
        clickEnd?.cancel()
        letClicksThrough = {}
    }

    private var isDestinationInFront: Bool {
        guard let destination else { return isFinished }
        return hasSeenResignation || environment.frontmostApplicationPID() == destination
    }

    private func clickIsOver() {
        expectsMoreOfTheClick = false
        if doWindowsStand { letClicksThrough() }
    }

    private func pointerMoved(to location: CGPoint?) {
        guard let location, expectsMoreOfTheClick else { return }
        let start = clickLocation ?? location
        clickLocation = start
        if hypot(location.x - start.x, location.y - start.y) > Self.doubleClickReach { clickIsOver() }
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
}
