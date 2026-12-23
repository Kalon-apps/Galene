// SPDX-License-Identifier: GPL-2.0-only

import AppKit

extension OpeningStage.Scene {
    /// More windows than this take too long to picture.
    static let mostTiles = 12
    /// How far the shadow of a window can be seen.
    static let shadowReach: CGFloat = 24

    /// Everything the cover has to show, back to front, read from macOS itself (`windows` is its list,
    /// front to back). Windows without a tile and the icons on the desktop belong to it too: a cover
    /// without them would make them blink. Nil when there is too much to show.
    init?(
        workspaceId: WorkspaceDescriptor.ID, displayId: CGDirectDisplayID, frame: CGRect,
        windows: [[String: Any]], leavingOut newWindow: Int?, ownPid: pid_t,
        toAppKit: (CGRect) -> CGRect
    ) {
        let wallpaper = Int(CGWindowLevelForKey(.desktopWindow)) - 1
        var backdrop: [UInt32] = []
        var tiles: [OpeningStage.Tile] = [], parked: [CGRect] = []
        for window in windows.reversed() {
            guard let id = window[kCGWindowNumber as String] as? Int, id != newWindow,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != ownPid,
                  let layer = window[kCGWindowLayer as String] as? Int, (wallpaper ... 0).contains(layer),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  // It lists strips of its own, of which there is no picture.
                  window[kCGWindowOwnerName as String] as? String != "Window Server",
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds)
            else { continue }
            let place = toAppKit(rect)
            let shown = place.intersection(frame)
            // Windows of other workspaces are parked with a sliver at the edge of the screen.
            guard !shown.isNull, shown.width > 4, shown.height > 4 else {
                if layer == 0, place.insetBy(dx: -Self.shadowReach, dy: -Self.shadowReach).intersects(frame) { parked.append(place) }
                continue
            }
            if layer <= Int(CGWindowLevelForKey(.desktopIconWindow)) {
                backdrop.append(UInt32(id))
            } else {
                tiles.append(.init(token: WindowToken(pid: pid, windowId: id), frame: place))
            }
        }
        guard tiles.count <= Self.mostTiles else { return nil }
        self.init(workspaceId: workspaceId, displayId: displayId, frame: frame, backdrop: backdrop, tiles: tiles, parked: parked)
    }

    /// The windows that can be cut out of one picture of them all: whole on this screen, with nothing in front.
    var tilesInTheOpen: [OpeningStage.Tile] {
        tiles.enumerated().filter { index, tile in
            frame.contains(tile.frame) && !tiles[(index + 1)...].contains { $0.frame.intersects(tile.frame) }
        }.map(\.element)
    }
}
