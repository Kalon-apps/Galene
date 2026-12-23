// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import QuartzCore

/// Hides the untidy start of a new window behind pictures of the windows that are already there.
///
/// macOS lets an app show its window wherever the app likes, and only then can it be put in its tile.
/// The stage covers that moment: it shows the workspace exactly as it was, lets the pictures glide to
/// their new places while the real windows move unseen behind them, and then fades away.
/// Whatever happens, it is gone after `longestCover`.
@MainActor
final class OpeningStage {
    struct Tile: Equatable {
        let token: WindowToken
        let frame: CGRect
    }

    struct Scene: Equatable {
        let workspaceId: WorkspaceDescriptor.ID
        let displayId: CGDirectDisplayID
        let frame: CGRect
        let tiles: [Tile]
    }

    struct Move: Equatable {
        let from: CGRect
        let to: CGRect
    }

    enum Phase: Equatable {
        case idle
        case prepared
        case covering(windowId: Int)
        case moving(windowId: Int)
    }

    /// How long pictures wait for the window of an app that has just been started.
    static let longestWait: Duration = .seconds(5)
    /// The cover never stays longer than this, also when an app never finishes its window.
    static let longestCover: Duration = .milliseconds(600)
    static let glide: TimeInterval = 0.2
    static let fade: TimeInterval = 0.08
    /// A new window starts at this part of its size, as in Hyprland.
    static let startScale: CGFloat = 0.87

    private let picture: @MainActor (WindowToken) async -> CGImage?
    private let makeSurface: @MainActor (Scene, [WindowToken: CGImage]) -> (any OpeningStageSurface)?
    private let sleep: @MainActor (Duration) async throws -> Void

    private(set) var phase = Phase.idle
    private(set) var scene: Scene?
    private var pictures: [WindowToken: CGImage] = [:]
    private var surface: (any OpeningStageSurface)?
    private var capture: Task<Void, Never>?
    private var newPicture: Task<Void, Never>?
    private var limit: Task<Void, Never>?

    init(
        picture: @escaping @MainActor (WindowToken) async -> CGImage?,
        makeSurface: @escaping @MainActor (Scene, [WindowToken: CGImage]) -> (any OpeningStageSurface)?,
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.picture = picture
        self.makeSurface = makeSurface
        self.sleep = sleep
    }

    /// The real windows may jump: nobody sees them.
    var hidesRealWindows: Bool {
        surface != nil
    }

    /// Takes the pictures ahead of time, when an app is starting and has no window yet.
    func prepare(_ scene: Scene) {
        guard surface == nil else { return }
        reset()
        self.scene = scene
        phase = .prepared
        takePictures(of: scene)
        end(after: Self.longestWait)
    }

    /// The window exists but has no place yet. `current` is the workspace as it is now.
    func cover(windowId: Int, current: Scene) {
        guard surface == nil else { return }
        if scene != current { prepare(current) }
        phase = .covering(windowId: windowId)
        end(after: Self.longestCover)
        if !showIfComplete() { takePictures(of: current) }
    }

    /// The layout knows every place: let the pictures glide there. `speed` is the user's animation speed.
    func move(newWindow: WindowToken, to frames: [WindowToken: CGRect], speed: Double) {
        guard case .covering(newWindow.windowId) = phase, let scene, let target = frames[newWindow] else { return }
        guard let surface else {
            // The pictures came too late to hide anything: a plain change is better than a late cover.
            cancel()
            return
        }
        phase = .moving(windowId: newWindow.windowId)
        let moves = scene.tiles.reduce(into: [WindowToken: Move]()) { moves, tile in
            guard let frame = frames[tile.token], frame != tile.frame else { return }
            moves[tile.token] = Move(from: tile.frame, to: frame)
        }
        let duration = Self.glide / max(speed, 0.01)
        surface.glide(moves, newWindow: target, duration: duration) { [weak self] in self?.fadeOut() }
        showNewWindow(newWindow)
    }

    /// Something else happened: the window is no tile, or the user went elsewhere.
    func cancel() {
        surface?.remove(fade: 0)
        surface = nil
        reset()
    }

    func cancel(windowId: Int) {
        switch phase {
        case .covering(windowId),
             .moving(windowId): cancel()
        default: break
        }
    }

    private func fadeOut() {
        surface?.remove(fade: Self.fade)
        surface = nil
        reset()
    }

    private func reset() {
        capture?.cancel()
        capture = nil
        newPicture?.cancel()
        newPicture = nil
        limit?.cancel()
        limit = nil
        pictures.removeAll()
        scene = nil
        phase = .idle
    }

    private func end(after duration: Duration) {
        limit?.cancel()
        limit = Task { [weak self, sleep] in
            guard (try? await sleep(duration)) != nil, !Task.isCancelled else { return }
            self?.cancel()
        }
    }

    private func takePictures(of scene: Scene) {
        guard capture == nil else { return }
        capture = Task { [weak self, picture] in
            for tile in scene.tiles {
                guard let image = await picture(tile.token) else {
                    // Without a picture of every window the cover would show a hole.
                    if !Task.isCancelled { self?.cancel() }
                    return
                }
                guard let self, !Task.isCancelled, self.scene == scene else { return }
                pictures[tile.token] = image
            }
            guard let self, !Task.isCancelled else { return }
            capture = nil
            _ = showIfComplete()
        }
    }

    private func showIfComplete() -> Bool {
        guard case .covering = phase, let scene, surface == nil,
              scene.tiles.allSatisfy({ pictures[$0.token] != nil })
        else { return false }
        surface = makeSurface(scene, pictures)
        if surface == nil { cancel() }
        return surface != nil
    }

    private func showNewWindow(_ token: WindowToken) {
        newPicture = Task { [weak self, picture, sleep] in
            // The app needs a moment to draw itself in its new size.
            guard (try? await sleep(.milliseconds(40))) != nil, !Task.isCancelled,
                  let image = await picture(token), !Task.isCancelled
            else { return }
            self?.surface?.showNewWindow(image)
        }
    }
}

@MainActor
protocol OpeningStageSurface: AnyObject {
    func glide(
        _ moves: [WindowToken: OpeningStage.Move], newWindow: CGRect, duration: TimeInterval,
        completion: @escaping @MainActor () -> Void
    )
    func showNewWindow(_ picture: CGImage)
    func remove(fade: TimeInterval)
}
