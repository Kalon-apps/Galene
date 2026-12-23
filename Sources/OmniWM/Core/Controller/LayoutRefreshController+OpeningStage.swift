// SPDX-License-Identifier: GPL-2.0-only

import AppKit

private struct Picture: @unchecked Sendable {
    let image: CGImage?
}

/// Tells the opening stage when an app starts, when its window appears and where that window belongs.
extension LayoutRefreshController {
    func makeOpeningStage() -> OpeningStage {
        OpeningStage(system: .init(
            pictures: { [weak self] scene in
                guard let scale = self?.monitor(of: scene)?.backingScale,
                      let capture = SkyLight.shared.screenCapture() else { return nil }
                return OpeningStage.Pictures(of: scene, scale: scale, capture: capture)
            },
            arrivals: { Self.arrivals($0) },
            picture: { token in
                // As fast as it gets: the movement waits for it.
                guard let id = UInt32(exactly: token.windowId), let capture = SkyLight.shared.screenCapture() else { return nil }
                return await Task.detached(priority: .high) { Picture(image: capture([id])) }.value.image
            },
            inPlace: { Self.areInPlace($0) },
            makeSurface: { [weak self] scene, pictures in
                guard let self, let controller, let scale = monitor(of: scene)?.backingScale else { return nil }
                return OpeningStagePanel(
                    scene: scene, pictures: pictures, scale: scale, registry: controller.ownedWindowRegistry
                )
            }
        ))
    }

    private func monitor(of scene: OpeningStage.Scene) -> Monitor? {
        controller?.workspaceManager.monitors.first { $0.displayId == scene.displayId }
    }

    private static func arrivals(_ places: [WindowToken: CGRect]) -> [WindowToken: OpeningStage.Arrival] {
        let ids = places.keys.compactMap { UInt32(exactly: $0.windowId) }
        let known = SkyLight.shared.queryWindowBounds(ids)
        let capture = SkyLight.shared.screenCapture()
        return places.reduce(into: [:]) { arrivals, place in
            let id = UInt32(exactly: place.key.windowId)
            arrivals[place.key] = .init(
                picture: id.flatMap { capture?([$0]) },
                from: id.flatMap { known[$0] }.map { ScreenCoordinateSpace.toAppKit(rect: $0) }, to: place.value
            )
        }
    }

    /// Called just before the window is asked to close.
    func windowWillClose(_ windowId: Int) {
        guard showsOpeningStage, let scene = currentOpeningScene() else { return }
        openingStage.close(windowId: windowId, current: scene)
    }

    func windowIsGone(_ token: WindowToken) {
        openingStage.closed(token, speed: openingSpeed)
    }

    /// Nil when animations are off.
    private var openingSpeed: Double? {
        guard let policy = controller?.motionPolicy, policy.animationsEnabled else { return nil }
        return policy.animationSpeed
    }

    private static func areInPlace(_ frames: [WindowToken: CGRect]) -> Bool {
        let known = SkyLight.shared.queryWindowBounds(frames.keys.compactMap { UInt32(exactly: $0.windowId) })
        return frames.allSatisfy { token, frame in
            guard let id = UInt32(exactly: token.windowId), let bounds = known[id] else { return true }
            let now = ScreenCoordinateSpace.toAppKit(rect: bounds)
            return abs(now.minX - frame.minX) <= 2 && abs(now.minY - frame.minY) <= 2
                && abs(now.width - frame.width) <= 2 && abs(now.height - frame.height) <= 2
        }
    }

    private var showsOpeningStage: Bool {
        guard let controller, layoutState.hasCompletedInitialRefresh else { return false }
        return ScreenCapturePermissionMonitor.shared.isGranted
            && !controller.isOverviewOpen()
            && !controller.isLockScreenActive
            && !workspaceSwipe.hasPresentation
    }

    func appIsStarting(pid: pid_t) {
        guard showsOpeningStage, NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
        else { return }
        openingStage.prepare { [weak self] in
            guard let self, showsOpeningStage else { return nil }
            return currentOpeningScene()
        }
    }

    func newWindowAppeared(_ window: WindowServerInfo) {
        guard showsOpeningStage, window.level == 0,
              window.frame.width >= 200, window.frame.height >= 150,
              controller?.workspaceManager.entry(forWindowId: Int(window.id)) == nil,
              NSRunningApplication(processIdentifier: pid_t(window.pid))?.activationPolicy == .regular,
              let scene = currentOpeningScene(leavingOut: Int(window.id))
        else { return }
        openingStage.cover(
            WindowToken(pid: pid_t(window.pid), windowId: Int(window.id)),
            at: ScreenCoordinateSpace.toAppKit(rect: window.frame), current: scene, shown: openingSpeed != nil
        )
    }

    /// Called after a new window became known: only tiles of the covered workspace are animated.
    func newWindowIsKnown(_ entry: WindowState) {
        guard entry.mode == .tiling, entry.workspaceId == openingStage.scene?.workspaceId else {
            openingStage.cancel(windowId: entry.windowId)
            return
        }
    }

    /// Called before the real windows are told to move.
    func openingStageFollows(_ plan: WorkspaceLayoutPlan) {
        if openingStage.phase == .awaiting, controller?.activeWorkspace()?.id != openingStage.scene?.workspaceId {
            openingStage.cancel()
        }
        guard let controller, !plan.isAnimationTick, !plan.isSlideInFlight, !plan.isInteractiveMove,
              !plan.isInteractiveResize, !plan.diff.frameChanges.isEmpty
        else { return }
        if openingStage.hidesRealWindows {
            guard plan.workspaceId == openingStage.scene?.workspaceId else { return }
            // While a new window waits for its place, other changes of the layout wait with it.
            switch openingStage.phase {
            case let .covering(windowId):
                guard plan.diff.frameChanges.contains(where: { $0.token.windowId == windowId }) else { return }
            case .closing: return
            default: break
            }
        } else {
            guard plan.dwindleAnimationTargetDisposition != nil, coversRearranging(plan.workspaceId) else { return }
        }
        openingStage.move(openingChange(for: plan, controller: controller)) { [weak self] in
            self?.currentOpeningScene()
        }
    }

    private func openingChange(for plan: WorkspaceLayoutPlan, controller: WMController) -> OpeningStage.Change {
        var change = OpeningStage.Change(frames: [:], speed: openingSpeed)
        for moved in plan.diff.frameChanges { change.frames[moved.token] = moved.applicationFrame }
        for case let .hide(token, side) in plan.diff.visibilityChanges {
            guard let tile = openingStage.scene?.tiles.first(where: { $0.token == token }) else { continue }
            let edge = side == .left ? plan.monitor.frame.minX - tile.frame.width : plan.monitor.frame.maxX
            change.frames[token] = CGRect(origin: CGPoint(x: edge, y: tile.frame.minY), size: tile.frame.size)
        }
        change.leaving = Set(controller.workspaceManager.allEntries().filter {
            $0.workspaceId != plan.workspaceId
        }.map(\.token))
        return change
    }

    /// Dragging with the mouse shows the real windows all the time.
    private func coversRearranging(_ workspaceId: WorkspaceDescriptor.ID) -> Bool {
        showsOpeningStage && controller?.activeWorkspace()?.id == workspaceId && NSEvent.pressedMouseButtons == 0
    }

    /// While the stage hides them, the real windows go straight to their places.
    var layoutMotion: MotionSnapshot {
        if openingStage.hidesRealWindows { return .disabled }
        return controller?.motionPolicy.snapshot() ?? .enabled
    }

    func rearrangingMotion(in workspaceId: WorkspaceDescriptor.ID) -> MotionSnapshot {
        coversRearranging(workspaceId) ? .disabled : layoutMotion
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
