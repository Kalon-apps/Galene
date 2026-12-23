// SPDX-License-Identifier: GPL-2.0-only

import AppKit

/// Hides every untidy move of real windows behind a picture of the screen.
///
/// An app moves and draws its own windows, each at its own pace, so real windows can only jump.
/// The stage puts a picture of the screen on top, lets the real windows jump unseen behind it, glides
/// the pictured windows to the same places, and takes the picture away when both have arrived.
/// Without animations the picture stands still, and one clean change remains.
/// Whatever happens, it is gone after `longestCover` and the time of the glide.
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
    }

    struct Pictures {
        let backdrop: CGImage
        let tiles: [WindowToken: CGImage]
    }

    /// A window that is new in the picture: how it looks, and where its app has put it.
    struct Arrival {
        let picture: CGImage?
        /// Nil when it was nowhere to be seen.
        let from: CGRect?
        let to: CGRect
    }

    struct Move: Equatable {
        let from: CGRect
        let to: CGRect
    }

    /// What the layout wants to see changed.
    struct Change: Equatable {
        var frames: [WindowToken: CGRect]
        /// Windows that belong to another workspace from now on.
        var leaving: Set<WindowToken> = []
        /// Nil when animations are off.
        var speed: Double?
    }

    enum Phase: Equatable {
        case idle
        case prepared
        case covering(windowId: Int)
        /// The user asked this window to close.
        case closing(windowId: Int)
        case moving
    }

    /// Everything outside: the screen, the windows and the clock.
    struct System {
        var pictures: @MainActor (Scene) -> Pictures?
        /// The windows as they are now, wherever their apps have put them.
        var arrivals: @MainActor ([WindowToken: CGRect]) -> [WindowToken: Arrival]
        /// A window as it looks now, taken without holding anything up.
        var picture: @MainActor (WindowToken) async -> CGImage?
        /// Whether the real windows have arrived.
        var inPlace: @MainActor ([WindowToken: CGRect]) -> Bool
        var makeSurface: @MainActor (Scene, Pictures) -> (any OpeningStageSurface)?
        var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    }

    /// How long pictures wait for the window of an app that has just been started.
    static let longestWait: Duration = .seconds(5)
    /// How old such a picture may get.
    static let refreshTime: Duration = .milliseconds(300)
    /// The cover never stays longer than this, also when an app never finishes its window.
    static let longestCover: Duration = .milliseconds(600)
    /// Some apps never take exactly the size they are given.
    static let longestSettle: Duration = .milliseconds(150)
    static let settleStep: Duration = .milliseconds(10)
    /// An app needs a moment to draw itself in its new size.
    static let drawTime: Duration = .milliseconds(30)
    /// How soon a spring that does not swing reaches its end: it starts gently, as in Niri.
    static let springSpeed: Double = 24
    /// By then it is there to the last pixel.
    static let glide: TimeInterval = 8 / springSpeed
    /// An app that has not closed its window by then is asking something.
    static let longestClosing: Duration = .milliseconds(150)
    static let fade: TimeInterval = 0.08
    /// A new window starts at this part of its size, as in Hyprland.
    static let startScale: CGFloat = 0.87

    private let system: System
    private(set) var phase = Phase.idle
    private(set) var scene: Scene?
    private var pictures: Pictures?
    private var surface: (any OpeningStageSurface)?
    private var preparing: Task<Void, Never>?
    private var settling: Task<Void, Never>?
    private var limit: Task<Void, Never>?
    /// A glide that was overtaken by the next one also reports its end.
    private var turn = 0
    private var hasGlided = false
    private var hasSettled = false

    init(system: System) {
        self.system = system
    }

    /// The real windows may jump: nobody sees them.
    var hidesRealWindows: Bool {
        surface != nil
    }

    /// Keeps a fresh picture ready while an app starts, so that its window is covered at once.
    func prepare(_ current: @escaping @MainActor () -> Scene?) {
        guard surface == nil else { return }
        reset()
        guard take(current()) else { return }
        phase = .prepared
        preparing = Task { [weak self, system] in
            var waited = Self.refreshTime
            while (try? await system.sleep(Self.refreshTime)) != nil, !Task.isCancelled, let self {
                guard waited < Self.longestWait, take(current()) else { return cancel() }
                waited += Self.refreshTime
            }
        }
    }

    /// The window exists but has no place yet. `current` is the workspace as it is now, without it.
    func cover(windowId: Int, current: Scene) {
        guard surface == nil else { return }
        guard show(current) else { return }
        phase = .covering(windowId: windowId)
        end(after: Self.longestCover)
    }

    /// The user closes this window: it fades away instead of vanishing. `current` still shows it.
    func close(windowId: Int, current: Scene) {
        guard surface == nil, current.tiles.contains(where: { $0.token.windowId == windowId }), show(current)
        else { return }
        phase = .closing(windowId: windowId)
        end(after: Self.longestClosing)
    }

    /// The window is really gone. The others follow as soon as the layout knows their places.
    func closed(_ token: WindowToken, speed: Double?) {
        guard phase == .closing(windowId: token.windowId) else { return }
        move(.init(frames: [:], leaving: [token], speed: speed)) { nil }
        scene?.tiles.removeAll { $0.token == token }
    }

    /// The layout knows every place. `current` is the workspace before anything moves, asked for only
    /// when nothing covers it yet. False when there is nothing to cover.
    @discardableResult
    func move(_ change: Change, current: @MainActor () -> Scene?) -> Bool {
        if surface == nil {
            guard let current = current(), Self.isWorthCovering(change, in: current), show(current) else { return false }
        }
        guard let surface, var scene else { return false }
        let known = Set(scene.tiles.map(\.token))
        var moves: [WindowToken: Move] = [:]
        for (index, tile) in scene.tiles.enumerated() {
            guard let frame = change.frames[tile.token], Self.differs(frame, tile.frame) else { continue }
            moves[tile.token] = Move(from: tile.frame, to: frame)
            scene.tiles[index].frame = frame
        }
        let arrivals = change.frames.filter { !known.contains($0.key) }
        scene.tiles += arrivals.map { Tile(token: $0.key, frame: $0.value) }
        self.scene = scene
        phase = .moving
        turn += 1
        hasSettled = false
        hasGlided = change.speed == nil
        if let speed = change.speed {
            let duration = Self.glide / max(speed, 0.01)
            surface.glide(moves, arrivals: system.arrivals(arrivals), leaving: change.leaving.intersection(known), duration: duration) {
                [weak self, turn] in self?.glideEnded(turn)
            }
            end(after: Self.longestCover + .seconds(duration))
        } else {
            end(after: Self.longestCover)
        }
        settle(change, redrawn: Set(arrivals.keys).union(moves.filter { $0.value.from.size != $0.value.to.size }.keys))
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
        guard !kept.isEmpty else { return false }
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

    private func settle(_ change: Change, redrawn: Set<WindowToken>) {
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
            if change.speed != nil {
                // All at the same time: each is one more wait for an app.
                let fresh = redrawn.map { token in (token, Task { await system.picture(token) }) }
                for (token, image) in fresh {
                    guard let image = await image.value, !Task.isCancelled else { continue }
                    self?.surface?.redraw(token, as: image)
                }
            }
            guard !Task.isCancelled, let self else { return }
            hasSettled = true
            finishIfDone(fade: change.speed == nil ? 0 : Self.fade)
        }
    }

    private func glideEnded(_ turn: Int) {
        guard turn == self.turn, phase == .moving else { return }
        hasGlided = true
        finishIfDone(fade: Self.fade)
    }

    private func finishIfDone(fade: TimeInterval) {
        if hasGlided, hasSettled { takeAway(fade: fade) }
    }

    private func takeAway(fade: TimeInterval) {
        surface?.remove(fade: fade)
        surface = nil
        reset()
    }

    private func reset() {
        for task in [preparing, settling, limit] { task?.cancel() }
        (preparing, settling, limit) = (nil, nil, nil)
        (pictures, scene) = (nil, nil)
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
    func glide(
        _ moves: [WindowToken: OpeningStage.Move], arrivals: [WindowToken: OpeningStage.Arrival], leaving: Set<WindowToken>,
        duration: TimeInterval, completion: @escaping @MainActor () -> Void
    )
    /// The window has drawn itself in its new size.
    func redraw(_ token: WindowToken, as picture: CGImage)
    func remove(fade: TimeInterval)
}
