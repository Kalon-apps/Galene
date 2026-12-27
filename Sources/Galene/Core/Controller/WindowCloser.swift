// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import ApplicationServices

/// Closes a window, and ends its app when that was the last one, as on Linux.
///
/// The app is asked first, by its close button and then the way Cmd+Q asks it, so that it can store what it wants.
/// It cannot refuse: a question ("Save changes?") or a window that stays gets it killed, and unsaved work is lost.
@MainActor
final class WindowCloser {
    struct Target {
        let pid: pid_t
        let bundleId: String?
        /// Nil when the app in front has no window.
        let windowId: Int?
    }

    enum Press {
        case pressed, noButton, noAnswer
    }

    struct System {
        var pressClose: @MainActor (Target) -> Press
        /// Also on workspaces that are not in front, and one that has just closed while Galene still keeps its place.
        var openWindows: @MainActor (pid_t) -> Set<Int>
        /// On the screen right now.
        var shownWindows: @MainActor (pid_t) -> Set<Int>
        var askToQuit: @MainActor (pid_t) -> Void
        var force: @MainActor (pid_t) -> Void
        var isRunning: @MainActor (pid_t) -> Bool
        var now: @MainActor () -> Duration
        var sleep: @MainActor (Duration) async throws -> Void
        /// A minimized window of the app, which is not on the screen. The windows given are not asked.
        var minimizedWindows: @MainActor (pid_t, Set<Int>) -> Set<Int> = { _, _ in [] }
        /// Sheets and dialogs that hold up another window of the app.
        var questions: @MainActor (pid_t) -> Set<Int> = { _ in [] }
        /// Lives in the menu bar or the background, where there is no last window.
        var isBackground: @MainActor (pid_t) -> Bool = { _ in false }
        /// On the person's list of apps that are always kept running.
        var isKept: @MainActor (String?) -> Bool = { _ in false }
    }

    static let step: Duration = .milliseconds(100)
    /// How long a window may stay after each polite request. One that is left over disappears sooner.
    static let politeTime: Duration = .milliseconds(500)
    /// How long an app without a window may take to finish. Nobody sees it, and it may still be storing something.
    static let stuckTime: Duration = .seconds(5)
    /// After this the wish to close is forgotten.
    static let patience: Duration = .seconds(30)

    private let system: System
    private(set) var running: [pid_t: Task<Void, Never>] = [:]

    init(system: System) {
        self.system = system
    }

    /// Their windows close, but they are part of the desktop and stay.
    static func neverEnds(_ bundleId: String?, pid: pid_t) -> Bool {
        guard pid > 1, pid != getpid() else { return true }
        guard let bundleId = bundleId?.lowercased() else { return false }
        return [
            "com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver",
            "com.apple.controlcenter", "com.apple.notificationcenterui"
        ].contains(bundleId) || bundleId == "dev.kalon" || bundleId.hasPrefix("dev.kalon.")
    }

    func onlyWindow(of pid: pid_t) -> Int? {
        let open = system.openWindows(pid)
        return open.count == 1 ? open.first : nil
    }

    func close(_ target: Target) -> Bool {
        // Before asking: a question it brings up at once is no other window.
        let shown = system.openWindows(target.pid)
        let own = Set([target.windowId].compactMap(\.self))
        var others = shown.subtracting(own)
        if !others.isEmpty {
            let questions = system.questions(target.pid)
            others.subtract(questions)
            // With a question in front, the one window left is the one it holds up.
            if others.count == 1, !own.isDisjoint(with: questions) { others = [] }
        }
        if others.isEmpty { others = system.minimizedWindows(target.pid, shown) }
        let press = target.windowId == nil ? .noButton : system.pressClose(target)
        guard !Self.neverEnds(target.bundleId, pid: target.pid), !system.isKept(target.bundleId),
              others.isEmpty, !system.isBackground(target.pid)
        else { return press == .pressed }
        running[target.pid]?.cancel()
        running[target.pid] = Task { [weak self] in
            // Without a close button, ending the app is the only way to close its window.
            await self?.finish(target.pid, own: own.union(shown), asked: press == .noButton)
            if !Task.isCancelled { self?.running[target.pid] = nil }
        }
        return true
    }

    private enum Sight {
        case own, another, nothing
    }

    private func finish(_ pid: pid_t, own: Set<Int>, asked: Bool) async {
        let start = system.now()
        var asked = asked
        var sight: Sight?
        var since = start
        if asked { system.askToQuit(pid) }
        while system.isRunning(pid), system.now() - start < Self.patience {
            let now = system.now()
            // Until it is asked, a window that Galene still expects back counts. Only one on the screen gets it killed.
            let open = asked ? system.shownWindows(pid) : system.openWindows(pid)
            let seen: Sight = open.isEmpty ? .nothing : open.isDisjoint(with: own) ? .another : .own
            if seen != sight { (sight, since) = (seen, now) }
            if seen == .nothing {
                if !asked { system.askToQuit(pid) }
                asked = true
                if now - since >= Self.stuckTime { return system.force(pid) }
            } else if now - since >= Self.politeTime {
                if !asked, open.isSubset(of: own) {
                    system.askToQuit(pid)
                    asked = true
                    since = now
                } else if !asked, seen == .another, !open.isSubset(of: system.questions(pid)) {
                    return // It took the place of the closed one before anybody spoke of quitting: it is in use.
                } else {
                    return system.force(pid)
                }
            }
            guard (try? await system.sleep(Self.step)) != nil, !Task.isCancelled else { return }
        }
    }
}

extension WindowCloser.System {
    /// How long an app may take to answer; the window manager waits for the first answer.
    static let answerTime: Float = 0.25

    @MainActor
    static func live(_ controller: WMController) -> Self {
        .init(
            pressClose: { [weak controller] in controller?.pressCloseButton(of: $0) ?? .noAnswer },
            openWindows: { [weak controller] pid in
                let known = controller?.workspaceManager.entries(forPid: pid).map(\.windowId) ?? []
                return shownWindows(of: pid).union(known)
            },
            shownWindows: { shownWindows(of: $0) },
            askToQuit: { NSRunningApplication(processIdentifier: $0)?.terminate() },
            force: { NSRunningApplication(processIdentifier: $0)?.forceTerminate() },
            isRunning: { NSRunningApplication(processIdentifier: $0)?.isTerminated == false },
            now: { .seconds(ProcessInfo.processInfo.systemUptime) },
            sleep: { try await Task.sleep(for: $0) },
            minimizedWindows: minimizedWindows,
            questions: questions,
            isBackground: { NSRunningApplication(processIdentifier: $0).map { $0.activationPolicy != .regular } ?? false },
            isKept: { [weak controller] in controller?.settings.keepRunning.export().contains($0) ?? false }
        )
    }

    /// The app's own list also has helper windows nobody sees, so only one that says it is minimized counts.
    /// No answer adds nothing: a frozen app is judged by what is on the screen.
    private static func minimizedWindows(of pid: pid_t, besides shown: Set<Int>) -> Set<Int> {
        let windows = windows(of: pid).compactMap { try? AXWindowRef(element: $0) }
        return firstMinimized(of: windows.map { ($0.windowId, $0) }, besides: shown) {
            AXWindowService.isMinimized($0, messagingTimeout: answerTime) == true
        }
    }

    /// A sheet belongs to its window, and a modal dialog says that it is one.
    private static func questions(of pid: pid_t) -> Set<Int> {
        Set(windows(of: pid).flatMap { window in
            let sheets = (attribute(kAXChildrenAttribute, of: window) as? [AXUIElement] ?? []).filter {
                attribute(kAXRoleAttribute, of: $0) as? String == kAXSheetRole
            }
            return attribute(kAXModalAttribute, of: window) as? Bool == true ? sheets + [window] : sheets
        }.compactMap { try? AXWindowRef(element: $0).windowId })
    }

    private static func windows(of pid: pid_t) -> [AXUIElement] {
        attribute(kAXWindowsAttribute, of: AXUIElementCreateApplication(pid)) as? [AXUIElement] ?? []
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, answerTime)
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// One is enough to keep the app, and every question takes time.
    static func firstMinimized<Window>(
        of windows: [(id: Int, window: Window)], besides shown: Set<Int>, isMinimized: (Window) -> Bool
    ) -> Set<Int> {
        let found = windows.first { !shown.contains($0.id) && isMinimized($0.window) }
        return Set([found?.id].compactMap(\.self))
    }

    /// Everything the app shows, also questions and panels the window manager does not arrange.
    private static func shownWindows(of pid: pid_t) -> Set<Int> {
        let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(all.compactMap { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let level = window[kCGWindowLayer as String] as? Int, (0 ... 8).contains(level),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 40, frame.height > 40
            else { return nil }
            return window[kCGWindowNumber as String] as? Int
        })
    }
}

extension WMController {
    func pressCloseButton(of target: WindowCloser.Target) -> WindowCloser.Press {
        guard let windowId = target.windowId else { return .noButton }
        let token = WindowToken(pid: target.pid, windowId: windowId)
        let known = workspaceManager.handle(for: token).flatMap { workspaceManager.entry(for: $0)?.axRef?.element }
        guard let window = known ?? Self.focusedWindow(of: target.pid)?.element else { return .noAnswer }
        return MainThreadAXSpanTrace.measure(.closeButtonPress, pid: target.pid, windowId: windowId) {
            AXUIElementSetMessagingTimeout(window, WindowCloser.System.answerTime)
            defer { AXUIElementSetMessagingTimeout(window, 0) }
            var value: CFTypeRef?
            let found = AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &value)
            guard found != .cannotComplete else { return .noAnswer }
            guard found == .success, let button = AXUIElement.from(value) else { return .noButton }
            AXUIElementSetMessagingTimeout(button, WindowCloser.System.answerTime)
            switch performAXAction(button, kAXPressAction as CFString, noteKey: "performPressFailed") {
            case .success: return .pressed
            case .cannotComplete: return .noAnswer
            default: return .noButton
            }
        } succeeded: { $0 == .pressed }
    }

    static func focusedWindow(of pid: pid_t) -> AXWindowRef? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, WindowCloser.System.answerTime)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let element = AXUIElement.from(value)
        else { return nil }
        return try? AXWindowRef(element: element)
    }
}
