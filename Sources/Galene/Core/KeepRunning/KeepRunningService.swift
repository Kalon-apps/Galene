// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import Security

/// Connects the list in the settings with the apps of this Mac. While nothing but Galene is on the list it listens to nobody.
@MainActor
final class KeepRunningService {
    private let settings: KeepRunningSettings
    private let files: KeepRunningFiles
    private let keeper: KeepRunning
    private let ownBundleId: String?
    private var watch: RunningAppsWatch?
    private var leaving: NSObjectProtocol?

    init(
        settings: KeepRunningSettings, files: KeepRunningFiles, ownBundleId: String? = Bundle.main.bundleIdentifier,
        tell: @escaping @MainActor (KeepRunning.App, KeepRunning.Trouble) -> Void
    ) {
        self.settings = settings
        self.files = files
        self.ownBundleId = ownBundleId
        let farewell = Farewell()
        keeper = KeepRunning(system: .live(settings: settings, files: files, farewell: farewell, tell: tell))
        leaving = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { farewell.began = Date() } }
        settings.onAppsChanged = { [weak self] in self?.follow() }
        follow()
    }

    isolated deinit {
        leaving.map(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    private func follow() {
        files.write(list: settings.apps)
        guard settings.apps.contains(where: { $0.caseInsensitiveCompare(ownBundleId ?? "") != .orderedSame }) else {
            watch = nil
            return
        }
        remember(NSWorkspace.shared.runningApplications)
        guard watch == nil else { return }
        watch = RunningAppsWatch(
            began: { [weak self] in self?.remember($0) },
            ended: { [weak self] in $0.compactMap(\.bundleIdentifier).forEach { self?.ended($0) } }
        )
    }

    private func remember(_ apps: [NSRunningApplication]) {
        for app in apps where settings.export().contains(app.bundleIdentifier) {
            guard let bundleId = app.bundleIdentifier, let url = app.bundleURL else { continue }
            keeper.began(.init(bundleId: bundleId, name: app.localizedName ?? bundleId, url: url))
        }
    }

    private func ended(_ bundleId: String) {
        if settings.export().contains(bundleId) { keeper.ended(bundleId) }
    }
}

/// When macOS said that it logs out, restarts or shuts down. The person can still cancel that, so it holds as long as a pause.
@MainActor
private final class Farewell {
    var began: Date?
}

extension KeepRunning.System {
    @MainActor
    fileprivate static func live(
        settings: KeepRunningSettings, files: KeepRunningFiles, farewell: Farewell,
        tell: @escaping @MainActor (KeepRunning.App, KeepRunning.Trouble) -> Void
    ) -> Self {
        .init(
            isListed: { settings.export().contains($0) },
            isRunning: isRunning,
            isWhole: { url in await Task.detached(priority: .utility) { isWhole(url) }.value },
            isThere: { FileManager.default.fileExists(atPath: $0.path) },
            open: open,
            tell: tell,
            pauseBegan: { [files.pauseBegan, farewell.began].compactMap(\.self).max() },
            recentEnds: { files.recentEnds },
            keepRecentEnds: { files.write(recentEnds: $0) },
            now: { Date() },
            sleep: { try await Task.sleep(for: $0) }
        )
    }

    private static func isRunning(_ bundleId: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier?.caseInsensitiveCompare(bundleId) == .orderedSame && !$0.isTerminated
        }
    }

    /// The signature names every file of an app, so one that is missing or cut short is noticed.
    nonisolated static func isWhole(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckNestedCode), nil) == errSecSuccess
    }

    /// Behind the other windows, and without a word from macOS if it cannot be done. One that already runs stays the only one.
    private static func open(_ app: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }
}
