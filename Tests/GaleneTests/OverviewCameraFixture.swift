// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import Galene
import XCTest

@MainActor
final class OverviewCameraFixture {
    @MainActor
    final class Pictures {
        private(set) var asked: [String] = []
        private(set) var isStopped = false
        private var waiting: [(name: String, answer: CheckedContinuation<Void, Never>)] = []
        private var sleeping: [CheckedContinuation<Void, Never>] = []
        var isAvailable = true
        let image: CGImage

        init() {
            image = CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!.makeImage()!
        }

        var source: OverviewStillSource {
            var source = OverviewStillSource()
            source.isAvailable = { self.isAvailable }
            source.window = { token, detail in
                await self.wait(for: "\(token.windowId) \(detail)")
                return OverviewStill(image: self.image, size: CGSize(width: 500, height: 400), cornerRadius: 10)
            }
            source.wallpaper = { _ in
                await self.wait(for: "wallpaper")
                return self.image
            }
            source.sleep = { _ in await withCheckedContinuation { self.sleeping.append($0) } }
            return source
        }

        func deliverNext() async {
            for _ in 0 ..< 100 where waiting.isEmpty { await Task.yield() }
            guard !waiting.isEmpty else { return }
            waiting.removeFirst().answer.resume()
            for _ in 0 ..< 10 { await Task.yield() }
        }

        func deliverAll() async {
            for _ in 0 ..< 20 { await deliverNext() }
        }

        func letTheWaitEnd() async {
            for _ in 0 ..< 10 { await Task.yield() }
            for sleeper in sleeping { sleeper.resume() }
            sleeping = []
            for _ in 0 ..< 10 { await Task.yield() }
        }

        func finish() {
            isStopped = true
            for waiter in waiting { waiter.answer.resume() }
            for sleeper in sleeping { sleeper.resume() }
            waiting = []
            sleeping = []
        }

        private func wait(for name: String) async {
            asked.append(name)
            guard !isStopped else { return }
            await withCheckedContinuation { waiting.append((name, $0)) }
        }
    }

    let controller: WMController
    let monitor: Monitor
    let workspaceIds: [WorkspaceDescriptor.ID]
    let handles: [[WindowHandle]]
    let pictures = Pictures()
    let notificationCenter = NotificationCenter()
    let previews = OverviewPreviewTestDriver()
    private(set) lazy var capture = previews.makeCapture()
    private(set) var overview: OverviewController!
    private(set) var transitions: [OverviewNativeTransition] = []
    private(set) var focused: [WindowHandle] = []
    private(set) var reactivated: [pid_t] = []
    private(set) var activations = 0
    private(set) var sentKeys: [(code: Int64, isDown: Bool, pid: pid_t)] = []
    private(set) var sentClicks: [(type: CGEventType, location: CGPoint, overviewTookClicks: Bool)] = []
    private var handleEvent: ((NSEvent) -> NSEvent?)?
    private var waits: [CheckedContinuation<Void, Never>] = []
    private var handoffs: [@MainActor () -> Void] = []
    var windowsAreInPlace = true
    var frontmost: pid_t? = 4_000
    var windowsFromFront: [Int] = []

    init(windowCounts: [Int] = [2, 2], stills: Bool = true) throws {
        let directory = TestTemporaryDirectory.make(prefix: "GaleneOverviewCamera")
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false),
            runtimeState: RuntimeStateStore(directory: directory.appendingPathComponent("state"), deferSaves: false),
            autosaveEnabled: false
        )
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        monitor = Monitor(
            id: .init(displayId: 99_100), displayId: 99_100, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Camera"
        )
        settings.workspaces.configurations = windowCounts.indices.map {
            WorkspaceConfiguration(name: String($0 + 1), monitorAssignment: .main, layoutType: .dwindle)
        }
        controller = WMController(settings: settings, windowFocusOperations: WindowFocusOperations(
            activateApp: { _ in }, focusSpecificWindow: { _, _, _ in }, raiseWindow: { _ in }
        ))
        controller.motionPolicy.animationsEnabled = true
        let manager = controller.workspaceManager
        manager.applyMonitorConfigurationChange([monitor])
        manager.applySettings()
        workspaceIds = try windowCounts.indices.map { try XCTUnwrap(manager.workspaceId(named: String($0 + 1))) }
        XCTAssertTrue(manager.setActiveWorkspace(workspaceIds[0], on: monitor.id))
        _ = manager.setInteractionMonitor(monitor.id)
        handles = zip(windowCounts, workspaceIds).enumerated().map { workspace, item in
            (0 ..< item.0).compactMap { index in
                let number = 4_000 + workspace * 100 + index
                let token = manager.addWindow(
                    AXWindowRef(element: AXUIElementCreateApplication(pid_t(number)), windowId: number),
                    pid: pid_t(number), windowId: number, to: item.1
                )
                return manager.handle(for: token)
            }
        }
        overview = OverviewController(
            wmController: controller, motionPolicy: controller.motionPolicy, environment: makeEnvironment(),
            previewCapture: capture, stillSource: stills ? pictures.source : nil,
            animationInstaller: { [weak self] _, transition, _ in
                self?.transitions.append(transition)
                return true
            }
        )
        overview.areWindowsInPlace = { [weak self] _ in self?.windowsAreInPlace ?? true }
        overview.onActivateWindow = { [weak self] handle, _ in self?.focused.append(handle) }
        overview.onActivateWorkspace = { [weak self] in
            guard let self else { return false }
            return controller.workspaceManager.setActiveWorkspace($0, on: monitor.id)
        }
        overview.onPrepareActivation = { [weak self] _, workspaceId in
            guard let self else { return }
            _ = controller.workspaceManager.setActiveWorkspace(workspaceId, on: monitor.id)
        }
    }

    private func makeEnvironment() -> OverviewEnvironment {
        var environment = OverviewEnvironment()
        environment.frontmostApplicationPID = { [weak self] in self?.frontmost }
        environment.currentProcessID = { 1 }
        environment.activateGalene = { [weak self] in self?.activations += 1 }
        environment.activateApplication = { [weak self] in self?.reactivated.append($0) }
        environment.addLocalEventMonitor = { [weak self] _, handler in
            self?.handleEvent = handler
            return NSObject()
        }
        environment.removeEventMonitor = { [weak self] _ in self?.handleEvent = nil }
        environment.wait = { [weak self] _ in
            await withCheckedContinuation { continuation in
                if let self { self.waits.append(continuation) } else { continuation.resume() }
            }
        }
        environment.postKey = { [weak self] event, pid in
            self?.sentKeys.append((event.getIntegerValueField(.keyboardEventKeycode), event.type == .keyDown, pid))
        }
        environment.postClick = { [weak self] event in
            guard let self else { return }
            sentClicks.append((event.type, event.location, !panel.ignoresMouseEvents))
        }
        environment.notificationCenter = notificationCenter
        environment.schedulePostCloseHandoff = { [weak self] in self?.handoffs.append($0) }
        environment.windowTitle = { "Document \($0.windowId)" }
        environment.windowFrame = { CGRect(x: 100 + $0.windowId % 100 * 550, y: 100, width: 500, height: 400) }
        environment.windowsFromFront = { [weak self] in self?.windowsFromFront ?? [] }
        return environment
    }

    var panel: OverviewWindow {
        overview.windowSession.primaryOverviewWindow()!
    }

    var view: OverviewView {
        panel.overlayView
    }

    func handOver() {
        let due = handoffs
        handoffs = []
        for handoff in due { handoff() }
    }

    func scroll() throws -> Bool {
        let event = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 40, wheel2: 0, wheel3: 0
        ))
        return handleEvent?(try XCTUnwrap(NSEvent(cgEvent: event))) == nil
    }

    func timePasses() async {
        for _ in 0 ..< 10 { await Task.yield() }
        let due = waits
        waits = []
        for wait in due { wait.resume() }
        for _ in 0 ..< 10 { await Task.yield() }
    }

    @discardableResult
    func key(_ code: Int, down: Bool = true, characters: String = "a") throws -> Bool {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
            keyCode: UInt16(code)
        ))
        return handleEvent?(event) == nil
    }

    @discardableResult
    func mouse(_ type: CGEventType, at point: CGPoint, clickCount: Int64 = 1) throws -> Bool {
        let event = try XCTUnwrap(CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left
        ))
        event.setIntegerValueField(.mouseEventClickState, value: clickCount)
        return handleEvent?(try XCTUnwrap(NSEvent(cgEvent: event))) == nil
    }

    var layers: OverviewLayerRenderer {
        view.layerRenderer
    }

    func finishAnimation() {
        overview.animator?.animationCompleted(
            displayId: monitor.displayId, generation: overview.animator?.generation ?? 0
        )
    }

    func openCompletely() async {
        overview.open()
        await pictures.deliverAll()
        finishAnimation()
    }

    func end() {
        for wait in waits { wait.resume() }
        waits = []
        pictures.finish()
        previews.finish()
        overview.invalidateDeferredActionsForServiceStop()
    }
}
