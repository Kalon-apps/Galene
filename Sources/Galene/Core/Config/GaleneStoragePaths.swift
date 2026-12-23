// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct GaleneStoragePaths: Equatable {
    let configDirectory: URL
    let stateDirectory: URL

    static var live: GaleneStoragePaths {
        resolve(bundleIdentifier: Bundle.main.bundleIdentifier)
    }

    var diagnosticsDirectory: URL {
        stateDirectory.appendingPathComponent("diagnostics", isDirectory: true)
    }

    static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        bundleIdentifier: String? = nil
    ) -> GaleneStoragePaths {
        let homeDirectory = homeDirectory.standardizedFileURL
        let directoryName = bundleIdentifier == "dev.galene.Galene.dev" ? "galene-dev" : "galene"
        return GaleneStoragePaths(
            configDirectory: directory(
                environmentKey: "XDG_CONFIG_HOME",
                fallbackBase: homeDirectory.appendingPathComponent(".config", isDirectory: true),
                environment: environment,
                directoryName: directoryName
            ),
            stateDirectory: directory(
                environmentKey: "XDG_STATE_HOME",
                fallbackBase: homeDirectory.appendingPathComponent(".local/state", isDirectory: true),
                environment: environment,
                directoryName: directoryName
            )
        )
    }

    private static func directory(
        environmentKey: String,
        fallbackBase: URL,
        environment: [String: String],
        directoryName: String
    ) -> URL {
        baseDirectory(
            environmentKey: environmentKey,
            fallbackBase: fallbackBase,
            environment: environment
        )
        .appendingPathComponent(directoryName, isDirectory: true)
        .standardizedFileURL
    }

    private static func baseDirectory(
        environmentKey: String,
        fallbackBase: URL,
        environment: [String: String]
    ) -> URL {
        guard let path = environment[environmentKey], path.hasPrefix("/") else {
            return fallbackBase.standardizedFileURL
        }

        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }
}
