// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
class NonactivatingPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }
}

@MainActor
final class NoticePanel: NSPanel {
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    convenience init(contentRect: CGRect, registry: OwnedWindowRegistry, surfaceID: String) {
        self.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.animationBehavior = .none
        registry.register(self, surfaceId: surfaceID, policy: SurfacePolicy(
            kind: .utility,
            hitTestPolicy: .interactive,
            capturePolicy: .excluded,
            suppressesManagedFocusRecovery: false
        ))
    }
}

@MainActor
final class PanelDismissalMonitor {
    static var screenFrames: @MainActor () -> [CGRect] = { NSScreen.screens.map(\.frame) }

    private static func displayFrames() -> [CGRect] {
        screenFrames().sorted { ($0.minX, $0.minY, $0.width, $0.height) < ($1.minX, $1.minY, $1.width, $1.height) }
    }

    private var panel: NSPanel?
    private var onDismiss: (() -> Void)?
    private var eventMonitors: [Any] = []
    private var screenObserver: NSObjectProtocol?

    func start(panel: NSPanel, onDismiss: @escaping () -> Void) {
        stop()
        self.panel = panel
        self.onDismiss = onDismiss

        let local = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]
        ) { [weak self] event in
            self?.handleLocalEvent(event) == true ? nil : event
        }
        let globalMouse = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handlePointer(location: NSEvent.mouseLocation)
            }
        }
        let globalKey = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                if event.keyCode == 53 {
                    self?.onDismiss?()
                }
            }
        }
        eventMonitors = [local, globalMouse, globalKey].compactMap { $0 }
        let frames = Self.displayFrames()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard PanelDismissalMonitor.displayFrames() != frames else { return }
                self?.onDismiss?()
            }
        }
    }

    func stop() {
        for monitor in eventMonitors {
            NSEvent.removeMonitor(monitor)
        }
        eventMonitors = []
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        panel = nil
        onDismiss = nil
    }

    func handleLocalEvent(_ event: NSEvent) -> Bool {
        guard let panel else { return false }
        if event.type == .keyDown {
            guard event.keyCode == 53 else { return false }
            onDismiss?()
            return true
        }
        guard let window = event.window else {
            handlePointer(location: NSEvent.mouseLocation)
            return false
        }
        guard window === panel else {
            onDismiss?()
            return false
        }
        if panel.frame.contains(window.convertPoint(toScreen: event.locationInWindow)) { return false }
        onDismiss?()
        return true
    }

    func handlePointer(location: CGPoint) {
        guard let panel, !panel.frame.contains(location) else { return }
        onDismiss?()
    }
}
