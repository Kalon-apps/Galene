// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import GaleneIPC

struct DisplayCoverFit {
    var avoidsNotchStrip = false
    var size: CGSize?
}

extension WMController {
    @discardableResult
    func toggleDisplayCover(of token: WindowToken) -> Bool {
        guard let entry = workspaceManager.entry(for: token), canCoverDisplay(entry) else { return false }
        displayCoverFits[token]?.size = nil
        StretchedWindows.insert(entry.windowId)
        switch entry.mode {
        case .floating:
            return toggleFloatingDisplayCover(of: entry)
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
        let fit = displayCoverFits[token] ?? DisplayCoverFit()
        let area = fit.avoidsNotchStrip ? monitor.visibleFrame : displayCoverArea(on: monitor)
        guard let size = fit.size else { return area }
        return FloatingFrameGeometry.centered(size, at: area.center, in: area)
    }

    func displayCoverMargins(for token: WindowToken, on monitor: Monitor) -> [DesiredParkingEdgeMask] {
        let area = displayCoverArea(on: monitor)
        let frame = displayCoverFrame(for: token, on: monitor)
        let margins: [(ParkingEdgeMaskKey.Side, CGRect)] = [
            (.top, CGRect(x: area.minX, y: frame.maxY, width: area.width, height: area.maxY - frame.maxY)),
            (.bottom, CGRect(x: area.minX, y: area.minY, width: area.width, height: frame.minY - area.minY)),
            (.left, CGRect(x: area.minX, y: frame.minY, width: frame.minX - area.minX, height: frame.height)),
            (.right, CGRect(x: frame.maxX, y: frame.minY, width: area.maxX - frame.maxX, height: frame.height))
        ]
        return margins.filter { $0.1.width >= 1 && $0.1.height >= 1 }.map { side, frame in
            DesiredParkingEdgeMask(key: ParkingEdgeMaskKey(monitorId: monitor.id, side: side), frame: frame)
        }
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
        var fit = displayCoverFits[entry.token] ?? DisplayCoverFit()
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
        placeDisplayCover(entry)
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

    private func toggleFloatingDisplayCover(of entry: WindowState, focuses: Bool = true) -> Bool {
        let covers = !workspaceManager.isFloatingDisplayCover(entry)
        if covers, !axManager.isAwaitingFrameWrite(entry.windowId) || entry.floatingState == nil,
           let live = liveFrame(for: entry)
        {
            workspaceManager.updateFloatingGeometry(frame: live, for: entry.token)
        }
        guard workspaceManager.setFloatingDisplayCover(covers, for: entry.token) else { return false }
        placeFloatingDisplayCover(entry)
        if focuses { focusWindow(entry.token) }
        surfaceReconciler.noteWorldChanged()
        publishManagedFullscreenChange()
        return true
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
