// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import QuartzCore

extension OverviewController {
    func open() {
        guard beginOpening() else { return }
        activateForInteraction()
        startOpening()
    }

    func startOpening() {
        guard motionPolicy.animationsEnabled else { return }
        guard windowSession.isCovering else {
            opensOnceCovering = true
            return
        }
        animator?.startOpenAnimation(displayIds: windowSession.displayIds)
    }

    var zoomsWithStills: Bool {
        stills != nil && windowSession.animationStyle == .zoom
    }

    func beginOpening() -> Bool {
        guard case .closed = state, wmController != nil else { return false }

        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingPostCloseHandoffValidity = nil

        prepareOpenState()
        windowSession.animationStyle = stills?.isAvailable == false ? .fade : .zoom
        windowSession.isCovering = !(motionPolicy.animationsEnabled && zoomsWithStills)
        windowSession.createWindows(
            controller: self,
            monitors: wmController?.workspaceManager.monitors ?? [],
            palette: presentation.renderPalette
        )
        beginOwnedSession()

        if motionPolicy.animationsEnabled {
            state = .opening
        } else {
            state = .open
            animator?.settle(at: 1)
        }

        updateWindowDisplays()
        windowSession.showWindows()
        if !windowSession.isCovering { captureScreen() }
        return true
    }

    private func captureScreen() {
        let onScreen = projection.windowsOnScreen()
        let neighbours = visiblePreviewRequests().map(\.handle).filter {
            !onScreen.contains($0) && !hasPreview(for: $0)
        }
        stills?.capture(screen: onScreen, on: windowSession.displayIds, overview: neighbours) { [weak self] in
            self?.coverScreen()
        }
    }

    private func coverScreen() {
        guard case .opening = state, !windowSession.isCovering else { return }
        windowSession.coverScreen()
        CATransaction.flush()
        guard opensOnceCovering else { return }
        opensOnceCovering = false
        startOpening()
    }

    func resumeOpening() {
        takeInputBack()
        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingDismissReason = .cancel
        focusSession.pendingFocusTargetWindow = nil
        focusSession.pendingPostCloseHandoffValidity = nil
        state = motionPolicy.animationsEnabled ? .opening : .open
        projection.settleAnchors(targetWindow: nil)
        updateWindowDisplays()
    }
}
