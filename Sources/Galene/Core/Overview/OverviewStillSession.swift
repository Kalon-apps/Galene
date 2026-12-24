// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

@MainActor
struct OverviewStillSource {
    var isAvailable: () -> Bool = { ScreenCapturePermissionMonitor.shared.isGranted }
    var window: (WindowToken, OverviewStill.Detail) async -> OverviewStill? = {
        try? await SkyLight.shared.windowStillDeferred(for: $0, detail: $1)
    }

    var wallpaper: (CGDirectDisplayID) async -> CGImage? = {
        try? await SkyLight.shared.sharpWallpaperDeferred(on: $0)
    }

    var sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
}

@MainActor
final class OverviewStillSession {
    static let longestWait: Duration = .milliseconds(80)

    private let source: OverviewStillSource
    private var capture: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var whenReady: (() -> Void)?
    var onWindow: (WindowHandle, OverviewStill) -> Void = { _, _ in }
    var onWallpaper: (CGDirectDisplayID, CGImage) -> Void = { _, _ in }

    var isAvailable: Bool {
        source.isAvailable()
    }

    var isCapturing: Bool {
        capture != nil
    }

    init(source: OverviewStillSource) {
        self.source = source
    }

    isolated deinit {
        cancel()
    }

    func capture(
        screen windows: [WindowHandle],
        as detail: OverviewStill.Detail = .screen,
        on displayIds: [CGDirectDisplayID] = [],
        overview neighbours: [WindowHandle] = [],
        whenReady: @escaping () -> Void = {}
    ) {
        cancel()
        guard isAvailable, !(windows.isEmpty && displayIds.isEmpty && neighbours.isEmpty) else {
            whenReady()
            return
        }
        self.whenReady = whenReady
        capture = Task { [weak self, source] in
            if let first = windows.first { await self?.take(first, detail, from: source) }
            for displayId in displayIds {
                guard !Task.isCancelled, let image = await source.wallpaper(displayId) else { continue }
                if !Task.isCancelled { self?.onWallpaper(displayId, image) }
            }
            for handle in windows.dropFirst() { await self?.take(handle, detail, from: source) }
            guard !Task.isCancelled else { return }
            self?.finishWaiting()
            for handle in neighbours { await self?.take(handle, .overview, from: source) }
            if !Task.isCancelled { self?.capture = nil }
        }
        deadline = Task { [weak self, source] in
            await source.sleep(Self.longestWait)
            if !Task.isCancelled { self?.finishWaiting() }
        }
    }

    func cancel() {
        capture?.cancel()
        capture = nil
        deadline?.cancel()
        deadline = nil
        whenReady = nil
    }

    private func take(_ handle: WindowHandle, _ detail: OverviewStill.Detail, from source: OverviewStillSource) async {
        guard !Task.isCancelled, let still = await source.window(handle.id, detail), !Task.isCancelled else { return }
        onWindow(handle, still)
    }

    private func finishWaiting() {
        deadline?.cancel()
        deadline = nil
        let ready = whenReady
        whenReady = nil
        ready?()
    }
}
