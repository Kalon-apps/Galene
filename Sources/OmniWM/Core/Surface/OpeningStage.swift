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
        /// Windows just outside the screen, of which only the shadow is seen.
        var parked: [CGRect] = []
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
        /// An app has just started: its window will come out behind the cover.
        case awaiting
        case covering(windowId: Int)
        /// The user asked this window to close.
        case closing(windowId: Int)
        /// It is gone; the layout is about to say who takes its place.
        case closed(WindowToken)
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
    /// A spring that does not swing has 0.03 % of its way left after this many of its own time units.
    static let springEnd: Double = 10.5
    /// As stiff as the one Niri moves its windows with.
    static let glide: TimeInterval = springEnd / 800.squareRoot()
    static let redrawFade: TimeInterval = 0.08
    /// How long the layout may take after a window has closed.
    static let layoutTime: Duration = .milliseconds(50)
    /// An app that has not closed its window by then is asking something.
    static let longestClosing: Duration = .milliseconds(150)
    /// A change of the layout this long after a window has closed is another one.
    static let closingMemory: Duration = .milliseconds(500)
    static let fade: TimeInterval = 0.08
    /// A window that nobody replaces shrinks to this part of its size while it fades, as in Hyprland.
    static let endScale: CGFloat = 0.87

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
    /// Windows whose picture in the new size is still to come.
    private var undrawn: Set<WindowToken> = []
    private var closedIn: WorkspaceDescriptor.ID?
    private var forgetting: Task<Void, Never>?

    init(system: System) {
        self.system = system
    }

    /// Only opening and closing are shown with pictures. Every other change moves the real windows.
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

    /// The real windows may jump: nobody sees them.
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
        surface?.remove(fade: 0)
        surface = nil
    }

    /// The window exists but has no place yet. One that has been seen already stays in the picture where its app
    /// has put it. One that came out behind the cover, or is not to be `shown` there, is first seen when it moves.
    /// `current` is the workspace as it is now, without it.
    func cover(_ window: WindowToken, at frame: CGRect, current: Scene, shown: Bool = true) {
        guard surface == nil || phase == .awaiting else { return }
        // Before the cover is there: else a window that is already seen would be gone for a moment.
        let isSeen = shown && phase != .awaiting
        let picture = isSeen ? system.arrivals([window: frame])[window]?.picture : nil
        guard coversAlready(current) || show(current) else { return }
        scene = current
        if isSeen {
            surface?.add(window, picture, at: frame, appears: false)
            scene?.tiles.append(Tile(token: window, frame: frame))
        }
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

    /// The user closes this window: the others move over it, instead of a hole where it was. `current` still shows it.
    func close(windowId: Int, current: Scene) {
        guard surface == nil, current.tiles.contains(where: { $0.token.windowId == windowId }), show(current)
        else { return }
        phase = .closing(windowId: windowId)
        end(after: Self.longestClosing)
    }

    /// The window is really gone. The others follow as soon as the layout knows their places.
    func closed(_ token: WindowToken, speed: Double?) {
        guard phase == .closing(windowId: token.windowId) else { return }
        phase = .closed(token)
        limit?.cancel()
        limit = Task { [weak self, system] in
            guard (try? await system.sleep(Self.layoutTime)) != nil, !Task.isCancelled else { return }
            // It was the last one: nobody takes its place.
            self?.move(.init(frames: [:], speed: speed)) { nil }
        }
    }

    /// The layout knows every place. `current` is the workspace before anything moves, asked for only
    /// when nothing covers it yet. False when there is nothing to cover.
    @discardableResult
    func move(_ change: Change, current: @MainActor () -> Scene?) -> Bool {
        if surface == nil {
            guard let current = current(), Self.isWorthCovering(change, in: current), show(current) else { return false }
        }
        guard let surface, var scene else { return false }
        if closedIn == scene.workspaceId { closedIn = nil }
        if phase == .awaiting {
            guard Self.isWorthCovering(change, in: scene), coversAlready(scene) else { return false }
        }
        var leaving = change.leaving.intersection(scene.tiles.map(\.token))
        if case let .closed(token) = phase { leaving.insert(token) }
        scene.tiles.removeAll { leaving.contains($0.token) }

        var moves: [WindowToken: Move] = [:]
        for (index, tile) in scene.tiles.enumerated() {
            guard let frame = change.frames[tile.token], Self.differs(frame, tile.frame) else { continue }
            moves[tile.token] = Move(from: tile.frame, to: frame)
            scene.tiles[index].frame = frame
        }
        let known = Set(scene.tiles.map(\.token))
        let new = change.frames.filter { !known.contains($0.key) }
        let isHidden = { if case .covering = self.phase { true } else { self.phase == .awaiting } }()
        if phase == .moving, moves.isEmpty, new.isEmpty, leaving.isEmpty { return true } // The same once more.
        if change.speed != nil, !new.isEmpty {
            for (token, arrival) in system.arrivals(new) {
                let start = arrival.from.flatMap { scene.frame.intersects($0) ? $0 : nil }
                surface.add(token, arrival.picture, at: start ?? arrival.to, appears: isHidden || start == nil)
                if let start { moves[token] = Move(from: start, to: arrival.to) }
            }
        }
        scene.tiles += new.map { Tile(token: $0.key, frame: $0.value) }
        self.scene = scene
        phase = .moving
        turn += 1
        hasSettled = false
        hasGlided = change.speed == nil
        let resized = moves.filter { $0.value.from.size != $0.value.to.size }
        undrawn.formUnion(new.keys)
        undrawn.formUnion(resized.keys)
        settle(change)
        guard let speed = change.speed else {
            end(after: Self.longestCover)
            return true
        }
        let duration = Self.glide / max(speed, 0.01)
        end(after: Self.longestCover + .seconds(duration))
        let places = scene.tiles.map(\.frame)
        surface.glide(moves, leaving: leaving, places: places, duration: duration) { [weak self, turn] in
            self?.glideEnded(turn)
        }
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
            let asked = (self?.undrawn ?? []).map { token in (token, Task { await Self.drawn(token, system) }) }
            var fresh: [(WindowToken, CGImage)] = []
            for (token, image) in asked { if let image = await image.value { fresh.append((token, image)) } }
            guard !Task.isCancelled else { return }
            if change.speed != nil { for (token, image) in fresh { self?.surface?.redraw(token, as: image) } }
            self?.undrawn = []
            guard !Task.isCancelled, let self else { return }
            hasSettled = true
            finishIfDone(fade: change.speed == nil ? 0 : Self.fade)
        }
    }

    /// The window with its content. One that has only just begun is empty, so it gets a little time.
    private static func drawn(_ token: WindowToken, _ system: System) async -> CGImage? {
        var image = await system.picture(token)
        var waited = Duration.zero
        while waited < longestDraw, image.map(Look.isPlain) ?? true {
            guard (try? await system.sleep(settleStep)) != nil else { break }
            waited += settleStep
            image = await system.picture(token)
        }
        return image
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
        (pictures, scene, undrawn) = (nil, nil, [])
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
    /// A window that is new in the picture. Without a picture it waits for `redraw`.
    func add(_ token: WindowToken, _ picture: CGImage?, at frame: CGRect, appears: Bool)
    func glide(
        _ moves: [WindowToken: OpeningStage.Move], leaving: Set<WindowToken>, places: [CGRect], duration: TimeInterval,
        completion: @escaping @MainActor () -> Void
    )
    /// The window has drawn itself in its new size.
    func redraw(_ token: WindowToken, as picture: CGImage)
    func remove(fade: TimeInterval)
}
