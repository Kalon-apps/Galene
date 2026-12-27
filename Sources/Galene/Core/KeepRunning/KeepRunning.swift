// SPDX-License-Identifier: GPL-2.0-only

import Foundation

/// Opens the apps on the person's list again when they quit or crash.
///
/// It only hears of an app that ends, so an app that never ran is left alone, and nothing happens while all of them run.
@MainActor
final class KeepRunning {
    struct App: Equatable, Sendable {
        let bundleId: String
        let name: String
        /// Known only while the app runs, so it is kept from then.
        let url: URL
    }

    enum Trouble: Equatable {
        case endsTooOften, incomplete, notOpened(String)
    }

    struct System {
        var isListed: @MainActor (String) -> Bool
        var isRunning: @MainActor (String) -> Bool
        /// Every file is there as its maker signed it. An app that is being copied is not whole.
        var isWhole: @MainActor (URL) async -> Bool
        var isThere: @MainActor (URL) -> Bool
        var open: @MainActor (URL) async throws -> Void
        var tell: @MainActor (App, Trouble) -> Void
        /// When an installer, or macOS before it logs out, last asked for quiet.
        var pauseBegan: @MainActor () -> Date?
        /// Kept in a file: two programs that open each other again would otherwise start counting afresh each time.
        var recentEnds: @MainActor () -> [String: [Date]]
        var keepRecentEnds: @MainActor ([String: [Date]]) -> Void
        var now: @MainActor () -> Date
        var sleep: @MainActor (Duration) async throws -> Void
    }

    /// Time for the app, or whoever ended it, to open it again.
    static let patience: Duration = .seconds(3)
    static let pauseTime: TimeInterval = 120
    static let looksAtUnfinishedCopy = 24
    static let timeBetweenLooks: Duration = .seconds(5)
    static let endsBeforeGivingUp = 3
    static let recent: TimeInterval = 60

    private let system: System
    private var apps: [String: App] = [:]
    private(set) var waits: [String: Task<Void, Never>] = [:]

    init(system: System) {
        self.system = system
    }

    func began(_ app: App) {
        apps[app.bundleId.lowercased()] = app
    }

    func ended(_ bundleId: String) {
        let key = bundleId.lowercased()
        waits[key]?.cancel()
        waits[key] = Task { [weak self] in
            await self?.bringBack(key)
            if !Task.isCancelled { self?.waits[key] = nil }
        }
    }

    private func bringBack(_ key: String) async {
        var looks = 0
        var wait = Self.patience
        while (try? await system.sleep(wait)) != nil, !Task.isCancelled {
            guard let app = apps[key], shouldOpen(app) else { return }
            let isWhole = await system.isWhole(app.url)
            // Checking a large app takes a moment, so everything else is looked at after it.
            guard !Task.isCancelled, shouldOpen(app) else { return }
            if let left = Self.pauseLeft(began: system.pauseBegan(), now: system.now()) {
                wait = left
            } else if isWhole {
                return await open(app, key)
            } else {
                looks += 1
                guard looks < Self.looksAtUnfinishedCopy else {
                    if system.isThere(app.url) { system.tell(app, .incomplete) }
                    return
                }
                wait = Self.timeBetweenLooks
            }
        }
    }

    private func shouldOpen(_ app: App) -> Bool {
        system.isListed(app.bundleId) && !system.isRunning(app.bundleId)
    }

    private func open(_ app: App, _ key: String) async {
        let now = system.now()
        var ends = system.recentEnds().mapValues { $0.filter { abs(now.timeIntervalSince($0)) < Self.recent } }
        ends[key, default: []].append(now)
        system.keepRecentEnds(ends.filter { !$0.value.isEmpty })
        let count = ends[key]?.count ?? 0
        guard count < Self.endsBeforeGivingUp else {
            if count == Self.endsBeforeGivingUp { system.tell(app, .endsTooOften) }
            return
        }
        do {
            try await system.open(app.url)
        } catch {
            system.tell(app, .notOpened(error.localizedDescription))
        }
    }

    /// Nil when nobody asked for a pause, or when it is over. A date in the future is no request: it would never end.
    static func pauseLeft(began: Date?, now: Date) -> Duration? {
        guard let began else { return nil }
        let age = now.timeIntervalSince(began)
        return age > -1 && age < pauseTime ? .seconds(pauseTime - age) : nil
    }
}
