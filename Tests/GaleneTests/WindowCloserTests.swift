// SPDX-License-Identifier: GPL-2.0-only

@testable import Galene
import XCTest

@MainActor
final class WindowCloserTests: XCTestCase {
    /// An app that behaves as told; `everyStep` runs with every step of the clock.
    @MainActor
    private final class App {
        var windows: Set<Int> = [1]
        var minimized: Set<Int> = []
        /// Closed, while Galene still keeps their place.
        var expected: Set<Int> = []
        /// Listed by the app, but neither on the screen nor in the Dock.
        var helpers: Set<Int> = []
        var background = false
        /// On the list "Always Keep Running".
        var kept = false
        /// Sheets and dialogs that hold up another window of the app.
        var questions: Set<Int> = []
        var press = WindowCloser.Press.pressed
        var closes = true
        var quits = true
        var running = true
        var events: [String] = []
        var elapsed = Duration.zero
        var everyStep: (@MainActor (App) -> Void)?
        var onClose: (@MainActor (App) -> Void)?

        lazy var closer = makeCloser()

        private func makeCloser() -> WindowCloser { WindowCloser(system: .init(
            pressClose: { [unowned self] target in
                events.append("close")
                onClose?(self)
                if press == .pressed, closes, let id = target.windowId { windows.remove(id) }
                return press
            },
            openWindows: { [unowned self] _ in windows.union(expected) },
            shownWindows: { [unowned self] _ in windows },
            askToQuit: { [unowned self] _ in
                events.append("ask")
                if quits { running = false }
            },
            force: { [unowned self] _ in
                events.append("force")
                running = false
            },
            isRunning: { [unowned self] _ in running },
            now: { [unowned self] in elapsed },
            sleep: { [unowned self] duration in
                elapsed += duration
                everyStep?(self)
                await Task.yield()
            },
            minimizedWindows: { [unowned self] _, shown in
                WindowCloser.System.firstMinimized(
                    of: windows.union(minimized).union(helpers).map { (id: $0, window: $0) }, besides: shown
                ) { minimized.contains($0) }
            },
            questions: { [unowned self] _ in questions },
            isBackground: { [unowned self] _ in background },
            isKept: { [unowned self] _ in kept }
        )) }

        @discardableResult
        func optionQ(bundleId: String? = "org.example.app", window: Int? = 1, pid: pid_t = 4242) async -> Bool {
            let result = closer.close(.init(pid: pid, bundleId: bundleId, windowId: window))
            await closer.running[pid]?.value
            return result
        }
    }

    func testTheLastWindowEndsTheApp() async {
        let app = App()
        let done = await app.optionQ()
        XCTAssertTrue(done)
        XCTAssertEqual(app.events, ["close", "ask"])
    }

    func testOtherWindowsKeepTheAppAlive() async {
        let app = App()
        app.windows = [1, 2]
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertEqual(app.windows, [2])
        XCTAssertTrue(app.running)
    }

    /// Nobody sees it any more, and it may still be storing something.
    func testAnAppThatIsStillFinishingGetsAFewSeconds() async {
        let app = App()
        app.quits = false
        app.everyStep = { if $0.elapsed == .seconds(4) { $0.running = false } }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask"])
        XCTAssertEqual(app.elapsed, .seconds(4))
    }

    /// Galene's own memory of a window must not cut off an app that is storing something.
    func testAWindowThatIsGoneFromTheScreenGetsNobodyKilled() async {
        let app = App()
        app.expected = [1]
        app.quits = false
        app.everyStep = { if $0.elapsed == .seconds(4) { $0.running = false } }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask"])
    }

    func testAnAppThatStaysWithoutAWindowIsForcedAfterAFewSeconds() async {
        let app = App()
        app.quits = false
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask", "force"])
        XCTAssertEqual(app.elapsed, WindowCloser.stuckTime)
    }

    func testAFrozenAppIsForcedAlthoughItsWindowIsStillThere() async {
        let app = App()
        app.press = .noAnswer
        app.quits = false
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask", "force"])
        XCTAssertEqual(app.elapsed, WindowCloser.politeTime * 2)
    }

    /// An app is never killed that was not asked to quit, as long as it asks nothing itself.
    func testAWindowThatTakesItsTimeIsAskedToQuitBeforeItIsForced() async {
        let app = App()
        app.closes = false
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask"])
        XCTAssertEqual(app.elapsed, WindowCloser.politeTime + WindowCloser.step)
    }

    func testAQuestionAboutSavingDoesNotStopIt() async {
        let app = App()
        app.closes = false
        app.everyStep = { $0.windows = [1, 9] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "force"])
        XCTAssertEqual(app.elapsed, WindowCloser.politeTime)
        XCTAssertFalse(app.running)
    }

    /// The question is already there, and holds up the answer, when the request to close comes back.
    func testAQuestionThatComesAtOnceIsNotTakenForAnotherWindow() async {
        let app = App()
        app.press = .noAnswer
        app.closes = false
        app.onClose = { $0.windows = [1, 9] }
        let done = await app.optionQ()
        XCTAssertTrue(done)
        XCTAssertEqual(app.events, ["close", "force"])
    }

    /// Command+W brought it up, and Option+Q comes after it. Either of the two may have the keyboard.
    func testAQuestionThatIsAlreadyThereDoesNotKeepTheAppAlive() async {
        for front in [1, 9] {
            let app = App()
            app.windows = [1, 9]
            app.questions = [9]
            app.closes = false
            app.quits = false
            await app.optionQ(window: front)
            XCTAssertEqual(app.events, ["close", "ask", "force"], "\(front) in front")
        }
    }

    func testAQuestionThatIsLeftAloneDoesNotStopIt() async {
        let app = App()
        app.questions = [9]
        app.onClose = { $0.windows = [1, 9] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "force"])
    }

    func testAQuestionAboutQuittingDoesNotStopIt() async {
        let app = App()
        app.quits = false
        app.everyStep = { $0.windows = [9] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask", "force"])
        XCTAssertLessThanOrEqual(app.elapsed, WindowCloser.politeTime + WindowCloser.step)
    }

    /// Killing the app would take the other window too.
    func testAQuestionStaysWhenTheAppHasAnotherWindow() async {
        let app = App()
        app.windows = [1, 2]
        app.closes = false
        app.onClose = { $0.windows = [1, 2, 9] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)

        app.questions = [9]
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "close"])
        XCTAssertTrue(app.running)
    }

    func testAnAppThatIsAlwaysKeptRunningOnlyLosesItsWindow() async {
        let app = App()
        app.kept = true
        let done = await app.optionQ()
        XCTAssertTrue(done)
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)
    }

    func testTheListInTheSettingsDecidesWhichAppsAreKept() {
        let controller = WindowAdmissionTestSupport.controller(prefix: "WindowCloserTests")
        let system = WindowCloser.System.live(controller)
        XCTAssertTrue(system.isKept("dev.thyra.Thyra"))
        XCTAssertFalse(system.isKept("org.example.app"))
        controller.settings.keepRunning.apps = ["org.example.app"]
        XCTAssertFalse(system.isKept("dev.thyra.Thyra"))
        XCTAssertTrue(system.isKept("org.example.app"))
        XCTAssertFalse(system.isKept(nil))
    }

    func testAnAppThatOpensAnotherWindowInsteadIsStillInUse() async {
        let app = App()
        app.closes = false
        app.everyStep = { $0.windows = $0.elapsed < .seconds(3) ? [2] : [] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)
    }

    func testAWindowWithoutACloseButtonEndsTheAppOnlyWhenItIsTheLast() async {
        let last = App()
        last.press = .noButton
        await last.optionQ()
        XCTAssertEqual(last.events, ["close", "ask"])

        let oneOfTwo = App()
        oneOfTwo.press = .noButton
        oneOfTwo.windows = [1, 2]
        let done = await oneOfTwo.optionQ()
        XCTAssertFalse(done)
        XCTAssertEqual(oneOfTwo.events, ["close"])
    }

    /// A minimized window is not on the screen, and is still a window of the app.
    func testAMinimizedWindowKeepsTheAppAlive() async {
        let app = App()
        app.minimized = [2]
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)
    }

    func testAHiddenHelperWindowDoesNotKeepTheAppAlive() async {
        let app = App()
        app.helpers = [3]
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask"])
    }

    func testWindowsOnTheScreenAreNotAskedAndOneMinimizedIsEnough() {
        var asked: [Int] = []
        let found = WindowCloser.System.firstMinimized(
            of: [1, 2, 3, 4].map { (id: $0, window: $0) }, besides: [1]
        ) { id in
            asked.append(id)
            return id > 2
        }
        XCTAssertEqual(found, [3])
        XCTAssertEqual(asked, [2, 3])
    }

    /// The settings of an app that lives in the menu bar close, and the app goes on.
    func testAnAppInTheBackgroundIsNotEndedWithItsWindow() async {
        let app = App()
        app.background = true
        let done = await app.optionQ()
        XCTAssertTrue(done)
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)
    }

    func testAnAppInFrontWithoutWindowsEnds() async {
        let app = App()
        app.windows = []
        await app.optionQ(window: nil)
        XCTAssertEqual(app.events, ["ask"])
    }

    func testTheDesktopStaysWhileItsWindowsClose() async {
        for id in ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver", "dev.kalon"] {
            let app = App()
            await app.optionQ(bundleId: id)
            XCTAssertEqual(app.events, ["close"], id)
            app.windows = []
            let done = await app.optionQ(bundleId: id, window: nil)
            XCTAssertFalse(done, id)
            XCTAssertEqual(app.events, ["close"], id)
        }
        let own = App()
        await own.optionQ(pid: getpid())
        XCTAssertEqual(own.events, ["close"])
        XCTAssertTrue(own.running)
    }

    /// A frozen app cannot say which window is in front, but with one window open there is no doubt.
    func testAFrozenAppInFrontIsForcedToEnd() async {
        let controller = WindowAdmissionTestSupport.controller(prefix: "WindowCloserTests")
        let app = App()
        app.windows = [7]
        app.press = .noAnswer
        app.quits = false
        controller.windowCloser = app.closer
        controller.frontAppProvider = { (4242, "org.example.app") }
        XCTAssertEqual(controller.commandHandler.performCommand(.windowState(.close)), .executed)
        await app.closer.running[4242]?.value
        XCTAssertEqual(app.events, ["close", "ask", "force"])
    }

    /// A panel or dialog the window manager leaves alone has the keyboard; the tiled window of the app stays selected.
    func testClosingReachesAnUnarrangedWindowInFrontAndNotTheOneBehindIt() async throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "WindowCloserTests")
        let workspace = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        let document = WindowToken(pid: 4242, windowId: 1)
        _ = controller.workspaceManager.addWindow(
            WindowAdmissionTestSupport.axRef(for: document), pid: document.pid, windowId: document.windowId,
            to: workspace, lifetimeAuthority: .axTopLevelInventory
        )
        XCTAssertTrue(controller.workspaceManager.confirmManagedFocus(
            document, in: workspace, activateWorkspaceOnMonitor: false
        ))
        XCTAssertTrue(controller.workspaceManager.recordExternalFocus(pid: 4242, windowId: 9))
        XCTAssertEqual(controller.workspaceManager.selectedManagedToken, document)
        let app = App()
        app.windows = [1, 9]
        controller.windowCloser = app.closer
        controller.frontAppProvider = { (4242, "org.example.app") }
        XCTAssertEqual(controller.commandHandler.performCommand(.windowState(.close)), .executed)
        await app.closer.running[4242]?.value
        XCTAssertEqual(app.windows, [1])
    }

    func testHideReachesTheAppInFrontAndNeverTheWindowManager() {
        let controller = WindowAdmissionTestSupport.controller(prefix: "WindowCloserTests")
        var hidden: [pid_t] = []
        controller.hideApp = { hidden.append($0) }
        XCTAssertEqual(controller.commandHandler.performCommand(.windowState(.hideApp)), .notFound)
        controller.frontAppProvider = { (4242, "org.example.app") }
        XCTAssertEqual(controller.commandHandler.performCommand(.windowState(.hideApp)), .executed)
        controller.frontAppProvider = { (getpid(), nil) }
        XCTAssertEqual(controller.commandHandler.performCommand(.windowState(.hideApp)), .notFound)
        XCTAssertEqual(hidden, [4242])
    }
}
