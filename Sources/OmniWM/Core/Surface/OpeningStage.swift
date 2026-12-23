// SPDX-License-Identifier: GPL-2.0-only

import AppKit

/// Hides the untidy start of a new window behind a still picture of the screen.
///
/// macOS shows a new window before anybody can say where it belongs. The stage puts a picture of the screen on
/// top, the window goes to its place unseen behind it, and when it is there with its content the picture goes.
/// The picture never moves and never changes: every movement on the screen is one of real windows.
/// Without animations, closing a window is hidden in the same way, and one clean change remains.
/// Whatever happens, the picture is gone after `longestCover`.
@MainActor
final class OpeningStage {
    struct Tile: Equatable {
        let token: WindowToken
        var frame: CGRect
    }

    struct Scene: Equatable {
        let workspaceId: WorkspaceDescriptor.ID
        let displayId: CGDirectDisplayID
        let frame: CGRect
        /// The wallpaper and the icons on it.
        var backdrop: [UInt32] = []
        /// Back to front.
        var tiles: [Tile]
        /// Windows just outside the screen, of which only the shadow is seen.
        var parked: [CGRect] = []
    }

    struct Pictures {
        let backdrop: CGImage
        let tiles: [WindowToken: CGImage]
    }

    /// Where the real windows go behind the picture.
    struct Change: Equatable {
        var frames: [WindowToken: CGRect]
        /// Windows that belong to another workspace from now on.
        var leaving: Set<WindowToken> = []
        /// Where new windows go to from their `frames`, once they are seen.
        var ways: [WindowToken: CGRect] = [:]
        /// How long the picture takes to go where something has changed. No time without animations.
        var fade: TimeInterval = 0
    }

    enum Phase: Equatable {
        case idle
        case prepared
        /// An app has just started: its window will come out behind the cover.
        case awaiting
        case covering(windowId: Int)
        /// The user asked this window to close.
        case closing(windowId: Int)
        /// It is gone; the layout is about to say who takes its place.
        case closed(WindowToken)
        /// Every place is known, and the real windows are on their way.
        case settling
    }

    /// Everything outside: the screen, the windows and the clock.
    struct System {
        var pictures: @MainActor (Scene) -> Pictures?
        /// A window as it looks now, taken without holding anything up.
        var picture: @MainActor (WindowToken) async -> CGImage?
        /// Where its app has put a window.
        var frame: @MainActor (WindowToken) -> CGRect?
        /// Whether the real windows have arrived.
        var inPlace: @MainActor ([WindowToken: CGRect]) -> Bool
        var makeSurface: @MainActor (Scene, Pictures) -> (any OpeningStageSurface)?
        var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    }

    /// How long pictures wait for the window of an app that has just been started.
    static let longestWait: Duration = .seconds(5)
    /// How long the cover may be there before that window: most apps are faster, and nothing moves meanwhile.
    static let longestAhead: Duration = .milliseconds(400)
    /// How old such a picture may get.
    static let refreshTime: Duration = .milliseconds(300)
    /// The cover never stays longer than this, also when an app never finishes its window.
    static let longestCover: Duration = .milliseconds(600)
    /// Some apps never take exactly the size they are given.
    static let longestSettle: Duration = .milliseconds(150)
    static let settleStep: Duration = .milliseconds(10)
    /// An app needs a moment to draw itself in its new size.
    static let drawTime: Duration = .milliseconds(16)
    /// How long an empty window may take to get its content. Some stay empty.
    static let longestDraw: Duration = .milliseconds(100)
    /// How long the layout may take after a window has closed.
    static let layoutTime: Duration = .milliseconds(50)
    /// An app that has not closed its window by then is asking something.
    static let longestClosing: Duration = .milliseconds(150)
    /// A change of the layout this long after a window has closed is another one.
    static let closingMemory: Duration = .milliseconds(500)
    static let fade: TimeInterval = 0.08

    private let system: System
    private(set) var phase = Phase.idle
    private(set) var scene: Scene?
    private var pictures: Pictures?
    private var surface: (any OpeningStageSurface)?
    private var preparing: Task<Void, Never>?
    private var settling: Task<Void, Never>?
    private var limit: Task<Void, Never>?
    /// Windows that may still have to draw themselves.
    private var undrawn: Set<WindowToken> = []
    /// Where the screen behind the picture looks different by now.
    private var changed: [CGRect] = []
    private var closedIn: WorkspaceDescriptor.ID?
    private var forgetting: Task<Void, Never>?

    init(system: System) {
        self.system = system
    }

    /// Whether this is the change that a closed window leaves behind.
    func follows(changeIn workspaceId: WorkspaceDescriptor.ID) -> Bool {
        hidesRealWindows || closedIn == workspaceId
    }

    /// However it was closed. The layout is about to give its place to the others.
    func windowClosed(in workspaceId: WorkspaceDescriptor.ID) {
        closedIn = workspaceId
        forgetting?.cancel()
        forgetting = Task { [weak self, system] in
            guard (try? await system.sleep(Self.closingMemory)) != nil, !Task.isCancelled else { return }
            self?.closedIn = nil
        }
    }

    /// Nobody sees what the real windows do.
    var hidesRealWindows: Bool {
        surface != nil
    }

    /// An app starts. macOS tells about its window only after it is on the screen, so the cover is there first.
    /// When the window takes longer, the screen is free again and only a fresh picture is kept ready.
    func prepare(_ current: @escaping @MainActor () -> Scene?) {
        guard surface == nil else { return }
        reset()
        guard let now = current(), show(now) else { return }
        scene = now
        phase = .awaiting
        preparing = Task { [weak self, system] in
            guard (try? await system.sleep(Self.longestAhead)) != nil, !Task.isCancelled else { return }
            self?.uncover()
            var waited = Self.longestAhead
            while let self {
                guard waited < Self.longestWait, take(current()) else { return cancel() }
                phase = .prepared
                guard (try? await system.sleep(Self.refreshTime)) != nil, !Task.isCancelled else { return }
                waited += Self.refreshTime
            }
        }
    }

    private func uncover() {
        surface?.remove(fade: 0, over: [])
        surface = nil
    }

    /// The window exists but has no place yet: it is first seen when it has one.
    /// `current` is the workspace as it is now, without it.
    func cover(_ window: WindowToken, current: Scene) {
        guard surface == nil || phase == .awaiting else { return }
        guard coversAlready(current) || show(current) else { return }
        scene = current
        phase = .covering(windowId: window.windowId)
        end(after: Self.longestCover)
    }

    /// Whether the cover that waits for an app shows this. One that shows something else goes.
    private func coversAlready(_ current: Scene) -> Bool {
        guard phase == .awaiting else { return false }
        preparing?.cancel()
        preparing = nil
        guard scene != current else { return true }
        uncover()
        return false
    }

    /// The user closes this window: no hole is seen where it was. `current` still shows it.
    func close(windowId: Int, current: Scene) {
        guard surface == nil, current.tiles.contains(where: { $0.token.windowId == windowId }), show(current)
        else { return }
        phase = .closing(windowId: windowId)
        end(after: Self.longestClosing)
    }

    /// The window is really gone. The others follow as soon as the layout knows their places.
    func closed(_ token: WindowToken) {
        guard phase == .closing(windowId: token.windowId) else { return }
        phase = .closed(token)
        limit?.cancel()
        limit = Task { [weak self, system] in
            guard (try? await system.sleep(Self.layoutTime)) != nil, !Task.isCancelled else { return }
            // It was the last one: nobody takes its place.
            self?.follow(.init(frames: [:])) { nil }
        }
    }

    /// Where a new window begins its way to `place`: in the middle of where its app has put it, already as large
    /// as it is going to be, and inside of `area`. Nil when it is not new or nothing hides it yet.
    func start(of token: WindowToken, to place: CGRect, within area: CGRect) -> CGRect? {
        guard hidesRealWindows, let scene, !scene.tiles.contains(where: { $0.token == token }),
              let app = system.frame(token)
        else { return nil }
        return CGRect(
            x: min(max(app.midX - place.width / 2, area.minX), max(area.maxX - place.width, area.minX)),
            y: min(max(app.midY - place.height / 2, area.minY), max(area.maxY - place.height, area.minY)),
            width: place.width, height: place.height
        )
    }

    /// The layout knows every place. `current` is the workspace before anything moves, asked for only
    /// when nothing covers it yet. False when there is nothing to cover.
    @discardableResult
    func follow(_ change: Change, current: @MainActor () -> Scene?) -> Bool {
        if surface == nil {
            guard let current = current(), Self.isWorthCovering(change, in: current), show(current) else { return false }
        }
        guard surface != nil, var scene else { return false }
        if closedIn == scene.workspaceId { closedIn = nil }
        if phase == .awaiting {
            guard Self.isWorthCovering(change, in: scene), coversAlready(scene) else { return false }
        }
        var leaving = change.leaving
        if case let .closed(token) = phase { leaving.insert(token) }
        var news = scene.tiles.filter { leaving.contains($0.token) }.map(\.frame)
        scene.tiles.removeAll { leaving.contains($0.token) }

        for (index, tile) in scene.tiles.enumerated() {
            guard let frame = change.frames[tile.token], Self.differs(frame, tile.frame) else { continue }
            news += [tile.frame, frame]
            undrawn.insert(tile.token)
            scene.tiles[index].frame = frame
        }
        let known = Set(scene.tiles.map(\.token))
        for (token, frame) in change.frames where !known.contains(token) {
            news.append(frame.union(change.ways[token] ?? frame))
            undrawn.insert(token)
            scene.tiles.append(Tile(token: token, frame: frame))
        }
        if phase == .settling, news.isEmpty { return true } // The same once more.
        self.scene = scene
        changed += news
        phase = .settling
        settle(change)
        end(after: Self.longestCover)
        return true
    }

    /// Something else happened: the window is no tile, or the user went elsewhere.
    func cancel() {
        takeAway(fade: 0)
    }

    func cancel(windowId: Int) {
        if phase == .covering(windowId: windowId) { cancel() }
    }

    /// A change that only shows other windows, such as another workspace, has its own way to appear.
    static func isWorthCovering(_ change: Change, in scene: Scene) -> Bool {
        let kept = scene.tiles.filter { change.frames[$0.token] != nil }
        guard !kept.isEmpty || scene.tiles.isEmpty else { return false }
        return kept.contains { differs($0.frame, change.frames[$0.token] ?? $0.frame) }
            || change.frames.count > kept.count
    }

    private static func differs(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) > 2 || abs(one.minY - other.minY) > 2
            || abs(one.width - other.width) > 2 || abs(one.height - other.height) > 2
    }

    private func take(_ scene: Scene?) -> Bool {
        guard let scene, let pictures = system.pictures(scene) else { return false }
        self.scene = scene
        self.pictures = pictures
        return true
    }

    private func show(_ current: Scene) -> Bool {
        preparing?.cancel()
        preparing = nil
        let isReady = pictures != nil && scene == current
        guard isReady || take(current), let pictures, let surface = system.makeSurface(current, pictures) else {
            cancel()
            return false
        }
        self.surface = surface
        self.pictures = nil
        return true
    }

    private func settle(_ change: Change) {
        settling?.cancel()
        // Windows that leave the screen are parked elsewhere, so only the others can be waited for.
        let places = change.frames.filter { scene?.frame.intersects($0.value) == true }
        settling = Task { [weak self, system] in
            var waited = Duration.zero
            while waited < Self.longestSettle, !system.inPlace(places) {
                guard (try? await system.sleep(Self.settleStep)) != nil, !Task.isCancelled else { return }
                waited += Self.settleStep
            }
            guard (try? await system.sleep(Self.drawTime)) != nil, !Task.isCancelled else { return }
            // All at the same time: each is one more wait for an app.
            for wait in (self?.undrawn ?? []).map({ token in Task { await Self.waitUntilDrawn(token, system) } }) {
                await wait.value
            }
            guard !Task.isCancelled else { return }
            self?.takeAway(fade: change.fade)
        }
    }

    /// A window that has only just begun is empty, so it gets a little time.
    private static func waitUntilDrawn(_ token: WindowToken, _ system: System) async {
        var waited = Duration.zero
        while waited < longestDraw, await system.picture(token).map(Look.isPlain) ?? true {
            guard (try? await system.sleep(settleStep)) != nil else { return }
            waited += settleStep
        }
    }

    private func takeAway(fade: TimeInterval) {
        surface?.remove(fade: fade, over: changed)
        surface = nil
        reset()
    }

    private func reset() {
        for task in [preparing, settling, limit] { task?.cancel() }
        (preparing, settling, limit) = (nil, nil, nil)
        (pictures, scene, undrawn, changed) = (nil, nil, [], [])
        phase = .idle
    }

    private func end(after duration: Duration) {
        limit?.cancel()
        limit = Task { [weak self, system] in
            guard (try? await system.sleep(duration)) != nil, !Task.isCancelled else { return }
            self?.cancel()
        }
    }
}

@MainActor
protocol OpeningStageSurface: AnyObject {
    /// The picture goes: slowly over these places, and at once where the screen behind it looks the same.
    func remove(fade: TimeInterval, over places: [CGRect])
}
