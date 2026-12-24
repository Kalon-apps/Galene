// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

@MainActor
final class OverviewClosing {
    let relay: OverviewInputRelay
    var placement: Task<Void, Never>?
    var reveal: Task<Void, Never>?

    init(relay: OverviewInputRelay) {
        self.relay = relay
    }

    func cancel() {
        placement?.cancel()
        reveal?.cancel()
        relay.finish()
    }
}

extension OverviewController {
    static let longestPlacement: Duration = .milliseconds(250)
    static let placementCheck: Duration = .milliseconds(8)

    func dismiss(
        reason: OverviewDismissReason = .cancel,
        targetWindow: WindowHandle? = nil,
        animated: Bool
    ) {
        switch state {
        case .closed:
            return
        case .closing:
            if reason == .externalDeactivation {
                focusSession.pendingDismissReason = .externalDeactivation
                focusSession.pendingFocusTargetWindow = nil
                focusSession.pendingPostCloseHandoffValidity = nil
            }
            return
        case .opening,
             .open:
            break
        }

        guard windowSession.isCovering else {
            focusSession.pendingDismissReason = reason == .selection ? .cancel : reason
            completeCloseTransition(targetWindow: nil)
            return
        }

        if hasActiveDragSession {
            drag.cancelDrag()
        }

        mutationSession.releaseViewportPreservation()
        commitOverviewPans()
        let resolvedTargetWindow = reason == .selection ? targetWindow : nil
        if let resolvedTargetWindow {
            prepareActivation(resolvedTargetWindow)
        }
        focusSession.pendingDismissReason = reason
        focusSession.pendingFocusTargetWindow = resolvedTargetWindow
        focusSession.pendingPostCloseHandoffValidity = focusSession.currentPostCloseHandoffValidity()

        projection.settleAnchors(targetWindow: resolvedTargetWindow)
        state = .closing(targetWindow: resolvedTargetWindow)
        updateWindowDisplays()

        guard animated, animates else {
            completeCloseTransition(targetWindow: resolvedTargetWindow)
            return
        }
        windowSession.holdsCover = windowSession.animationStyle == .zoom && !areWindowsReady
        if stills != nil, windowSession.animationStyle == .zoom {
            stills?.capture(screen: projection.windowsOnScreen(), on: windowSession.displayIds)
        }
        animator?.startCloseAnimation(targetWindow: resolvedTargetWindow, displayIds: windowSession.displayIds)
        guard case .closing = state else { return }
        CATransaction.flush()
        handOver(to: resolvedTargetWindow)
    }

    func closingAnimationEnded(targetWindow: WindowHandle?) {
        guard windowSession.holdsCover, let closing else {
            completeCloseTransition(targetWindow: targetWindow)
            return
        }
        closing.reveal = Task { [weak self, environment] in
            await closing.placement?.value
            guard !Task.isCancelled else { return }
            self?.windowSession.revealScreen()
            await environment.wait(.seconds(OverviewNativeTransition.closeRevealDuration))
            guard !Task.isCancelled else { return }
            self?.completeCloseTransition(targetWindow: targetWindow)
        }
    }

    func takeInputBack() {
        guard let closing else { return }
        expectsLateResignation = !closing.relay.hasSeenResignation
        focusSession.previousFrontmostApplicationPID = closing.relay.destination
            ?? focusSession.previousFrontmostApplicationPID
        closing.cancel()
        self.closing = nil
        inputSession.relay = nil
        focusSession.takeBack()
        windowSession.holdsCover = false
        windowSession.setInputPassesThrough(false)
        windowSession.setTakesClicks(true)
    }

    private var areWindowsReady: Bool {
        areWindowsInPlace?(projection.anchoredWorkspaceIds) ?? true
    }

    private func handOver(to targetWindow: WindowHandle?) {
        let relay = OverviewInputRelay(
            destination: focusSession.handoffApplicationPID(targetWindow: targetWindow),
            environment: environment, pressedKeys: inputSession.pressedKeys
        )
        relay.letClicksThrough = { [weak windowSession] in windowSession?.setTakesClicks(false) }
        let closing = OverviewClosing(relay: relay)
        self.closing = closing
        inputSession.releaseKeyboard()
        inputSession.relay = relay
        windowSession.setInputPassesThrough(true)
        let startedByClick = windowSession.isHandlingClick
        if areWindowsReady {
            relay.windowsAreInPlace(startedByClick: startedByClick)
        } else {
            closing.placement = Task { [weak self, environment] in
                var waited: Duration = .zero
                while !Task.isCancelled, waited < Self.longestPlacement, self?.areWindowsReady == false {
                    await environment.wait(Self.placementCheck)
                    waited += Self.placementCheck
                }
                if !Task.isCancelled { relay.windowsAreInPlace(startedByClick: startedByClick) }
            }
        }
        focusSession.handOver(targetWindow: targetWindow)
    }

    func completeCloseTransition(targetWindow: WindowHandle?) {
        guard state.isOpen else { return }
        closing?.relay.finish()
        let rememberedZoom = Double(projection.scale)
        focusSession.completeCloseTransition(targetWindow: targetWindow) {
            animator?.settle(at: 0)
            state = .closed
            if let settings = wmController?.settings.overview,
               abs(settings.zoom - rememberedZoom) > Double(OverviewViewportProjection.zoomEpsilon)
            {
                settings.zoom = rememberedZoom
            }
            cleanup()
            endOwnedSession()
            updateWindowDisplays()
        }
        wmController?.layoutRefreshController.collectUnusedWorkspacesIfIdle()
    }
}
