// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import GaleneIPC

@MainActor @Observable
final class WMController {
    var isEnabled: Bool = true
    var hotkeysEnabled: Bool = true
    private(set) var desiredEnabled: Bool = true
    private(set) var desiredHotkeysEnabled: Bool = true
    private(set) var accessibilityPermissionGranted = AccessibilityPermissionMonitor.shared.isGranted
    private(set) var focusFollowsMouseEnabled: Bool = false
    private(set) var moveMouseToFocusedWindowEnabled: Bool = false
    private(set) var displaySpacesMode: DisplaySpacesMode = .enabled
    private var displaySpacesAlertShown = false
    var pendingCrashReport: FatalCapture.PendingCrashReport?
    var diagnosticsIssues: [DiagnosticsIssue] = []
    var inputTapIssue: DiagnosticsIssue?
    @ObservationIgnored lazy var inputTapNotice = InputTapNotice(ownedWindowRegistry: ownedWindowRegistry)

    let settings: SettingsStore
    @ObservationIgnored
    private var appliedBorderLayoutConfig: BorderLayoutConfig
    let workspaceManager: WorkspaceManager
    @ObservationIgnored
    let windowMarkRegistry = WindowMarkRegistry()
    let hotkeys = HotkeyCenter()
    let presentationShortcutCache: PresentationShortcutCache
    @ObservationIgnored
    var scriptSession = ConfigScriptSessionToken() {
        didSet { registeredEventInput?.session = scriptSession }
    }

    @ObservationIgnored weak var registeredEventInput: ConfigScriptEventInput?
    @ObservationIgnored var initialPlacementPolicies = ConfigPlacementPolicies()
    var configScript: ConfigScriptController?
    let configScriptLoader = ConfigScriptLoader()
    func enqueueConfigFunction(_ function: Int) -> ExternalCommandResult {
        do {
            return try ConfigScriptController.enqueue(function, from: &_configScript, controller: self)
        } catch {
            _configScript?.publishEnqueueRefusal(error)
            return .windowActionFailed
        }
    }

    var configScriptDiagnostic: String?
    private(set) var hotkeyRegistrationFailures: [HotkeyCommand: HotkeyRegistrationFailureReason] = [:]
    private(set) var systemHyperTriggerFailure: SystemHyperTriggerFailure?
    private(set) var windowSwitcherInputAvailable = false
    var keyboardModeKind = KeyboardModeKind.normal
    @ObservationIgnored var scriptFocusObservers = ConfigScriptFocusObservers()
    @ObservationIgnored var scriptLifecycleObservers = ConfigScriptLifecycleObservers()
    @ObservationIgnored var scriptModeObserver: ConfigScriptEventObservers?
    @ObservationIgnored var scriptLayoutObserver: ConfigScriptEventObservers?
    @ObservationIgnored lazy var nativeFullScreenReturn = NativeFullScreenReturn(controller: self)
    @ObservationIgnored var displayCoverFits: [WindowToken: DisplayCoverFit] = [:]
    @ObservationIgnored var draggedDisplayCover: WindowToken?
    @ObservationIgnored var fullScreenButtonFrame: (AXUIElement) -> CGRect? = FullScreenButton.frame
    @ObservationIgnored var menuBarHidesItself: () -> Bool = {
        UserDefaults.standard.bool(forKey: "_HIHideMenuBar")
    }

    @ObservationIgnored
    var userActionCount: UInt64 = 0
    let secureInputMonitor = SecureInputMonitor()
    let secureInputIndicator = SecureInputIndicatorController()
    let lockScreenObserver = LockScreenObserver()
    var isLockScreenActive: Bool = false {
        didSet {
            guard oldValue != isLockScreenActive else { return }
            publishPointerEdgeTopology()
            if isLockScreenActive {
                deferredNativeFullscreenFocus = nil
                windowSwitcherControllerStorage?.dismiss()
                hotkeys.cancelArmedKeyboardMode()
                layoutRefreshController.suspendForLockScreen()
                mouseEventHandler.handleInputSuppressionBegan()
            } else {
                layoutRefreshController.awaitPostUnlockTopologySample()
            }
        }
    }

    let axManager = AXManager()
    let traceCaptureCoordinator: RuntimeTraceCaptureCoordinator
    let appInfoCache = AppInfoCache()
    @ObservationIgnored
    lazy var niriEdgePictures = makeEdgePictures()

    let eventIntake = EventIntake()
    let factResolver = FactResolver()
    let intentLedger = IntentLedger()
    let deadlineWheel = DeadlineWheel()
    @ObservationIgnored
    private(set) lazy var scratchpadStacking = ScratchpadStackingController(controller: self)
    @ObservationIgnored
    var scheduleScratchpadStackingContinuation: (@escaping @MainActor () -> Void) -> Void = { continuation in
        Task { @MainActor in
            await Task.yield()
            continuation()
        }
    }

    @ObservationIgnored private(set) lazy var eventInterpreter = EventInterpreter(controller: self)
    let focusPolicyEngine: FocusPolicyEngine
    let windowRuleEngine = WindowRuleEngine()

    @ObservationIgnored
    private(set) lazy var tabRailManager = TabRailManager(motionPolicy: motionPolicy, appInfoCache: appInfoCache)
    @ObservationIgnored var deferredNativeFullscreenFocus: DeferredNativeFullscreenFocus?
    @ObservationIgnored
    lazy var nativeFullscreenPlaceholderManager: NativeFullscreenPlaceholderManager = {
        let manager = NativeFullscreenPlaceholderManager()
        manager.appInfoCache = appInfoCache
        manager.onActivate = { [weak self] originalToken in
            self?.activateNativeFullscreenPlaceholder(originalToken)
        }
        return manager
    }()

    @ObservationIgnored
    private(set) lazy var surfaceReconciler = SurfaceReconciler(controller: self)
    @ObservationIgnored var borderLiveBoundsProviderForTesting: ((Int) -> CGRect?)?
    @ObservationIgnored
    private var runtimeFrameJobCancellationSuppressionDepth: Int = 0
    @ObservationIgnored
    let floatDemotionTracker = FloatDemotionTracker()

    @ObservationIgnored var windowSwitcherControllerStorage: WindowSwitcherController?
    var windowSwitcherController: WindowSwitcherController {
        if let windowSwitcherControllerStorage { return windowSwitcherControllerStorage }
        let switcher = WindowSwitcherController(controller: self)
        windowSwitcherControllerStorage = switcher
        return switcher
    }

    @ObservationIgnored
    lazy var settingsWindowController = SettingsWindowController.shared

    var isTransferringWindow: Bool = false

    @ObservationIgnored
    private(set) lazy var mouseEventHandler = MouseEventHandler(controller: self)
    @ObservationIgnored
    private(set) lazy var mouseWarpHandler = MouseWarpHandler(controller: self)
    let pointerEdgeBarrier = PointerEdgeBarrier()
    @ObservationIgnored
    private(set) lazy var axEventHandler = AXEventHandler(controller: self)
    @ObservationIgnored
    private(set) lazy var placementResolver = PlacementResolver(workspaceManager: workspaceManager)
    @ObservationIgnored
    private(set) lazy var spaceTracker = SpaceTracker(controller: self)
    @ObservationIgnored
    private(set) lazy var commandHandler = CommandHandler(controller: self)
    @ObservationIgnored
    private(set) lazy var workspaceNavigationHandler = WorkspaceNavigationHandler(controller: self)
    @ObservationIgnored
    private(set) lazy var layoutRefreshController = LayoutRefreshController(controller: self)
    var niriLayoutHandler: NiriLayoutHandler {
        layoutRefreshController.niriHandler
    }

    var dwindleLayoutHandler: DwindleLayoutHandler {
        layoutRefreshController.dwindleHandler
    }

    @ObservationIgnored
    private(set) lazy var serviceLifecycleManager = ServiceLifecycleManager(controller: self)
    @ObservationIgnored
    lazy var windowCloser = WindowCloser(system: .live(self))
    /// Set by the running app only, so that a test can never close what is really in front.
    @ObservationIgnored
    var frontAppProvider: @MainActor () -> (pid: pid_t, bundleId: String?)? = { nil }
    @ObservationIgnored
    var hideApp: @MainActor (pid_t) -> Void = { NSRunningApplication(processIdentifier: $0)?.hide() }
    @ObservationIgnored
    private(set) var windowActionHandlerStorage: WindowActionHandler?
    var windowActionHandler: WindowActionHandler {
        if let windowActionHandlerStorage {
            return windowActionHandlerStorage
        }
        let handler = WindowActionHandler(controller: self)
        windowActionHandlerStorage = handler
        return handler
    }

    @ObservationIgnored
    private(set) lazy var focusNotificationDispatcher = FocusNotificationDispatcher(controller: self)
    @ObservationIgnored
    var hasStartedServices = false
    @ObservationIgnored
    private(set) var isMouseWarpPolicyEnabled = false
    @ObservationIgnored
    let ownedWindowRegistry: OwnedWindowRegistry
    @ObservationIgnored
    let columnModeToast: ColumnModeToastController
    let keyboardModeIndicator: KeyboardModeIndicatorController
    @ObservationIgnored var warpMouseCursorPosition: (CGPoint) -> Void = { CGWarpMouseCursorPosition($0) }
    @ObservationIgnored var currentMouseLocation: () -> CGPoint = { NSEvent.mouseLocation }
    @ObservationIgnored var deferredNiriFocusWarp: (token: WindowToken, workspaceId: WorkspaceDescriptor.ID)?
    @ObservationIgnored
    var windowDispositionEvaluationForTests: ((WindowToken) -> WindowDecisionEvaluation?)?
    @ObservationIgnored
    weak var ipcApplicationBridge: IPCApplicationBridge?

    let animationClock = AnimationClock()
    let motionPolicy: MotionPolicy
    let diagnosticsDirectory: URL
    let windowFocusOperations: WindowFocusOperations
    @ObservationIgnored
    var effectiveAppearanceObserver: NSKeyValueObservation?
    @ObservationIgnored
    var borderUsesDarkAppearance = false
    @ObservationIgnored var cachedMonitorLayout: MonitorLayoutCacheEntry?
    @ObservationIgnored var cachedInnerGap: InnerGapCacheEntry?
    @ObservationIgnored var cachedBorderConfig: BorderConfigCacheEntry?

    init(
        settings: SettingsStore,
        diagnosticsDirectory: URL = GaleneStoragePaths.live.diagnosticsDirectory,
        windowFocusOperations: WindowFocusOperations = .live,
        ownedWindowRegistry: OwnedWindowRegistry = .shared
    ) {
        self.settings = settings
        presentationShortcutCache = PresentationShortcutCache(bindings: settings.hotkeyBindings)
        appliedBorderLayoutConfig = BorderLayoutConfig(
            enabled: settings.borders.enabled,
            width: CGFloat(settings.borders.width)
        )
        motionPolicy = MotionPolicy(
            animationsEnabled: settings.animationsEnabled,
            animationSpeed: settings.animationSpeed
        )
        self.diagnosticsDirectory = diagnosticsDirectory
        traceCaptureCoordinator = RuntimeTraceCaptureCoordinator(diagnosticsDirectory: diagnosticsDirectory)
        self.windowFocusOperations = windowFocusOperations
        self.ownedWindowRegistry = ownedWindowRegistry
        columnModeToast = ColumnModeToastController(ownedWindowRegistry: ownedWindowRegistry)
        keyboardModeIndicator = KeyboardModeIndicatorController(ownedWindowRegistry: ownedWindowRegistry)
        workspaceManager = WorkspaceManager(settings: settings)
        focusPolicyEngine = FocusPolicyEngine()
        configureInputRouting()
        configureMotionCallbacks()
        configureSurfaceCallbacks()
        configureWorldCallbacks()
        configureFocusCallbacks()
        installEffectiveAppearanceObserver()
    }
}

extension WMController {
    var commandsEnabled: Bool {
        _isEnabled
    }

    func setSurfaceReconcilerForTesting(_ reconciler: SurfaceReconciler) {
        surfaceReconciler = reconciler
    }

    private struct BorderLayoutConfig: Equatable {
        let enabled: Bool
        let width: CGFloat

        func clearance(scale: CGFloat) -> CGFloat {
            BorderConfig.layoutClearance(enabled: enabled, width: width, scale: scale)
        }
    }

    func setEnabled(_ enabled: Bool) {
        desiredEnabled = enabled
        if enabled {
            serviceLifecycleManager.start()
        } else {
            serviceLifecycleManager.stopRestoringWindows()
        }
        reconcileEnabledAndHotkeysState()
    }

    func setHotkeysEnabled(_ enabled: Bool) {
        desiredHotkeysEnabled = enabled
        reconcileEnabledAndHotkeysState()
    }

    func updateAccessibilityPermissionGranted(_ granted: Bool) {
        accessibilityPermissionGranted = granted
        reconcileEnabledAndHotkeysState()
    }

    func updateDisplaySpacesMode(_ mode: DisplaySpacesMode) {
        guard displaySpacesMode != mode else { return }
        displaySpacesMode = mode
        if mode == .disabled, !displaySpacesAlertShown {
            displaySpacesAlertShown = true
            presentSeparateSpacesAlert()
        }
    }

    func reconcileEnabledAndHotkeysState() {
        isEnabled = desiredEnabled && accessibilityPermissionGranted
            && !serviceLifecycleManager.isStoppingForUser && !serviceLifecycleManager.quitRequested

        let shouldEnableHotkeys = desiredHotkeysEnabled
            && isEnabled
            && hasStartedServices
        hotkeysEnabled = shouldEnableHotkeys
        if shouldEnableHotkeys {
            hotkeys.start()
        } else {
            hotkeys.stop()
        }
        refreshHotkeyPresentation()
    }

    func borderSettingsChanged() {
        let current = BorderLayoutConfig(
            enabled: settings.borders.enabled,
            width: CGFloat(settings.borders.width)
        )
        applySurfaceBorderSettings(bordersEnabled: current.enabled)
        let previous = appliedBorderLayoutConfig
        appliedBorderLayoutConfig = current
        let clearanceChanged = workspaceManager.monitors.contains { monitor in
            let scale = backingScaleFactor(for: monitor)
            return previous.clearance(scale: scale) != current.clearance(scale: scale)
        }
        if clearanceChanged {
            workspaceManager.invalidateAllLayouts()
            layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
            surfaceReconciler.noteWorldChanged()
        } else {
            surfaceReconciler.noteBorderChanged()
        }
    }

    func setFocusFollowsMouse(_ enabled: Bool) {
        focusFollowsMouseEnabled = enabled
        mouseEventHandler.reconcileMouseMoveSubscription()
        surfaceReconciler.noteWorldChanged()
        guard !enabled,
              let request = intentLedger.activeManagedRequest,
              request.origin == .focusFollowsMouse
        else {
            return
        }
        cancelManagedFocusRequestAndRestoreSource(request)
    }

    func setMoveMouseToFocusedWindow(_ enabled: Bool) {
        moveMouseToFocusedWindowEnabled = enabled
        if !enabled { deferredNiriFocusWarp = nil }
    }

    func refreshHotkeyFailureSnapshots() {
        hotkeyRegistrationFailures = hotkeys.registrationFailures
        systemHyperTriggerFailure = hotkeys.systemHyperTriggerFailure
        windowSwitcherInputAvailable = hotkeys.isWindowSwitcherAvailable
    }

    func handleRuntimeInvalidation(
        workspaceId: WorkspaceDescriptor.ID?,
        domains: InvalidationDomain,
        surfaceScope: SessionSurfaceInvalidationScope
    ) {
        pruneEdgePictures()
        layoutRefreshController.workspaceSwipe.handleInvalidation(workspaceId: workspaceId, domains: domains)
        surfaceReconciler.noteInactiveDimmingInvalidation(domains)
        surfaceReconciler.noteInvalidation(surfaceScope)
        guard domains.contains(.workspace) || domains.contains(.fullscreen) else { return }
        guard runtimeFrameJobCancellationSuppressionDepth == 0 else { return }
        cancelPendingFrameJobsForInvalidation(workspaceId: workspaceId)
    }

    func withRuntimeFrameJobCancellationSuppressed<T>(_ body: () throws -> T) rethrows -> T {
        runtimeFrameJobCancellationSuppressionDepth += 1
        defer { runtimeFrameJobCancellationSuppressionDepth -= 1 }
        return try body()
    }

    @discardableResult
    func syncMouseWarpPolicy(for monitors: [Monitor]? = nil) -> Bool {
        let effectiveMonitors = monitors ?? workspaceManager.monitors
        let shouldEnable = shouldUseMouseWarp(for: effectiveMonitors)
        if shouldEnable, hasStartedServices, settings.pointer.enabled {
            pointerEdgeBarrier.start()
        } else {
            pointerEdgeBarrier.stop()
        }
        publishPointerEdgeTopology()
        mouseEventHandler.reconcileMouseMoveSubscription()
        guard shouldEnable != isMouseWarpPolicyEnabled else {
            return shouldEnable
        }
        if shouldEnable {
            mouseWarpHandler.setup()
        } else {
            mouseWarpHandler.cleanup()
        }

        isMouseWarpPolicyEnabled = shouldEnable
        return shouldEnable
    }

    func resetMouseWarpPolicy() {
        pointerEdgeBarrier.stop()
        mouseWarpHandler.cleanup()
        isMouseWarpPolicyEnabled = false
    }
}
