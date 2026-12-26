// SPDX-License-Identifier: GPL-2.0-only

import AppKit

/// When the front window goes away, macOS picks another app by itself, often one on another workspace.
/// Nobody asked for that workspace, so it is not followed: the nearest window that is left gets the
/// keyboard, or nothing does and the empty workspace stays. An app the user chose is always followed.
struct WindowDepartures {
    struct Departure {
        let token: WindowToken
        let workspaceId: WorkspaceDescriptor.ID
        let time: TimeInterval
        /// The app may need seconds to quit after its last window, and only then macOS picks another one.
        var appEnded: TimeInterval?
    }

    /// macOS chooses its next app well within this time.
    static let window: TimeInterval = 0.6

    var latest: Departure?
    var now: @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Only presses count: letting go of the Command key after Cmd+Q is no new wish.
    var secondsSinceUserInput: @MainActor () -> TimeInterval = {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? .infinity
    }

    /// macOS sometimes activates the next app before it tells that the window is gone.
    /// No answer from macOS is no proof, so it counts as "still there".
    var isWindowGone: @MainActor (WindowToken) -> Bool = {
        isGone($0, in: { SkyLight.shared.queryWindowInfo(windowIds: $0) })
    }

    /// A minimized window is still known to macOS, and may say so before the notice of it arrives.
    var isWindowMinimized: @MainActor (AXWindowRef) -> Bool = {
        AXWindowService.isMinimized($0, messagingTimeout: 0.25) == true
    }

    static func isGone(_ token: WindowToken, in query: (Set<UInt32>) -> [UInt32: WindowServerInfo]?) -> Bool {
        guard let id = UInt32(exactly: token.windowId), let known = query([id]) else { return false }
        return known[id] == nil
    }
}

extension AXEventHandler {
    func noteDeparture(of token: WindowToken, from workspaceId: WorkspaceDescriptor.ID) {
        guard departures.latest?.token != token, let controller,
              isWorkspaceActive(workspaceId),
              controller.workspaceManager.focusSessionSnapshot.lastFocusedByWorkspace[workspaceId] == token
        else { return }
        departures.latest = .init(token: token, workspaceId: workspaceId, time: departures.now())
    }

    /// The first end of the app counts; macOS may tell it twice.
    func noteAppEnded(pid: pid_t) {
        guard var latest = departures.latest, latest.token.pid == pid, latest.appEnded == nil else { return }
        latest.appEnded = departures.now()
        departures.latest = latest
    }

    /// True when the switch to `entry` was not the user's idea and has been answered by staying.
    func staysInsteadOfFollowing(_ entry: WindowState, source: ActivationEventSource) -> Bool {
        guard let controller, source != .workspaceDidUnhideApplication,
              controller.intentLedger.activeManagedRequest == nil,
              case .external = controller.intentLedger.classifyFocusObservation(token: entry.token),
              !hasRecentMouseFocusIntent(forPID: entry.pid),
              let departure = departureLeavingTheUserBehind(controller),
              departure.token != entry.token
        else { return false }
        rest(on: departure.workspaceId, without: departure.token, controller: controller)
        return true
    }

    private func departureLeavingTheUserBehind(_ controller: WMController) -> WindowDepartures.Departure? {
        if let latest = departures.latest, isWorkspaceActive(latest.workspaceId) {
            let age = departures.now() - latest.time
            let isUntouched = departures.secondsSinceUserInput() > age
            if age <= WindowDepartures.window { return isUntouched ? latest : nil }
            if isUntouched, endLeavesNothing(after: latest, controller: controller) { return latest }
        }
        guard let workspaceId = controller.activeWorkspace()?.id,
              let token = controller.workspaceManager.focusSessionSnapshot.lastFocusedByWorkspace[workspaceId],
              !controller.workspaceManager.isAppHidden(token),
              departures.isWindowGone(token) || isMinimizing(token, controller: controller)
        else { return nil }
        noteDeparture(of: token, from: workspaceId)
        return departures.latest
    }

    /// Minimized, and the notice of it is still on its way. Once it has arrived, the departure is noted.
    private func isMinimizing(_ token: WindowToken, controller: WMController) -> Bool {
        guard let entry = controller.workspaceManager.entry(for: token), !entry.observedState.isMinimized,
              let window = entry.axRef
        else { return false }
        return departures.isWindowMinimized(window)
    }

    /// The app of the last window has just ended, and the user is still on the workspace it left empty.
    private func endLeavesNothing(after departure: WindowDepartures.Departure, controller: WMController) -> Bool {
        // macOS may activate the next app before it tells that this one has ended.
        if departure.appEnded == nil, applicationIsTerminatedProvider(departure.token.pid) {
            noteAppEnded(pid: departure.token.pid)
        }
        guard let ended = departures.latest?.appEnded else { return false }
        return departures.now() - ended <= WindowDepartures.window
            && controller.activeWorkspace()?.id == departure.workspaceId
            && windowLeft(on: departure.workspaceId, without: departure.token, controller: controller) == nil
    }

    private func windowLeft(
        on workspaceId: WorkspaceDescriptor.ID, without departed: WindowToken, controller: WMController
    ) -> WindowToken? {
        let manager = controller.workspaceManager
        let left = manager.focusSessionSnapshot.windowFocusHistory + manager.entries(in: workspaceId).map(\.token)
        return left.first { token in
            guard token != departed, let mode = manager.windowMode(for: token) else { return false }
            return manager.eligibleFocusCandidate(token, in: workspaceId, mode: mode) != nil
        }
    }

    private func rest(on workspaceId: WorkspaceDescriptor.ID, without departed: WindowToken, controller: WMController) {
        let next = windowLeft(on: workspaceId, without: departed, controller: controller)
        invalidateActivationObservations()
        if let next {
            controller.focusWindow(next)
        } else {
            restOnEmptyWorkspace(workspaceId, controller: controller)
        }
    }

    /// Galene itself becomes the front app, which has no window to show.
    func restOnEmptyWorkspace(_ workspaceId: WorkspaceDescriptor.ID, controller: WMController) {
        invalidateActivationObservations()
        _ = controller.resolveAndSetWorkspaceFocusToken(for: workspaceId)
        let intent = controller.intentLedger.registerActivateApp(pid: getpid())
        controller.deadlineWheel.schedule(intentId: intent.id, after: IntentLedger.activationSettleDeadline)
        controller.workspaceNavigationHandler.clearManagedFocusAfterEmptyWorkspaceSwitch()
    }
}
