// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import QuartzCore

@MainActor
final class OverviewFocusSession {
    private weak var wmController: WMController?
    private weak var overview: OverviewController?
    private let environment: OverviewEnvironment
    private let projection: OverviewViewportProjection
    private let overviewSnapshot: OverviewSnapshot
    private var state: OverviewState {
        overview?.state ?? .closed
    }

    private enum PostCloseHandoff {
        case activateApplication(pid_t)
        case focusWindow(WindowHandle)
    }

    struct PostCloseHandoffValidity: Equatable {
        let intentIssuanceWatermark: IntentID
        let selectedManagedToken: WindowToken?
        let nativeFocusOwner: NativeFocusOwner
        let pendingFocusedToken: WindowToken?
    }

    var previousFrontmostApplicationPID: pid_t?
    var pendingDismissReason: OverviewController.OverviewDismissReason = .cancel
    var pendingFocusTargetWindow: WindowHandle?
    var pendingPostCloseHandoffValidity: PostCloseHandoffValidity?
    private var postCloseHandoffGeneration: UInt64 = 0
    private var selectionAtHandover: WindowToken?
    var chosenWorkspaceId: WorkspaceDescriptor.ID?

    init(
        wmController: WMController,
        environment: OverviewEnvironment,
        projection: OverviewViewportProjection,
        snapshot: OverviewSnapshot
    ) {
        self.wmController = wmController
        self.environment = environment
        self.projection = projection
        overviewSnapshot = snapshot
    }

    func connect(overview: OverviewController) {
        self.overview = overview
    }

    private var hasHandedOver = false

    func completeCloseTransition(targetWindow: WindowHandle?, close: () -> Void) {
        let isRepeated = hasHandedOver
        hasHandedOver = false
        let handoff = isRepeated
            ? handoffIfNobodyHasTheKeyboard(targetWindow: targetWindow)
            : resolveHandoff(targetWindow: targetWindow)
        let validity = (isRepeated ? nil : pendingPostCloseHandoffValidity) ?? currentPostCloseHandoffValidity()
        let generation = isRepeated && handoff == nil
            ? postCloseHandoffGeneration
            : advancePostCloseHandoffGeneration()

        close()

        if let handoff, let validity {
            schedulePostCloseHandoff(handoff, validity: validity, generation: generation)
        }
    }

    private func handoffIfNobodyHasTheKeyboard(targetWindow: WindowHandle?) -> PostCloseHandoff? {
        guard environment.frontmostApplicationPID() == environment.currentProcessID(),
              let workspaceManager = wmController?.workspaceManager
        else { return nil }
        let selected = workspaceManager.selectedManagedToken
        if pendingDismissReason == .workspaceActivation {
            guard let selected, let chosenWorkspaceId,
                  workspaceManager.workspace(for: selected) == chosenWorkspaceId,
                  workspaceManager.visibleWorkspaceIds().contains(chosenWorkspaceId)
            else { return nil }
            return workspaceManager.handle(for: selected).map(PostCloseHandoff.focusWindow)
        }
        guard selected == selectionAtHandover || selected == targetWindow?.id else { return nil }
        return resolveHandoff(targetWindow: targetWindow)
    }

    func handOver(targetWindow: WindowHandle?) {
        hasHandedOver = true
        selectionAtHandover = wmController?.workspaceManager.selectedManagedToken
        let generation = advancePostCloseHandoffGeneration()
        guard let handoff = resolveHandoff(targetWindow: targetWindow),
              let validity = pendingPostCloseHandoffValidity ?? currentPostCloseHandoffValidity()
        else { return }
        schedulePostCloseHandoff(handoff, validity: validity, generation: generation)
    }

    func takeBack() {
        hasHandedOver = false
        advancePostCloseHandoffGeneration()
    }

    func handoffApplicationPID(targetWindow: WindowHandle?) -> pid_t? {
        switch resolveHandoff(targetWindow: targetWindow) {
        case let .activateApplication(pid): pid
        case let .focusWindow(handle): handle.pid
        case nil: nil
        }
    }

    private func resolveHandoff(targetWindow: WindowHandle?) -> PostCloseHandoff? {
        let dismissReason = pendingDismissReason
        let requestedTargetWindow = pendingFocusTargetWindow ?? targetWindow
        let resolvedTargetWindow = requestedTargetWindow.flatMap { handle in
            wmController?.workspaceManager.handle(for: handle.id) === handle ? handle : nil
        }
        if dismissReason.shouldRestorePreviousApplication
            || dismissReason == .selection && resolvedTargetWindow == nil,
           let previousFrontmostApplicationPID
        {
            return .activateApplication(previousFrontmostApplicationPID)
        } else if dismissReason == .selection,
                  let resolvedTargetWindow
        {
            return .focusWindow(resolvedTargetWindow)
        }
        return nil
    }

    @discardableResult
    func advancePostCloseHandoffGeneration() -> UInt64 {
        postCloseHandoffGeneration &+= 1
        return postCloseHandoffGeneration
    }

    func currentPostCloseHandoffValidity() -> PostCloseHandoffValidity? {
        guard let wmController else { return nil }
        return PostCloseHandoffValidity(
            intentIssuanceWatermark: wmController.intentLedger.issuanceWatermark(),
            selectedManagedToken: wmController.workspaceManager.selectedManagedToken,
            nativeFocusOwner: wmController.workspaceManager.nativeFocusOwner,
            pendingFocusedToken: wmController.workspaceManager.pendingFocusedToken
        )
    }

    private func schedulePostCloseHandoff(
        _ handoff: PostCloseHandoff,
        validity: PostCloseHandoffValidity,
        generation: UInt64
    ) {
        guard let wmController else { return }
        environment.schedulePostCloseHandoff { [weak self, weak wmController] in
            guard let self,
                  let overview = self.overview,
                  let wmController,
                  self.postCloseHandoffGeneration == generation,
                  !self.state.takesInput,
                  self.currentPostCloseHandoffValidity() == validity
            else {
                return
            }

            switch handoff {
            case let .activateApplication(pid):
                self.environment.activateApplication(pid)
            case let .focusWindow(handle):
                guard wmController.workspaceManager.handle(for: handle.id) === handle else { return }
                overview.focusTargetWindow(handle)
            }
        }
    }

    func capturePreviousFrontmostApplication() {
        guard let frontmostPID = environment.frontmostApplicationPID(),
              frontmostPID != environment.currentProcessID()
        else {
            previousFrontmostApplicationPID = nil
            return
        }

        previousFrontmostApplicationPID = frontmostPID
    }
}
