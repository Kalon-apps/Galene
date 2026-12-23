// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor
struct ConfigScriptFocusObservers {
    var workspace: ConfigScriptEventObservers?
    var window: ConfigScriptEventObservers?
    var monitor: ConfigScriptEventObservers?
}

@MainActor
final class ConfigScriptEventObservers {
    private(set) weak var controller: WMController?
    private(set) var kinds: Set<ConfigScriptEventKind> = []
    private(set) var nativeDemand: NativeDemand = []
    var applicationRegistrationFloor: UInt64 = 0
    var geometryQueryFloor: UInt64 = 0
    var geometryPressFloor: UInt64 = 0

    struct NativeDemand: OptionSet {
        let rawValue: UInt8

        static let monitorAdded = Self(rawValue: 1 << 0)
        static let monitorRemoved = Self(rawValue: 1 << 1)
        static let monitorLayoutChanged = Self(rawValue: 1 << 2)
        static let windowUpdateState = Self(rawValue: 1 << 3)
        static let windowFullscreen = Self(rawValue: 1 << 4)

        init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        init(kinds: Set<ConfigScriptEventKind>) {
            self = []
            if kinds.contains(.monitorAdded) { insert(.monitorAdded) }
            if kinds.contains(.monitorRemoved) { insert(.monitorRemoved) }
            if kinds.contains(.monitorLayoutChanged) { insert(.monitorLayoutChanged) }
            if kinds.contains(.windowUpdateState) { insert(.windowUpdateState) }
            if kinds.contains(.windowFullscreen) { insert(.windowFullscreen) }
        }
    }

    enum Admission {
        case current
        case application(UInt64)
        case geometry(query: UInt64?, press: UInt64?)
    }

    let nativeInput: ConfigScriptEventInput
    private(set) var focusReceiver: ConfigScriptFocusReceiver?
    var windowStates = ConfigScriptObservedWindowStates()
    var geometry = ConfigScriptObservedGeometry()
    var catalogMonitorContext: WorkspaceManager.MonitorResolutionContext?
    var layoutBaseline = ConfigScriptLayoutBaseline.waitingForServices
    var lastPublishedAppearance: Bool?
    private var queue: ConfigScriptCallbackQueue?
    private let deliver: (@MainActor (ConfigScriptEventKind, ConfigScriptEventPayload) -> Void)?

    var hasSynchronousDelivery: Bool {
        deliver != nil
    }

    init(
        controller: WMController, kinds: Set<ConfigScriptEventKind>,
        queue: ConfigScriptCallbackQueue? = nil,
        deliver: (@MainActor (ConfigScriptEventKind, ConfigScriptEventPayload) -> Void)? = nil
    ) {
        self.controller = controller
        nativeInput = controller.registerConfigEventInput()
        self.queue = queue
        self.deliver = deliver
        updateSubscriptions(on: controller, to: kinds)
    }

    func stop() {
        guard let controller else { return }
        queue = nil
        updateSubscriptions(on: controller, to: [])
        self.controller = nil
    }

    static func modeChanged(_ kind: KeyboardModeKind, controller: WMController) {
        publishRegistered(.keybindsSubmap, in: &controller.scriptModeObserver, controller: controller) {
            .init(name: kind == .named ? controller.keyboardModeName ?? kind.rawValue : kind.rawValue)
        }?()
    }

    static func workspaceChanged(_ id: WorkspaceDescriptor.ID?, name: String?, controller: WMController) {
        publishRegistered(.workspaceActive, in: &controller.scriptFocusObservers.workspace, controller: controller) {
            let value: ConfigScriptNativeEvent.ID = if let id { .workspace(id) } else { .none }
            return .init(id: value, name: name)
        }?()
    }

    static func windowChanged(_ token: WindowToken?, controller: WMController) {
        publishRegistered(.windowActive, in: &controller.scriptFocusObservers.window, controller: controller) {
            guard let token else { return .init() }
            var identity = controller.workspaceManager.configWindow(for: token)
            var bundle = identity?.takeBundle()
            if bundle == nil { bundle = controller.appInfoCache.cachedBundleId(for: token.pid) }
            return .init(
                id: .window(token, controller.scriptSession.identity, controller.scriptSession.epoch),
                bundleId: consume bundle
            )
        }?()
    }

    static func monitorChanged(_ id: Monitor.ID?, name: String?, controller: WMController) {
        publishRegistered(.monitorFocused, in: &controller.scriptFocusObservers.monitor, controller: controller) {
            let value: ConfigScriptNativeEvent.ID = if let id { .monitor(id) } else { .none }
            return .init(id: value, name: name)
        }?()
    }

    private static func publishRegistered(
        _ kind: ConfigScriptEventKind, in registration: inout ConfigScriptEventObservers?, controller: WMController,
        event: @MainActor () -> ConfigScriptNativeEvent
    ) -> (@MainActor () -> Void)? {
        guard let registration else { return nil }
        let value = event()
        #if OMNIWM_CONFIG_CALLBACK_TRACE
            ConfigScriptLatencyTrace.mark(.eventPublished)
            ConfigScriptLatencyTrace.eventPayloadBuilt()
        #endif
        if let deliver = registration.deliver {
            let payload = value.payload()
            return { deliver(kind, payload) }
        }
        ConfigScriptCallbackQueue.publish(kind, consume value, in: &registration.queue, controller: controller)
        return nil
    }

    func publishNative(_ kind: ConfigScriptEventKind, _ event: consuming ConfigScriptNativeEvent) {
        guard let controller else { return }
        publishNative(kind, consume event, controller: controller)
    }

    func publishNative(
        _ kind: ConfigScriptEventKind, _ event: consuming ConfigScriptNativeEvent,
        controller: WMController, admission: Admission = .current
    ) {
        guard accepts(admission) else { return }
        #if OMNIWM_CONFIG_CALLBACK_TRACE
            ConfigScriptLatencyTrace.mark(.eventPublished)
            ConfigScriptLatencyTrace.eventPayloadBuilt()
        #endif
        if let deliver {
            deliver(kind, event.payload())
        } else {
            ConfigScriptCallbackQueue.publish(kind, consume event, in: &queue, controller: controller)
        }
    }

    func publishNative(
        _ kind: ConfigScriptEventKind, _ event: consuming ConfigScriptNativeEvent, in manager: WorkspaceManager
    ) {
        #if OMNIWM_CONFIG_CALLBACK_TRACE
            ConfigScriptLatencyTrace.mark(.eventPublished)
            ConfigScriptLatencyTrace.eventPayloadBuilt()
        #endif
        if let deliver {
            deliver(kind, event.payload())
        } else {
            ConfigScriptCallbackQueue.publish(
                kind, consume event, in: &queue, manager: manager, observer: self
            )
        }
    }

    func recordMissedEdges(_ count: Int, kind: ConfigScriptEventKind) {
        queue?.recordMissedEdges(count, kind: kind)
    }

    func publishTitle(_ title: consuming ConfigScriptWindowTitle, controller: WMController) {
        #if OMNIWM_CONFIG_CALLBACK_TRACE
            ConfigScriptLatencyTrace.mark(.eventPublished)
            ConfigScriptLatencyTrace.eventPayloadBuilt()
        #endif
        if let deliver {
            let id = ConfigScriptWindowID.string(title.token, session: title.session)
            deliver(.windowTitle, title.payload(id: id))
        } else {
            ConfigScriptCallbackQueue.publishTitle(consume title, in: &queue, controller: controller)
        }
    }
}

extension ConfigScriptEventObservers {
    private func updateSubscriptions(on controller: WMController, to desired: Set<ConfigScriptEventKind>) {
        let previous = kinds
        let added = desired.subtracting(previous)
        let removed = previous.subtracting(desired)
        kinds = desired
        nativeDemand = NativeDemand(kinds: desired)
        updateFocus(on: controller, added: added, removed: removed)
        installWindowEdges(on: controller, kinds: added)
        detachWindowEdges(from: controller, kinds: removed)
        installWindowStates(on: controller, added: added)
        detachWindowStates(from: controller, removed: removed)
        updateGeometry(on: controller, previous: previous)
        installTopologyEdges(on: controller, kinds: added)
        detachTopologyEdges(from: controller, kinds: removed)
        updateAppSystem(on: controller, added: added, removed: removed)
        if added.contains(.layoutChanged) { installLayoutObserver(on: controller) }
        if removed.contains(.layoutChanged), controller.scriptLayoutObserver === self {
            controller.scriptLayoutObserver = nil
        }
    }

    private func updateFocus(
        on controller: WMController, added: Set<ConfigScriptEventKind>, removed: Set<ConfigScriptEventKind>
    ) {
        let focus: Set<ConfigScriptEventKind> = [.workspaceActive, .windowActive, .monitorFocused]
        if !added.isDisjoint(with: focus) || !removed.isDisjoint(with: focus) {
            if let focusReceiver { NotificationCenter.default.removeObserver(focusReceiver) }
            let active = kinds.intersection(focus)
            focusReceiver = active.isEmpty ? nil : ConfigScriptFocusReceiver(controller: controller, kinds: active)
        }
        if added.contains(.workspaceActive) { controller.scriptFocusObservers.workspace = self }
        if added.contains(.windowActive) { controller.scriptFocusObservers.window = self }
        if added.contains(.monitorFocused) { controller.scriptFocusObservers.monitor = self }
        if added.contains(.keybindsSubmap) { controller.scriptModeObserver = self }
        if removed.contains(.workspaceActive), controller.scriptFocusObservers.workspace === self {
            controller.scriptFocusObservers.workspace = nil
        }
        if removed.contains(.windowActive), controller.scriptFocusObservers.window === self {
            controller.scriptFocusObservers.window = nil
        }
        if removed.contains(.monitorFocused), controller.scriptFocusObservers.monitor === self {
            controller.scriptFocusObservers.monitor = nil
        }
        if removed.contains(.keybindsSubmap), controller.scriptModeObserver === self {
            controller.scriptModeObserver = nil
        }
    }

    private func accepts(_ admission: Admission) -> Bool {
        switch admission {
        case .current:
            return true
        case let .application(registration):
            return registration >= applicationRegistrationFloor
        case let .geometry(query, press):
            if let query, query < geometryQueryFloor { return false }
            if let press, press < geometryPressFloor { return false }
            return true
        }
    }
}
