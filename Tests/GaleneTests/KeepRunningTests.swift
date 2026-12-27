// SPDX-License-Identifier: GPL-2.0-only

@testable import Galene
import XCTest

@MainActor
final class KeepRunningTests: XCTestCase {
    /// A Mac with one app, that behaves as told; `everyStep` runs with every wait.
    @MainActor
    private final class Mac {
        static let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let app = KeepRunning.App(
            bundleId: "org.example.App", name: "Example", url: URL(fileURLWithPath: "/Applications/Example.app")
        )
        var listed = true
        var running = false
        var whole = true
        var there = true
        var opens = true
        var pauseBegan: Date?
        var memory: [String: [Date]] = [:]
        var events: [String] = []
        var now = Mac.start
        var everyStep: (@MainActor (Mac) -> Void)?
        lazy var keeper = makeKeeper()

        var elapsed: TimeInterval { now.timeIntervalSince(Self.start) }

        func makeKeeper() -> KeepRunning {
            let keeper = KeepRunning(system: .init(
                isListed: { [unowned self] in listed && $0.lowercased() == app.bundleId.lowercased() },
                isRunning: { [unowned self] _ in running },
                isWhole: { [unowned self] _ in whole },
                isThere: { [unowned self] _ in there },
                open: { [unowned self] url in
                    XCTAssertEqual(url, app.url)
                    guard opens else { throw CocoaError(.fileNoSuchFile) }
                    events.append("open")
                    running = true
                },
                tell: { [unowned self] _, trouble in
                    switch trouble {
                    case .endsTooOften: events.append("tell: too often")
                    case .incomplete: events.append("tell: incomplete")
                    case .notOpened: events.append("tell: not opened")
                    }
                },
                pauseBegan: { [unowned self] in pauseBegan },
                recentEnds: { [unowned self] in memory },
                keepRecentEnds: { [unowned self] in memory = $0 },
                now: { [unowned self] in now },
                sleep: { [unowned self] duration in
                    now += duration / .seconds(1)
                    everyStep?(self)
                    await Task.yield()
                }
            ))
            keeper.began(app)
            return keeper
        }

        func end() async {
            running = false
            keeper.ended(app.bundleId)
            await keeper.waits[app.bundleId.lowercased()]?.value
        }
    }

    func testAnAppThatEndsIsOpenedAgainAfterAFewSeconds() async {
        let mac = Mac()
        await mac.end()
        XCTAssertEqual(mac.events, ["open"])
        XCTAssertEqual(mac.elapsed, 3)
    }

    func testAnAppThatIsNotOnTheListStaysClosed() async {
        let mac = Mac()
        mac.listed = false
        await mac.end()
        XCTAssertEqual(mac.events, [])
    }

    func testAnAppThatIsTakenOffTheListMeanwhileStaysClosed() async {
        let mac = Mac()
        mac.everyStep = { $0.listed = false }
        await mac.end()
        XCTAssertEqual(mac.events, [])
    }

    /// Also a helper of the same app that ends while the app goes on.
    func testAnAppThatRunsAgainIsNotOpenedTwice() async {
        let mac = Mac()
        mac.everyStep = { $0.running = true }
        await mac.end()
        XCTAssertEqual(mac.events, [])
        XCTAssertEqual(mac.memory, [:], "that was no end")
    }

    func testAnAppThatWasNeverSeenRunningIsLeftAlone() async {
        let mac = Mac()
        mac.keeper.ended("org.example.Other")
        await mac.keeper.waits["org.example.other"]?.value
        XCTAssertEqual(mac.events, [])
    }

    func testAnUnfinishedCopyIsNotOpenedUntilItIsWhole() async {
        let mac = Mac()
        mac.whole = false
        mac.everyStep = { if $0.elapsed >= 20 { $0.whole = true } }
        await mac.end()
        XCTAssertEqual(mac.events, ["open"])
        XCTAssertEqual(mac.elapsed, 23)
    }

    func testAnAppThatIsGoneIsForgottenQuietly() async {
        let mac = Mac()
        mac.whole = false
        mac.there = false
        await mac.end()
        XCTAssertEqual(mac.events, [])
        XCTAssertLessThan(mac.elapsed, 180)
    }

    func testAnAppThatStaysIncompleteIsReportedOnce() async {
        let mac = Mac()
        mac.whole = false
        await mac.end()
        XCTAssertEqual(mac.events, ["tell: incomplete"])
    }

    func testAPauseHoldsUntilItIsOver() async {
        let mac = Mac()
        mac.pauseBegan = Mac.start - 20
        await mac.end()
        XCTAssertEqual(mac.events, ["open"])
        XCTAssertEqual(mac.elapsed, 100)
    }

    func testAnInstallerThatOpensTheAppItselfIsNotDisturbed() async {
        let mac = Mac()
        mac.pauseBegan = Mac.start
        mac.everyStep = { if $0.elapsed > 100 { $0.running = true } }
        await mac.end()
        XCTAssertEqual(mac.events, [])
    }

    /// The check of a large app takes a moment, and an installer may begin just then.
    func testAPauseThatBeginsDuringTheCheckCounts() async {
        let mac = Mac()
        var checks = 0
        let keeper = KeepRunning(system: .init(
            isListed: { _ in true }, isRunning: { _ in mac.running },
            isWhole: { _ in
                checks += 1
                if checks == 1 { mac.pauseBegan = mac.now }
                return true
            },
            isThere: { _ in true }, open: { _ in mac.events.append("open at \(Int(mac.elapsed))") }, tell: { _, _ in },
            pauseBegan: { mac.pauseBegan }, recentEnds: { [:] }, keepRecentEnds: { _ in },
            now: { mac.now }, sleep: { mac.now += $0 / .seconds(1) }
        ))
        keeper.began(mac.app)
        keeper.ended(mac.app.bundleId)
        await keeper.waits[mac.app.bundleId.lowercased()]?.value
        XCTAssertEqual(mac.events, ["open at 123"])
    }

    func testAForgottenPauseEndsByItself() {
        let now = Mac.start
        XCTAssertNil(KeepRunning.pauseLeft(began: nil, now: now))
        XCTAssertEqual(KeepRunning.pauseLeft(began: now, now: now), .seconds(120))
        XCTAssertEqual(KeepRunning.pauseLeft(began: now - 119, now: now), .seconds(1))
        XCTAssertNil(KeepRunning.pauseLeft(began: now - 120, now: now))
        XCTAssertNil(KeepRunning.pauseLeft(began: now + 86400, now: now), "a date far ahead would never end")
    }

    func testThreeEndsWithinAMinuteAreEnough() async {
        let mac = Mac()
        for _ in 0 ..< 3 { await mac.end() }
        XCTAssertEqual(mac.events, ["open", "open", "tell: too often"])
        mac.now += 1
        await mac.end()
        XCTAssertEqual(mac.events, ["open", "open", "tell: too often"], "told once")
    }

    func testAnAppThatEndsNowAndThenIsAlwaysOpenedAgain() async {
        let mac = Mac()
        for _ in 0 ..< 5 {
            await mac.end()
            mac.now += 40
        }
        XCTAssertEqual(mac.events, Array(repeating: "open", count: 5))
    }

    /// After giving up, the person opens it. Later it is kept again like before.
    func testGivingUpIsNotForEver() async {
        let mac = Mac()
        for _ in 0 ..< 3 { await mac.end() }
        mac.now += 300
        await mac.end()
        XCTAssertEqual(mac.events, ["open", "open", "tell: too often", "open"])
    }

    /// Two programs that open each other again could go round for ever if each new copy began to count at one.
    func testTheCountOutlivesTheProgramThatCounts() async {
        let mac = Mac()
        for _ in 0 ..< 3 {
            mac.keeper = mac.makeKeeper()
            await mac.end()
        }
        XCTAssertEqual(mac.events, ["open", "open", "tell: too often"])
    }

    func testMacOSRefusingToOpenItIsReported() async {
        let mac = Mac()
        mac.opens = false
        await mac.end()
        XCTAssertEqual(mac.events, ["tell: not opened"])
    }
}

final class KeepRunningFilesTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("keep-running-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private var files: KeepRunningFiles {
        KeepRunningFiles(stateDirectory: folder.appendingPathComponent("state"), cachesDirectory: folder)
    }

    @MainActor
    func testTheListIsOneIdentifierPerLineAndFollowsTheSettings() throws {
        let settings = KeepRunningSettings()
        let service = KeepRunningService(settings: settings, files: files, ownBundleId: "dev.galene.Galene") { _, _ in }
        func list() throws -> String { try String(contentsOf: files.list, encoding: .utf8) }
        XCTAssertEqual(try list(), "dev.galene.Galene\ndev.thyra.Thyra\ndev.kalon.Kalon\n")
        settings.apps = ["dev.galene.Galene"]
        XCTAssertEqual(try list(), "dev.galene.Galene\n")
        settings.apply(.init(apps: []))
        XCTAssertEqual(try list(), "")
        withExtendedLifetime(service) {}
    }

    func testTheCountIsKeptInAFile() {
        XCTAssertEqual(files.recentEnds, [:])
        let ends = ["org.example.app": [Date(timeIntervalSinceReferenceDate: 5)]]
        files.write(recentEnds: ends)
        XCTAssertEqual(files.recentEnds, ends)
    }

    @MainActor
    func testTouchingTheFileIsAPause() throws {
        XCTAssertNil(files.pauseBegan)
        XCTAssertEqual(files.pause.lastPathComponent, "keep-running-paused")
        try Data().write(to: files.pause)
        XCTAssertNotNil(KeepRunning.pauseLeft(began: files.pauseBegan, now: Date()))
        let earlier = Date() - 600
        try FileManager.default.setAttributes([.modificationDate: earlier], ofItemAtPath: files.pause.path)
        XCTAssertNil(KeepRunning.pauseLeft(began: files.pauseBegan, now: Date()))
    }

    @MainActor
    func testAHalfCopiedAppIsNotWhole() throws {
        let app = folder.appendingPathComponent("Example.app")
        let contents = app.appendingPathComponent("Contents")
        let program = contents.appendingPathComponent("MacOS/Example")
        let resource = contents.appendingPathComponent("Resources/words.txt")
        for file in [program, resource] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: program)
        try Data("words".utf8).write(to: resource)
        let info: NSDictionary = [
            "CFBundleIdentifier": "org.example.app", "CFBundleExecutable": "Example", "CFBundlePackageType": "APPL"
        ]
        try info.write(to: contents.appendingPathComponent("Info.plist"))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["-s", "-", "-f", app.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run()
        sign.waitUntilExit()
        XCTAssertEqual(sign.terminationStatus, 0)
        XCTAssertTrue(KeepRunning.System.isWhole(app))

        for part in ["Contents/Resources/words.txt", "Contents/_CodeSignature", "Contents/MacOS/Example", "Contents"] {
            let copy = folder.appendingPathComponent("Copy.app")
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: app, to: copy)
            XCTAssertTrue(KeepRunning.System.isWhole(copy))
            try FileManager.default.removeItem(at: copy.appendingPathComponent(part))
            XCTAssertFalse(KeepRunning.System.isWhole(copy), "without \(part)")
        }
        XCTAssertFalse(KeepRunning.System.isWhole(folder.appendingPathComponent("Missing.app")))
    }

    @MainActor
    func testAnAppIsAddedOnceAndByItsIdentifier() throws {
        let app = folder.appendingPathComponent("Example.app")
        try FileManager.default.createDirectory(
            at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true
        )
        let info: NSDictionary = ["CFBundleIdentifier": "org.example.app"]
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        XCTAssertEqual(KeptAppInfo.adding([app, app], to: ["a"]), ["a", "org.example.app"])
        XCTAssertEqual(KeptAppInfo.adding([app], to: ["ORG.example.app"]), ["ORG.example.app"])
        XCTAssertEqual(KeptAppInfo.adding([folder], to: ["a"]), ["a"])
    }
}
