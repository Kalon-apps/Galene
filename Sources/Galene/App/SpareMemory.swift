// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Swarnim114

import Foundation

/// Memory that is free again goes back to macOS at once instead of being kept in case it is needed soon. Many of macOS's
/// own helpers run like this. It is a word in the environment, which is read before the first line of a program.
public enum SpareMemory {
    static let word = "MallocSpaceEfficient"

    /// Galene starts once more in its own place, with the same process number and arguments, and then takes the word away,
    /// so that the programs it starts begin as they always did. Call it before anything else.
    public static func giveBack() {
        if getenv(word) != nil {
            unsetenv(word)
        } else if let program = Bundle.main.executablePath {
            setenv(word, "1", 1)
            execv(program, CommandLine.unsafeArgv)
            unsetenv(word)
        }
    }
}
