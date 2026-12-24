// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension DwindleLayoutEngine {
    @discardableResult
    func interactiveResizeRestore() -> Bool {
        guard let resize = interactiveResize,
              let leaf = findNode(for: resize.token, in: resize.workspaceId)
        else { return false }
        var restored = false
        for axis in [resize.horizontal, resize.vertical].compactMap(\.self) {
            var node = leaf.parent
            while let split = node, split.id != axis.splitId { node = split.parent }
            guard let split = node, case let .split(orientation, _) = split.kind, let ratio = axis.originRatio
            else { continue }
            split.kind = .split(orientation: orientation, ratio: ratio)
            restored = true
        }
        interactiveResize?.didChange = false
        return restored
    }
}
