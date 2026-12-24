// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

enum ConfigAuthoringFiles {
    static let definitionsFileName = "galene-config.d.luau"

    static func definitionsURL(resources: URL? = Bundle.main.resourceURL) -> URL? {
        Bundle.galeneResource(named: "galene-config.d", withExtension: "luau", resources: resources)
    }

    static func install(in directory: URL) {
        let destination = directory.appendingPathComponent(definitionsFileName)
        guard let source = definitionsURL() else {
            Log.config.error("The bundled galene-config.d.luau type definitions are missing")
            return
        }
        do {
            let contents = try Data(contentsOf: source)
            guard try needsUpdate(destination, to: contents) else { return }
            try SettingsFileAccess.ensureDirectoryExists(at: directory)
            try contents.write(to: destination, options: .atomic)
        } catch {
            Log.config.error("Failed to update \(destination.path): \(error.localizedDescription)")
        }
    }

    private static func needsUpdate(_ destination: URL, to contents: Data) throws -> Bool {
        do {
            return try SettingsFileAccess.readContents(at: destination, maximumBytes: contents.count).data != contents
        } catch let error as POSIXError where error.code == .ENOENT || error.code == .EFBIG {
            return true
        }
    }
}
