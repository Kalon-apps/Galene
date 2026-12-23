// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Swarnim114

import Foundation

/// `Galene --measure-hidden-copy` runs beside the Galene in use, to measure what it needs at rest. It reads settings and prepares
/// everything, but asks for no permission, takes no shortcut and never looks at or touches a window.
/// Give it folders of its own with XDG_CONFIG_HOME and XDG_STATE_HOME, and settings with `ipc` off.
enum MeasuringRun {
    static func isAsked(arguments: [String] = CommandLine.arguments) -> Bool { arguments.dropFirst().contains("--measure-hidden-copy") }
    static let isOn = isAsked()
}
