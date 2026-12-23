// SPDX-License-Identifier: GPL-2.0-only

import AppKit

/// Tells the opening stage when an app starts, when its window appears and where that window belongs.
extension LayoutRefreshController {
    func makeOpeningStage() -> OpeningStage {
        let wallpaper = WorkspaceSwipeBackdrop()
        return OpeningStage(
            picture: { try? await SkyLight.shared.windowPictureDeferred(for: $0) },
            makeSurface: { [weak self] scene, pictures in
                guard let controller = self?.controller,
                      let monitor = controller.workspaceManager.monitors.first(where: { $0.displayId == scene.displayId }),
                      let image = wallpaper.image(for: monitor)
                else { return nil }
                defer { wallpaper.clear() }
                return OpeningStagePanel(
                    scene: scene, wallpaper: image, pictures: pictures, scale: monitor.backingScale,
                    registry: controller.ownedWindowRegistry
                )
            }
        )
    }

    /// The user's "animations" switch decides, as for every other movement.
    private var showsOpeningStage: Bool {
        guard let controller, layoutState.hasCompletedInitialRefresh else { return false }
        return controller.motionPolicy.animationsEnabled
            && ScreenCapturePermissionMonitor.shared.isGranted
            && !controller.isOverviewOpen()
            && !controller.isLockScreenActive
            && !workspaceSwipe.hasPresentation
    }

    func appIsStarting(pid: pid_t) {
        guard showsOpeningStage,
              NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular,
              let scene = currentOpeningScene()
        else { return }
        openingStage.prepare(scene)
    }

    func newWindowAppeared(_ window: WindowServerInfo) {
        guard showsOpeningStage, window.level == 0,
              window.frame.width >= 200, window.frame.height >= 150,
              controller?.workspaceManager.entry(forWindowId: Int(window.id)) == nil,
              NSRunningApplication(processIdentifier: pid_t(window.pid))?.activationPolicy == .regular,
              let scene = currentOpeningScene(leavingOut: Int(window.id))
        else { return }
        openingStage.cover(windowId: Int(window.id), current: scene)
    }

    /// Called after a new window became known: only tiles of the covered workspace are animated.
    func newWindowIsKnown(_ entry: WindowState) {
        guard entry.mode == .tiling, entry.workspaceId == openingStage.scene?.workspaceId else {
            openingStage.cancel(windowId: entry.windowId)
            return
        }
    }

    func openingStageFollows(_ plan: WorkspaceLayoutPlan) {
        guard case let .covering(windowId) = openingStage.phase,
              plan.workspaceId == openingStage.scene?.workspaceId,
              let newWindow = plan.diff.frameChanges.first(where: { $0.token.windowId == windowId })?.token
        else { return }
        var frames: [WindowToken: CGRect] = [:]
        for change in plan.diff.frameChanges { frames[change.token] = change.applicationFrame }
        for case let .hide(token, side) in plan.diff.visibilityChanges {
            guard let tile = openingStage.scene?.tiles.first(where: { $0.token == token }) else { continue }
            let edge = side == .left ? plan.monitor.frame.minX - tile.frame.width : plan.monitor.frame.maxX
            frames[token] = CGRect(origin: CGPoint(x: edge, y: tile.frame.minY), size: tile.frame.size)
        }
        openingStage.move(
            newWindow: newWindow, to: frames, speed: controller?.motionPolicy.animationSpeed ?? 1
        )
    }

    /// While the stage hides them, the real windows go straight to their places.
    var layoutMotion: MotionSnapshot {
        if case .covering = openingStage.phase, openingStage.hidesRealWindows { return .disabled }
        return controller?.motionPolicy.snapshot() ?? .enabled
    }

    private func currentOpeningScene(leavingOut newWindow: Int? = nil) -> OpeningStage.Scene? {
        guard let controller, let workspace = controller.activeWorkspace(),
              let monitor = controller.workspaceManager.monitor(for: workspace.id),
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        return OpeningStage.Scene(
            workspaceId: workspace.id, displayId: monitor.displayId, frame: monitor.frame,
            windows: windows, leavingOut: newWindow, ownPid: ProcessInfo.processInfo.processIdentifier,
            toAppKit: { ScreenCoordinateSpace.toAppKit(rect: $0) }
        )
    }
}
