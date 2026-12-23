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

    static func isGone(_ token: WindowToken, in query: (Set<UInt32>) -> [UInt32: WindowServerInfo]?) -> Bool {
        guard let id = UInt32(exactly: token.windowId), let known = query([id]) else { return false }
        return known[id] == nil
    }
}

extension AXEventHandler {
    func noteDeparture(of token: WindowToken, from workspaceId: WorkspaceDescriptor.ID) {
        controller?.layoutRefreshController.openingStage.windowClosed(in: workspaceId)
        guard departures.latest?.token != token, let controller,
              isWorkspaceActive(workspaceId),
              controller.workspaceManager.focusSessionSnapshot.lastFocusedByWorkspace[workspaceId] == token
        else { return }
        departures.latest = .init(token: token, workspaceId: workspaceId, time: departures.now())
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
            if age <= WindowDepartures.window { return departures.secondsSinceUserInput() > age ? latest : nil }
        }
        guard let workspaceId = controller.activeWorkspace()?.id,
              let token = controller.workspaceManager.focusSessionSnapshot.lastFocusedByWorkspace[workspaceId],
              !controller.workspaceManager.isAppHidden(token),
              departures.isWindowGone(token)
        else { return nil }
        noteDeparture(of: token, from: workspaceId)
        return departures.latest
    }

    private func rest(on workspaceId: WorkspaceDescriptor.ID, without departed: WindowToken, controller: WMController) {
        let manager = controller.workspaceManager
        let left = manager.focusSessionSnapshot.windowFocusHistory + manager.entries(in: workspaceId).map(\.token)
        let next = left.first { token in
            guard token != departed, let mode = manager.windowMode(for: token) else { return false }
            return manager.eligibleFocusCandidate(token, in: workspaceId, mode: mode) != nil
        }
        invalidateActivationObservations()
        if let next {
            controller.focusWindow(next)
        } else {
            restOnEmptyWorkspace(workspaceId, controller: controller)
        }
    }

    /// OmniWM itself becomes the front app, which has no window to show.
    func restOnEmptyWorkspace(_ workspaceId: WorkspaceDescriptor.ID, controller: WMController) {
        invalidateActivationObservations()
        _ = controller.resolveAndSetWorkspaceFocusToken(for: workspaceId)
        let intent = controller.intentLedger.registerActivateApp(pid: getpid())
        controller.deadlineWheel.schedule(intentId: intent.id, after: IntentLedger.activationSettleDeadline)
        controller.workspaceNavigationHandler.clearManagedFocusAfterEmptyWorkspaceSwitch()
    }
}
