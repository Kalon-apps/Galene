// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import GaleneIPC

extension WMController {
    func cleanupUIOnStop() {
        niriEdgePictures.reset()
        windowSwitcherControllerStorage?.dismiss()
    }

    var hasWindowOrLayoutEventSubscribers: Bool {
        ipcApplicationBridge?.hasSubscribers(for: .windowsChanged) == true
            || ipcApplicationBridge?.hasSubscribers(for: .layoutChanged) == true
    }

    var hasNiriColumnSummaryConsumers: Bool {
        hasWindowOrLayoutEventSubscribers || scriptLayoutObserver != nil
    }

    var hasWorkspaceBarDataConsumers: Bool {
        ipcApplicationBridge?.hasSubscribers(for: .workspaceBar) == true || hasWindowOrLayoutEventSubscribers
    }

    func requestWorkspaceBarRefresh() {
        surfaceReconciler.noteWorldChanged()
    }

    func workspaceBarProjection(for monitor: Monitor) -> WorkspaceBarProjection {
        WorkspaceBarDataSource(
            workspaceManager: workspaceManager,
            appInfoCache: appInfoCache,
            settings: settings
        ).projection(for: monitor)
    }

    func publishWorkspaceDataChanges(from previous: DesiredSurfaceScene, to desired: DesiredSurfaceScene) {
        publishWorkspaceDataChanges(Self.workspaceDataChannels(from: previous, to: desired))
    }

    func publishWorkspaceBarDataChanges(
        from previous: borrowing [WorkspaceBarProjection], to desired: borrowing [WorkspaceBarProjection]
    ) {
        publishWorkspaceDataChanges(desired != previous ? Self.workspaceBarDataChannels : [])
    }

    private static let workspaceBarDataChannels: [IPCSubscriptionChannel] = [
        .workspaceBar, .windowsChanged, .layoutChanged
    ]

    func publishManagedFullscreenChange() {
        guard let ipcApplicationBridge, ipcApplicationBridge.hasSubscribers(for: .windowsChanged) else { return }
        Task {
            await ipcApplicationBridge.publishEvent(.windowsChanged)
        }
    }

    private func publishWorkspaceDataChanges(_ channels: consuming [IPCSubscriptionChannel]) {
        guard !channels.isEmpty, let ipcApplicationBridge else { return }
        Task { [channels = consume channels] in
            for channel in channels {
                await ipcApplicationBridge.publishEvent(channel)
            }
        }
    }

    static func workspaceDataChannels(
        from previous: DesiredSurfaceScene,
        to desired: DesiredSurfaceScene
    ) -> [IPCSubscriptionChannel] {
        let channels = barAndColumnChannels(from: previous, to: desired)
        guard desired.displayCovers != previous.displayCovers, !channels.contains(.windowsChanged) else {
            return channels
        }
        return channels + [.windowsChanged]
    }

    private static func barAndColumnChannels(
        from previous: DesiredSurfaceScene,
        to desired: DesiredSurfaceScene
    ) -> [IPCSubscriptionChannel] {
        if desired.bars != previous.bars {
            return workspaceBarDataChannels
        }
        let hasPreviousColumns = !previous.niriColumnsAreScriptOnly && !previous.niriColumns.isEmpty
        let hasDesiredColumns = !desired.niriColumnsAreScriptOnly && !desired.niriColumns.isEmpty
        guard hasPreviousColumns || hasDesiredColumns else { return [] }
        if previous.niriColumnsAreScriptOnly {
            return niriColumnDataChannels(from: [:], to: desired.niriColumns)
        }
        if desired.niriColumnsAreScriptOnly {
            return niriColumnDataChannels(from: previous.niriColumns, to: [:])
        }
        return niriColumnDataChannels(from: previous.niriColumns, to: desired.niriColumns)
    }

    private static func niriColumnDataChannels(
        from previousColumns: borrowing [WorkspaceDescriptor.ID: NiriColumnSummary],
        to desiredColumns: borrowing [WorkspaceDescriptor.ID: NiriColumnSummary]
    ) -> [IPCSubscriptionChannel] {
        guard desiredColumns != previousColumns else { return [] }
        var channels: [IPCSubscriptionChannel] = []
        if desiredColumns.mapValues(\.columnIndexByToken) != previousColumns.mapValues(\.columnIndexByToken) {
            channels.append(.windowsChanged)
        }
        if desiredColumns.mapValues(\.viewport) != previousColumns.mapValues(\.viewport)
            || desiredColumns.mapValues(\.displayModes) != previousColumns.mapValues(\.displayModes)
        {
            channels.append(.layoutChanged)
        }
        return channels
    }
}
