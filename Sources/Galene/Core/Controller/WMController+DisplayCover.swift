// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import GaleneIPC

struct DisplayCoverFit {
    let area: CGRect
    var avoidsNotchStrip = false
    var size: CGSize?
}

extension WMController {
    @discardableResult
    func toggleDisplayCover(of token: WindowToken, comingFrom place: CGRect? = nil) -> Bool {
        guard let entry = workspaceManager.entry(for: token), canCoverDisplay(entry) else { return false }
        displayCoverFits[token] = nil
        StretchedWindows.insert(entry.windowId)
        switch entry.mode {
        case .floating:
            return toggleFloatingDisplayCover(of: entry, comingFrom: place)
        case .tiling:
            switch workspaceManager.activeLayoutKind(for: entry.workspaceId) {
            case .dwindle:
                return dwindleLayoutHandler.toggleFullscreen(for: token, in: entry.workspaceId, coveringDisplay: true)
            case .niri:
                guard let handle = workspaceManager.handle(for: token) else { return false }
                return niriLayoutHandler.toggleFullscreen(on: .window(handle), coveringDisplay: true)
            }
        }
    }

    func canCoverDisplay(_ entry: WindowState) -> Bool {
        entry.axRef != nil && entry.layoutReason == .standard && !workspaceManager.isWindowSuppressedByMacOS(entry)
            && !workspaceManager.hasPendingNativeFullscreenTransition(for: entry.token)
            && workspaceManager.monitor(for: entry.workspaceId) != nil
    }

    func coversDisplay(_ entry: borrowing WindowState) -> Bool {
        switch entry.mode {
        case .floating:
            return workspaceManager.isFloatingDisplayCover(entry)
        case .tiling:
            switch workspaceManager.activeLayoutKind(for: entry.workspaceId) {
            case .dwindle: return dwindleEngine?.coversDisplay(entry.token, in: entry.workspaceId) == true
            case .niri: return niriEngine?.coversDisplay(entry.token, in: entry.workspaceId) == true
            }
        }
    }

    func displayCoverFrame(for token: WindowToken) -> CGRect? {
        guard let workspaceId = workspaceManager.workspace(for: token),
              let monitor = workspaceManager.monitor(for: workspaceId)
        else { return nil }
        return displayCoverFrame(for: token, on: monitor)
    }

    func displayCoverFrame(for token: WindowToken, on monitor: Monitor) -> CGRect {
        let fit = displayCoverFit(for: token, on: monitor)
        let area = fit.avoidsNotchStrip ? monitor.visibleFrame : displayCoverArea(on: monitor)
        guard let size = fit.size else { return area }
        return FloatingFrameGeometry.centered(size, at: area.center, in: area)
    }

    func displayCoverBackdrop(for token: WindowToken, on monitor: Monitor) -> DesiredDisplayCoverBackdrop? {
        let area = displayCoverArea(on: monitor)
        guard !displayCoverFrame(for: token, on: monitor)
            .approximatelyEqual(to: area, tolerance: FrameTolerance.frameWrite)
        else { return nil }
        return DesiredDisplayCoverBackdrop(monitorId: monitor.id, windowId: token.windowId, frame: area)
    }

    private func displayCoverFit(for token: WindowToken, on monitor: Monitor) -> DisplayCoverFit {
        let area = displayCoverArea(on: monitor)
        guard let fit = displayCoverFits[token], fit.area == area else { return DisplayCoverFit(area: area) }
        return fit
    }

    private func displayCoverArea(on monitor: Monitor) -> CGRect {
        var area = monitor.visibleFrame
        if settings.fullScreen.coversNotchStrip, menuBarHidesItself() {
            area.size.height = monitor.frame.maxY - area.minY
        }
        return area
    }

    func fitDisplayCover(after result: AXFrameApplyResult) {
        guard let observed = result.writeResult.observedFrame,
              result.writeResult.failureReason == nil || result.writeResult.failureReason == .verificationMismatch,
              let entry = workspaceManager.entry(forPid: result.pid, windowId: result.windowId), coversDisplay(entry),
              let monitor = workspaceManager.monitor(for: entry.workspaceId)
        else { return }
        let target = displayCoverFrame(for: entry.token, on: monitor)
        guard result.targetFrame.approximatelyEqual(to: target, tolerance: FrameTolerance.frameWrite),
              !observed.approximatelyEqual(to: target, tolerance: FrameTolerance.frameWrite)
        else { return }
        var fit = displayCoverFit(for: entry.token, on: monitor)
        if !fit.avoidsNotchStrip, target.maxY > monitor.visibleFrame.maxY {
            fit.avoidsNotchStrip = true
        } else if fit.size == nil, !observed.size.isWithinFrameTolerance(of: target.size) {
            fit.size = observed.size
        } else {
            return
        }
        displayCoverFits[entry.token] = fit
        placeDisplayCover(entry)
    }

    func refreshDisplayCover(of token: WindowToken) {
        guard let entry = workspaceManager.entry(for: token), coversDisplay(entry), canCoverDisplay(entry)
        else { return }
        displayCoverFits[token] = nil
        axManager.forceApplyNextFrame(for: entry.windowId)
        placeDisplayCover(entry)
    }

    func displayCoverWasDragged(_ entry: borrowing WindowState, to frame: CGRect) {
        guard !axManager.isAwaitingFrameWrite(entry.windowId),
              displayCoverFrame(for: entry.token)?.approximatelyEqual(
                  to: frame, tolerance: FrameTolerance.frameWrite
              ) == false
        else { return }
        let pressed = mouseEventHandler.pressedMouseButtonsProvider()
        guard pressed & MouseEventHandler.MouseButton.left.pressedMask == 0 else {
            draggedDisplayCover = entry.token
            return
        }
        refreshDisplayCover(of: entry.token)
    }

    func returnDraggedDisplayCover() {
        guard let token = draggedDisplayCover else { return }
        draggedDisplayCover = nil
        refreshDisplayCover(of: token)
    }

    func rekeyDisplayCover(from old: WindowToken, to new: WindowToken) {
        displayCoverFits[new] = displayCoverFits.removeValue(forKey: old)
        if StretchedWindows.contains(old.windowId) {
            StretchedWindows.remove(old.windowId)
            StretchedWindows.insert(new.windowId)
        }
        nativeFullScreenReturn.windowRekeyed(from: old, to: new)
    }

    private func placeDisplayCover(_ entry: WindowState) {
        if entry.mode == .floating {
            placeFloatingDisplayCover(entry)
        } else {
            workspaceManager.invalidateAllLayouts()
            layoutRefreshController.requestLayoutCommandRelayout(affectedWorkspaceIds: [entry.workspaceId])
        }
    }

    func endDisplayCover(behind token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) {
        guard let focused = workspaceManager.entry(for: token), focused.mode == .tiling else { return }
        if workspaceManager.activeLayoutKind(for: workspaceId) == .dwindle,
           let cover = dwindleEngine?.displayCover(in: workspaceId), cover != token
        {
            dwindleLayoutHandler.endDisplayCover(of: cover, in: workspaceId)
        }
        for entry in workspaceManager.floatingEntries(in: workspaceId)
            where workspaceManager.isFloatingDisplayCover(entry)
        {
            _ = toggleFloatingDisplayCover(of: entry, focuses: false)
        }
    }

    private func toggleFloatingDisplayCover(
        of entry: WindowState, comingFrom place: CGRect? = nil, focuses: Bool = true
    ) -> Bool {
        let covers = !workspaceManager.isFloatingDisplayCover(entry)
        if covers, let place = place ?? livePlace(of: entry) {
            workspaceManager.updateFloatingGeometry(frame: place, for: entry.token)
        }
        guard workspaceManager.setFloatingDisplayCover(covers, for: entry.token) else { return false }
        placeFloatingDisplayCover(entry)
        if focuses { focusWindow(entry.token) }
        surfaceReconciler.noteWorldChanged()
        publishManagedFullscreenChange()
        return true
    }

    private func livePlace(of entry: WindowState) -> CGRect? {
        guard !axManager.isAwaitingFrameWrite(entry.windowId) || entry.floatingState == nil else { return nil }
        return liveFrame(for: entry)
    }

    private func placeFloatingDisplayCover(_ entry: WindowState) {
        guard shouldApplyFloatingFrameImmediately(for: entry.workspaceId),
              !workspaceManager.isHiddenInCorner(entry.token),
              let monitor = workspaceManager.monitor(for: entry.workspaceId),
              let frame = workspaceManager.resolvedFloatingFrame(for: entry.token, preferredMonitor: monitor)
        else { return }
        applyFloatingWindowFrame(frame, to: entry)
    }
}
