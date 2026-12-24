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
        guard animates else { return }
        guard windowSession.isCovering else {
            opensOnceCovering = true
            return
        }
        animator?.startOpenAnimation(displayIds: windowSession.displayIds)
    }

    var style: OverviewAnimationStyle {
        guard motionPolicy.animationsEnabled else { return .none }
        let chosen = wmController?.settings.overview.animation ?? .zoom
        return chosen == .zoom && stills?.isAvailable == false ? .fade : chosen
    }

    var animates: Bool {
        style != .none
    }

    var waitsForStills: Bool {
        stills?.isAvailable == true && animates
    }

    func beginOpening() -> Bool {
        guard case .closed = state, wmController != nil else { return false }

        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingPostCloseHandoffValidity = nil

        prepareOpenState()
        windowSession.animationStyle = style
        windowSession.isCovering = !waitsForStills
        opensFromScreen = waitsForStills
        windowSession.createWindows(
            controller: self,
            monitors: wmController?.workspaceManager.monitors ?? [],
            palette: presentation.renderPalette
        )
        beginOwnedSession()

        if animates {
            state = .opening
        } else {
            state = .open
            animator?.settle(at: 1)
        }

        updateWindowDisplays()
        windowSession.showWindows()
        captureStills()
        return true
    }

    private func captureStills() {
        let missing = visiblePreviewRequests().map(\.handle).filter { !hasPreview(for: $0) }
        guard windowSession.animationStyle == .zoom else {
            stills?.capture(screen: missing, as: .overview) { [weak self] in self?.coverScreen() }
            return
        }
        let onScreen = projection.windowsOnScreen()
        stills?.capture(
            screen: onScreen, on: windowSession.displayIds, overview: missing.filter { !onScreen.contains($0) }
        ) { [weak self] in self?.coverScreen() }
    }

    private func coverScreen() {
        guard case .opening = state, !windowSession.isCovering else { return }
        animator?.pictureAppears()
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
        state = animates ? .opening : .open
        projection.settleAnchors(targetWindow: nil)
        updateWindowDisplays()
    }
}
