// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

@MainActor
struct WorkspaceBarDataSource {
    let workspaceManager: WorkspaceManager
    let appInfoCache: AppInfoCache
    let settings: SettingsStore

    func projection(for monitor: Monitor) -> WorkspaceBarProjection {
        WorkspaceBarProjection(
            monitorId: monitor.id,
            items: workspaceItems(on: monitor),
            scratchpads: scratchpadItems()
        )
    }

    private func workspaceItems(on monitor: Monitor) -> [WorkspaceBarItem] {
        let activeWorkspaceId = workspaceManager.activeWorkspace(on: monitor.id)?.id
        let windowWithKeyboard = workspaceManager.nativeManagedFocusToken
        return workspaceManager.workspaces(on: monitor.id).map { workspace in
            let allWindows = workspaceManager.windowQueries.windows(in: workspace.id)
            let windowModes = Dictionary(uniqueKeysWithValues: allWindows.map { ($0.token, $0.mode) })
            return WorkspaceBarItem(
                id: workspace.id,
                name: settings.workspaces.displayName(for: workspace.name),
                rawName: workspace.name,
                isFocused: workspace.id == activeWorkspaceId,
                windows: windowItems(in: workspace.id),
                allWindowModes: windowModes,
                windowWithKeyboard: windowWithKeyboard.flatMap { windowModes[$0] == nil ? nil : $0 }
            )
        }
    }

    private func windowItems(in workspaceId: WorkspaceDescriptor.ID) -> [WorkspaceBarWindowItem] {
        let entries = workspaceManager.tiledEntries(in: workspaceId).filter { !isExcluded($0) }
        guard !entries.isEmpty else { return [] }
        let topology = workspaceManager.layoutTopology(for: workspaceId)
        let ordered = WorkspaceEntryOrdering.orderedIndices(entries.indices, in: entries, topology: topology)
            .map { entries[$0] }
        return items(hiddenAppsLast(ordered), keepsLayoutOrder: topology.hasColumns)
    }

    private func isExcluded(_ entry: WindowState) -> Bool {
        settings.workspaceBar.excludes(bundleId(for: entry))
    }

    private func hiddenAppsLast(_ entries: [WindowState]) -> [WindowState] {
        let hidden = workspaceManager.hiddenAppPIDs
        guard !hidden.isEmpty else { return entries }
        return entries.filter { !hidden.contains($0.pid) } + entries.filter { hidden.contains($0.pid) }
    }

    private func scratchpadItems() -> [WorkspaceBarScratchpadItem] {
        workspaceManager.occupiedScratchpadIndices().compactMap { index in
            let entries = workspaceManager.scratchpadMembers(in: index).compactMap(workspaceManager.entry(for:))
                .filter { !isExcluded($0) }
            let windows = items(entries, keepsLayoutOrder: false)
            guard !windows.isEmpty else { return nil }
            return WorkspaceBarScratchpadItem(
                index: index.rawValue,
                label: settings.scratchpadLabel(for: index.rawValue),
                windows: windows,
                isVisible: workspaceManager.revealedScratchpadIndex() == index && entries.contains {
                    workspaceManager.hiddenState(for: $0.token) == nil
                        && !workspaceManager.isAppHidden(pid: $0.pid)
                }
            )
        }
    }
}

extension WorkspaceBarDataSource {
    private struct PillSource: WorkspaceBarPillSource {
        let data: WorkspaceBarDataSource
        let entries: [WindowState]
        let focusedToken: WindowToken?
        let hiddenAppPIDs: Set<pid_t>

        func key(of member: Int) -> WorkspaceBarAppKey {
            let entry = entries[member]
            return data.bundleId(for: entry).flatMap { WorkspaceBarAppKey.bundle($0) } ?? .process(entry.pid)
        }

        func isSameApp(_ member: Int, as first: Int) -> Bool {
            data.isSameApp(entries[member], as: entries[first])
        }

        func isHidden(_ member: Int) -> Bool {
            hiddenAppPIDs.contains(entries[member].pid)
        }

        func isFocused(_ member: Int) -> Bool {
            entries[member].token == focusedToken
        }
    }

    private func items(_ entries: [WindowState], keepsLayoutOrder: Bool) -> [WorkspaceBarWindowItem] {
        let source = PillSource(
            data: self,
            entries: entries,
            focusedToken: workspaceManager.selectedManagedToken,
            hiddenAppPIDs: workspaceManager.hiddenAppPIDs
        )
        var grouping = WorkspaceBarPillGrouping()
        grouping.group(count: entries.count, source: source)
        let items = grouping.pills.map { pill in
            (position: pill.position, item: item(grouping.members(of: pill), source: source))
        }
        guard !keepsLayoutOrder else { return items.map(\.item) }
        return items.sorted {
            WorkspaceBarPill.sortsBefore(
                .init(hidden: $0.item.isAppHidden, position: $0.position), named: $0.item.appName,
                .init(hidden: $1.item.isAppHidden, position: $1.position), named: $1.item.appName
            )
        }.map(\.item)
    }

    private func item(_ members: ArraySlice<Int>, source: PillSource) -> WorkspaceBarWindowItem {
        let entries = members.map { source.entries[$0] }
        let first = entries[0]
        let named = entries.first { appInfoCache.info(for: $0.pid) != nil } ?? first
        let appName = appInfoCache.info(for: named.pid)?.name ?? "Unknown"
        return WorkspaceBarWindowItem(
            id: first.token,
            appName: appName,
            bundleId: bundleId(for: first),
            isFocused: entries.contains { $0.token == source.focusedToken },
            allWindows: entries.map { entry in
                WorkspaceBarWindowInfo(
                    id: entry.token,
                    title: windowTitle(for: entry) ?? appName,
                    isFocused: entry.token == source.focusedToken,
                    isAppHidden: source.hiddenAppPIDs.contains(entry.pid)
                )
            }
        )
    }

    private func isSameApp(_ entry: WindowState, as first: WindowState) -> Bool {
        if entry.pid == first.pid, entry.managedReplacementMetadata?.bundleId == nil,
           first.managedReplacementMetadata?.bundleId == nil
        {
            return true
        }
        guard let entryBundle = bundleId(for: entry), let firstBundle = bundleId(for: first) else { return true }
        return WorkspaceBarAppKey.sameBundle(entryBundle, firstBundle)
    }

    private func bundleId(for entry: WindowState) -> String? {
        normalizedBundleId(entry.managedReplacementMetadata?.bundleId)
            ?? normalizedBundleId(appInfoCache.bundleId(for: entry.pid))
    }

    private func normalizedBundleId(_ bundleId: String?) -> String? {
        guard let trimmed = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty
        else { return nil }
        return trimmed
    }

    private func windowTitle(for entry: WindowState) -> String? {
        guard let title = AXWindowService.titlePreferFast(windowId: UInt32(entry.windowId)), !title.isEmpty
        else { return nil }
        return title
    }
}
