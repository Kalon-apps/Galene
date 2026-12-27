// SPDX-License-Identifier: GPL-2.0-only

import Foundation

/// What other programs read and write about the apps that are kept running.
struct KeepRunningFiles {
    /// The list, one bundle identifier per line. Kalon reads it: Galene cannot open itself again.
    let list: URL
    let ends: URL
    /// `touch` on this file is how an installer asks for quiet. It has to work before Galene ever ran, so it is not in a folder of its own.
    let pause: URL

    init(stateDirectory: URL, cachesDirectory: URL = URL.cachesDirectory) {
        list = stateDirectory.appendingPathComponent("keep-running")
        ends = stateDirectory.appendingPathComponent("keep-running-ends.json")
        pause = cachesDirectory.appendingPathComponent("keep-running-paused")
    }

    func write(list apps: [String]) {
        let text = Data(apps.map { $0 + "\n" }.joined().utf8)
        if (try? Data(contentsOf: list)) != text { write(text, to: list) }
    }

    var recentEnds: [String: [Date]] {
        (try? JSONDecoder().decode([String: [Date]].self, from: Data(contentsOf: ends))) ?? [:]
    }

    func write(recentEnds: [String: [Date]]) {
        if let data = try? JSONEncoder().encode(recentEnds) { write(data, to: ends) }
    }

    var pauseBegan: Date? {
        try? FileManager.default.attributesOfItem(atPath: pause.path)[.modificationDate] as? Date
    }

    private func write(_ data: Data, to file: URL) {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try data.write(to: file, options: .atomic)
        } catch {
            Log.config.error("Failed to save \(file.path): \(error.localizedDescription)")
        }
    }
}
