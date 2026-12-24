// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension MouseEventHandler {
    @discardableResult
    func beginPointerResize() -> Bool {
        guard let controller, state.activeInteractionSource != .heldShortcut,
              !controller.secureInputMonitor.isSecureInputActive
        else { return false }
        let location = controller.currentMouseLocation()
        guard let target = modifierMouseTarget(.heldShortcut, at: location, windowIdUnderPointer: nil),
              beginModifierMouseInteraction(with: target, source: .heldShortcut, at: location)
        else { return false }
        let keys = pointerResizeKeys ?? PointerResizeKeys(operations: pointerResizeKeyOperations)
        pointerResizeKeys = keys
        let hyperHeld = controller.hotkeys.isHyperTriggerActive
        guard controller.layoutRefreshController.startModifierResizeDisplayLink(on: target.monitorId.displayId),
              keys.begin(
                  withoutModifiers: hyperHeld,
                  isStillWanted: { [weak self] in
                      self?.pointerResizeIsCurrent == true
                          && (!hyperHeld || self?.controller?.hotkeys.isHyperTriggerActive == true)
                  },
                  onEnding: { [weak self] in self?.finishPointerResize(restoring: $0 == .restored) }
              )
        else {
            finishPointerResize()
            return false
        }
        state.modifierMouseResize?.hasDisplayLink = true
        state.floatingDrag?.hasDisplayLink = true
        return true
    }

    func finishPointerResize(restoring: Bool = false) {
        guard state.activeInteractionSource == .heldShortcut else { return }
        if state.floatingDrag != nil {
            finishFloatingDrag(restoring: restoring)
        } else {
            if restoring { restoreModifierMouseResize() }
            cancelModifierMouseResize()
        }
    }

    func releasePointerResizeKeys() {
        pointerResizeKeys?.end()
    }

    private var pointerResizeIsCurrent: Bool {
        guard let controller, state.activeInteractionSource == .heldShortcut,
              !controller.secureInputMonitor.isSecureInputActive,
              !systemOverviewProvider(controller.workspaceManager.monitors.map {
                  ScreenCoordinateSpace.toWindowServer(rect: $0.frame)
              })
        else { return false }
        if let drag = state.floatingDrag { return floatingDragIsCurrent(drag) }
        return state.modifierMouseResize.map(modifierMouseResizeTargetIsCurrent) == true
    }

    private func restoreModifierMouseResize() {
        guard let controller, let resize = state.modifierMouseResize, resize.didChange,
              modifierMouseResizeTargetIsCurrent(resize)
        else { return }
        switch resize.layout {
        case .dwindle:
            guard controller.dwindleEngine?.interactiveResizeRestore() == true else { return }
            controller.layoutRefreshController.renderDwindleInteractiveResize(for: resize.workspaceId)
        case .niri:
            guard let start = resize.niriStart, controller.niriEngine?.restoreSizes(from: start) == true
            else { return }
            controller.workspaceManager.withNiriViewportState(for: resize.workspaceId) {
                if $0.activeColumnIndex == start.activeColumnIndex { $0.jumpOffset(to: start.viewOffset) }
            }
            controller.layoutRefreshController.renderInteractiveResize(for: resize.workspaceId)
        }
        state.modifierMouseResize?.didChange = false
        if controller.hasStartedServices {
            controller.layoutRefreshController.requestImmediateRelayout(
                reason: .interactiveGesture, affectedWorkspaceIds: [resize.workspaceId]
            )
        }
    }

    nonisolated static func isSystemOverviewOpen(on displays: [CGRect]) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return isSystemOverviewOpen(in: windows, on: displays)
    }

    nonisolated static func isSystemOverviewOpen(in windows: [[String: Any]], on displays: [CGRect]) -> Bool {
        windows.contains { window in
            guard window[kCGWindowOwnerName as String] as? String == "Dock",
                  let layer = window[kCGWindowLayer as String] as? Int,
                  layer > 0, layer < Int(CGWindowLevelForKey(.dockWindow)),
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return false }
            return displays.contains(frame)
        }
    }
}
