// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct WorkspaceBarProjection: Equatable {
    let monitorId: Monitor.ID
    let items: [WorkspaceBarItem]
    let scratchpads: [WorkspaceBarScratchpadItem]
}

struct WorkspaceBarItem: Identifiable, Equatable {
    let id: WorkspaceDescriptor.ID
    let name: String
    let rawName: String
    let isFocused: Bool
    let windows: [WorkspaceBarWindowItem]
    let allWindowModes: [WindowToken: TrackedWindowMode]
    let windowWithKeyboard: WindowToken?
}

struct WorkspaceBarWindowItem: Identifiable, Equatable {
    let id: WindowToken
    let appName: String
    let bundleId: String?
    let isFocused: Bool
    let allWindows: [WorkspaceBarWindowInfo]

    var windowCount: Int {
        allWindows.count
    }

    var isAppHidden: Bool {
        allWindows.allSatisfy(\.isAppHidden)
    }
}

struct WorkspaceBarWindowInfo: Identifiable, Equatable {
    let id: WindowToken
    let title: String
    let isFocused: Bool
    let isAppHidden: Bool
}

struct WorkspaceBarScratchpadItem: Identifiable, Equatable {
    let index: Int
    let label: String?
    let windows: [WorkspaceBarWindowItem]
    let isVisible: Bool

    var id: Int {
        index
    }
}
