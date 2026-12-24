// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

@MainActor
final class OverviewInputSession {
    private let environment: OverviewEnvironment
    private weak var wmController: WMController?
    private var reservesKeyboard = false
    private var localEventMonitor: Any?
    private var applicationDidResignObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private var inputHandler: OverviewInputHandler?
    private(set) var pressedKeys: Set<UInt16> = []
    var relay: OverviewInputRelay?
    private var onResignActive: (() -> Void)?
    private var onDisplayChange: (() -> Void)?

    init(environment: OverviewEnvironment, wmController: WMController) {
        self.environment = environment
        self.wmController = wmController
    }

    func start(
        inputHandler: OverviewInputHandler?,
        onResignActive: @escaping () -> Void,
        onDisplayChange: @escaping () -> Void
    ) {
        self.inputHandler = inputHandler
        self.onResignActive = onResignActive
        self.onDisplayChange = onDisplayChange
        refreshShortcutsIfActive()
        installLocalEventMonitor()
        installApplicationDidResignObserver()
        installScreenParametersObserver()
    }

    func claimKeyboard() {
        guard !reservesKeyboard, let inputHandler, let wmController else { return }
        reservesKeyboard = true
        wmController.hotkeys.setOverviewShortcutChords(inputHandler.shortcuts.overviewChords)
    }

    func refreshShortcutsIfActive() {
        guard let inputHandler, let wmController else { return }
        let shortcuts = wmController.presentationShortcuts()
        inputHandler.shortcuts = shortcuts
        if reservesKeyboard {
            wmController.hotkeys.setOverviewShortcutChords(shortcuts.overviewChords)
        }
    }

    func releaseKeyboard() {
        guard reservesKeyboard else { return }
        reservesKeyboard = false
        wmController?.hotkeys.setOverviewShortcutChords([])
    }

    func stop() {
        releaseKeyboard()
        removeLocalEventMonitor()
        removeApplicationDidResignObserver()
        removeScreenParametersObserver()
        inputHandler = nil
        relay = nil
        pressedKeys = []
        onResignActive = nil
        onDisplayChange = nil
    }

    private func installLocalEventMonitor() {
        removeLocalEventMonitor()
        localEventMonitor = environment.addLocalEventMonitor(Self.events) { [weak self] event in
            guard let self else { return event }
            return self.handles(event) ? nil : event
        }
    }

    private static let events: NSEvent.EventTypeMask = [
        .keyDown, .keyUp, .magnify, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged,
        .mouseMoved, .scrollWheel
    ]

    private func handles(_ event: NSEvent) -> Bool {
        if let relay, event.window == nil || event.window is OverviewWindow {
            guard event.type != .magnify else { return true }
            relay.take(event)
            return true
        }
        switch event.type {
        case .magnify:
            return inputHandler?.handleMagnification(event) == true
        case .keyDown:
            pressedKeys.insert(event.keyCode)
            guard inputHandler?.handleKeyDown(event) != true else { return true }
            pressedKeys.remove(event.keyCode)
            return false
        case .keyUp:
            pressedKeys.remove(event.keyCode)
            return false
        default:
            return false
        }
    }

    private func removeLocalEventMonitor() {
        if let localEventMonitor {
            environment.removeEventMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
    }

    private func installApplicationDidResignObserver() {
        removeApplicationDidResignObserver()
        applicationDidResignObserver = environment.notificationCenter.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onResignActive?()
            }
        }
    }

    private func removeApplicationDidResignObserver() {
        if let applicationDidResignObserver {
            environment.notificationCenter.removeObserver(applicationDidResignObserver)
            self.applicationDidResignObserver = nil
        }
    }

    private func installScreenParametersObserver() {
        removeScreenParametersObserver()
        screenParametersObserver = environment.notificationCenter.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onDisplayChange?()
            }
        }
    }

    private func removeScreenParametersObserver() {
        if let screenParametersObserver {
            environment.notificationCenter.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
    }
}
