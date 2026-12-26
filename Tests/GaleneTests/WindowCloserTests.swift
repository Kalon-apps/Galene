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
        /// Listed by the app, but neither on the screen nor in the Dock.
        var helpers: Set<Int> = []
        var background = false
        var press = WindowCloser.Press.pressed
        var closes = true
        var quits = true
        var answers = true
        var running = true
        var events: [String] = []
        var elapsed = Duration.zero
        /// How long a frozen app keeps the question waiting.
        var silence = Duration.zero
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
            openWindows: { [unowned self] _ in windows },
            answers: { [unowned self] _ in
                if !answers { elapsed += silence }
                return answers
            },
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
            isBackground: { [unowned self] _ in background }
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
        app.answers = false
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "force"])
        XCTAssertEqual(app.elapsed, WindowCloser.stuckTime)
    }

    func testASlowAppThatAnswersAgainIsNotForced() async {
        let app = App()
        app.closes = false
        app.answers = false
        app.everyStep = { if $0.elapsed == .seconds(3) { $0.answers = true } }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)
    }

    func testAnOpenSaveQuestionIsNeverForcedAway() async {
        let app = App()
        app.closes = false
        app.everyStep = { $0.windows = [1, 9] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertEqual(app.elapsed, WindowCloser.patience)
        XCTAssertTrue(app.running)
    }

    /// The question is already there, and holds up the answer, when the request to close comes back.
    func testAQuestionThatComesAtOnceIsNotTakenForAnotherWindow() async {
        let app = App()
        app.press = .noAnswer
        app.closes = false
        app.onClose = { $0.windows = [1, 9] }
        app.everyStep = { if $0.elapsed > .seconds(8) { $0.windows = [] } }
        let done = await app.optionQ()
        XCTAssertTrue(done)
        XCTAssertEqual(app.events, ["close", "ask"])
    }

    func testAnsweringTheSaveQuestionEndsTheApp() async {
        let app = App()
        app.closes = false
        app.everyStep = { $0.windows = $0.elapsed < .seconds(8) ? [1, 9] : [] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask"])
    }

    /// Otherwise closing the window later with the red button would end the app by surprise.
    func testCancellingTheSaveQuestionForgetsTheWish() async {
        let app = App()
        app.closes = false
        app.everyStep = {
            $0.windows = $0.elapsed < .seconds(2) ? [1, 9] : $0.elapsed < .seconds(4) ? [1] : []
        }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close"])
        XCTAssertTrue(app.running)
    }

    func testCancellingAQuestionAboutQuittingForgetsTheWish() async {
        let app = App()
        app.quits = false
        app.everyStep = { $0.windows = $0.elapsed < .seconds(2) ? [9] : [] }
        await app.optionQ()
        XCTAssertEqual(app.events, ["close", "ask"])
        XCTAssertTrue(app.running)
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
        app.answers = false
        app.silence = .milliseconds(250)
        controller.windowCloser = app.closer
        controller.frontAppProvider = { (4242, "org.example.app") }
        XCTAssertEqual(controller.commandHandler.performCommand(.windowState(.close)), .executed)
        await app.closer.running[4242]?.value
        XCTAssertEqual(app.events, ["close", "force"])
        XCTAssertLessThan(app.elapsed, WindowCloser.stuckTime + .seconds(1))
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
