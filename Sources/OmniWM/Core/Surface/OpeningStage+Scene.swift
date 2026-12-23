// SPDX-License-Identifier: GPL-2.0-only

import AppKit

extension OpeningStage.Scene {
    /// More windows than this take too long to picture.
    static let mostTiles = 12

    /// Everything the cover has to show, back to front, read from macOS itself (`windows` is its list,
    /// front to back). Windows without a tile and the icons on the desktop belong to it too: a cover
    /// without them would make them blink. Nil when there is too much to show.
    init?(
        workspaceId: WorkspaceDescriptor.ID, displayId: CGDirectDisplayID, frame: CGRect,
        windows: [[String: Any]], leavingOut newWindow: Int?, ownPid: pid_t,
        toAppKit: (CGRect) -> CGRect
    ) {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        let tiles = windows.reversed().compactMap { window -> OpeningStage.Tile? in
            guard let id = window[kCGWindowNumber as String] as? Int, id != newWindow,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != ownPid,
                  let layer = window[kCGWindowLayer as String] as? Int, (icons ... 0).contains(layer),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            let place = toAppKit(rect)
            let shown = place.intersection(frame)
            // Windows of other workspaces are parked with a sliver at the edge of the screen.
            guard !shown.isNull, shown.width > 4, shown.height > 4 else { return nil }
            return .init(token: WindowToken(pid: pid, windowId: id), frame: place)
        }
        guard tiles.count <= Self.mostTiles else { return nil }
        self.init(workspaceId: workspaceId, displayId: displayId, frame: frame, tiles: tiles)
    }
}
