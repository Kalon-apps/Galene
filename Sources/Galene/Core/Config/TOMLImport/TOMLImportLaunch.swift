// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct TOMLImportNotice: Equatable {
    let message: String
    let file: URL
}

struct TOMLImportOutcome: Equatable {
    var settingsFailure: String?
    var notice: TOMLImportNotice?
}

@MainActor
enum TOMLImportLaunch {
    typealias Converter = (Data) throws -> (source: Data, report: TOMLImportReport)

    private enum FileResult {
        case converted(TOMLImportReport)
        case failed(String)
    }

    static func loadSettings(configDirectory: URL, runtimeState: RuntimeStateStore) -> SettingsStore {
        let outcome = run(configDirectory: configDirectory)
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(
                directory: configDirectory,
                tomlImportFailure: outcome.settingsFailure
            ),
            runtimeState: runtimeState
        )
        settings.tomlImportNotice = outcome.notice
        return settings
    }

    static func run(
        configDirectory: URL,
        monitorProvider: @escaping () -> [Monitor] = Monitor.current
    ) -> TOMLImportOutcome {
        run(configDirectory: configDirectory) {
            try SettingsTOMLImport.convert($0, monitorProvider: monitorProvider)
        }
    }

    static func run(configDirectory: URL, settings: Converter) -> TOMLImportOutcome {
        let luau = configDirectory.appendingPathComponent(SettingsFilePersistence.fileName)
        let toml = configDirectory.appendingPathComponent("settings.toml")
        switch importFile(toml, into: luau, settings) {
        case let .converted(report)?:
            let message = summary(of: report, from: "settings.toml", to: SettingsFilePersistence.fileName)
            return TOMLImportOutcome(notice: TOMLImportNotice(message: message, file: luau))
        case let .failed(reason)?:
            return TOMLImportOutcome(settingsFailure: reason)
        case nil:
            return TOMLImportOutcome()
        }
    }

    private static func importFile(_ toml: URL, into luau: URL, _ convert: Converter) -> FileResult? {
        guard (try? SettingsFileAccess.fileFingerprint(at: luau, followingLinks: false)) == nil,
              FileManager.default.fileExists(atPath: toml.path) else { return nil }
        do {
            let contents = try SettingsFileAccess.readContents(at: toml, maximumBytes: ConfigScriptLoader.sourceLimit)
            let converted = try convert(contents.data)
            do {
                try SettingsFileAccess.createAtomically(converted.source, at: luau)
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                return nil
            }
            return .converted(converted.report)
        } catch {
            Log.config.error("Failed to convert \(toml.path): \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    private static func summary(of report: TOMLImportReport, from toml: String, to luau: String) -> String {
        var lines = ["Galene converted \(toml) to \(luau). The TOML file is unchanged and is no longer read."]
        for (title, entries) in [
            ("Carried over in a new form:", report.changed),
            ("No longer supported, so left out:", report.retired),
            ("Not recognized, so left out:", report.unknown),
            ("Needs your attention:", report.unresolved)
        ] where !entries.isEmpty {
            lines.append(title)
            lines += entries.map { "• \($0)" }
        }
        return lines.joined(separator: "\n")
    }
}
