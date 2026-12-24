// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension WorkspaceManager {
    func displayCovers() -> [Monitor.ID: WindowToken] {
        var covers: [Monitor.ID: WindowToken] = [:]
        for (monitorId, workspaceId) in visibleWorkspaceMap() {
            covers[monitorId] = displayCover(inFrontOf: workspaceId)
        }
        return covers
    }

    func isBehindDisplayCover(_ token: WindowToken) -> Bool {
        guard let entry = entry(for: token), entry.mode == .tiling,
              let cover = displayCover(inFrontOf: entry.workspaceId)
        else { return false }
        return cover != token
    }

    private func displayCover(inFrontOf workspaceId: WorkspaceDescriptor.ID) -> WindowToken? {
        for entry in floatingEntries(in: workspaceId)
            where isFloatingDisplayCover(entry) && isShown(entry)
        {
            return entry.token
        }
        guard let token = tiledDisplayCover(inFrontOf: workspaceId), let entry = entry(for: token), isShown(entry)
        else { return nil }
        return token
    }

    private func tiledDisplayCover(inFrontOf workspaceId: WorkspaceDescriptor.ID) -> WindowToken? {
        switch activeLayoutKind(for: workspaceId) {
        case .dwindle:
            return dwindleEngine?.displayCover(in: workspaceId)
        case .niri:
            guard let engine = niriEngine else { return nil }
            let columns = engine.projectedColumns(in: workspaceId)
            guard !columns.isEmpty else { return nil }
            let index = engine.projectedActiveColumnIndex(
                state: niriViewportState(for: workspaceId), columns: columns, in: workspaceId
            )
            guard let window = engine.projectedActiveWindow(in: columns[index]), window.coversDisplay else { return nil }
            return window.token
        }
    }

    private func isShown(_ entry: borrowing WindowState) -> Bool {
        guard entry.layoutReason == .standard, !isWindowSuppressedByMacOS(entry) else { return false }
        guard entry.hiddenState == nil else { return false }
        return !isAppHidden(pid: entry.pid)
    }
}
