// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

extension View {
    func galeneGlassEffect<S: Shape>(in shape: S) -> some View {
        glassEffect(.regular, in: shape)
    }
}
