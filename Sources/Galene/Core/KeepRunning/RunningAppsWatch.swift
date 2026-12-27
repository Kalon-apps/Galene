// SPDX-License-Identifier: GPL-2.0-only

import AppKit

/// Hears of every app that begins or ends, for as long as it is kept.
///
/// The notifications of macOS leave out apps without a Dock icon, which Galene, Kalon and Thyra are.
@MainActor
final class RunningAppsWatch {
    private let observation: NSKeyValueObservation

    init(
        began: @escaping @MainActor ([NSRunningApplication]) -> Void,
        ended: @escaping @MainActor ([NSRunningApplication]) -> Void
    ) {
        observation = NSWorkspace.shared.observe(\.runningApplications, options: [.new, .old]) { _, change in
            let new = change.newValue ?? []
            let old = change.oldValue ?? []
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if !new.isEmpty { began(new) }
                    if !old.isEmpty { ended(old) }
                }
            }
        }
    }
}
