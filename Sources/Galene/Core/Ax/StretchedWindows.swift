// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import os

enum StretchedWindows {
    private static let windowIds = OSAllocatedUnfairLock(initialState: Set<Int>())

    static func insert(_ windowId: Int) {
        windowIds.withLock { _ = $0.insert(windowId) }
    }

    static func remove(_ windowId: Int) {
        windowIds.withLock { _ = $0.remove(windowId) }
    }

    static func contains(_ windowId: Int) -> Bool {
        windowIds.withLock { $0.contains(windowId) }
    }
}
