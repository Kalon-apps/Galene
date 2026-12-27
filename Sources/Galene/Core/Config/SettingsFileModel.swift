// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct SettingsFileModel: Codable, Equatable {
    var general: General
    var focus: SettingsExport.Focus
    var mouseWarp: SettingsExport.MouseWarp
    var routing: SettingsExport.Routing
    var monitors: Monitors?
    var gaps: SettingsExport.Gaps
    var niri: SettingsExport.Niri
    var dwindle: SettingsExport.Dwindle
    var borders: SettingsExport.Borders
    var overview: SettingsExport.Overview
    var windowSwitcher: SettingsExport.WindowSwitcher
    var keyboardModes: SettingsExport.KeyboardModes
    var floating: SettingsExport.Floating
    var fullScreen: SettingsExport.FullScreen
    var keepRunning: SettingsExport.KeepRunning
    var gestures: SettingsExport.Gestures
    var scratchpads: SettingsExport.Scratchpads
    var workspaceBar: SettingsExport.WorkspaceBar
    var appearance: Appearance
    var hotkeys: [HotkeyBinding]
    var workspaces: [WorkspaceConfiguration]
    var appRules: [AppRule]
    var monitorOrientationOverrides: [MonitorOrientationSettings]
    var monitorNiriOverrides: [MonitorNiriSettings]
    var monitorDwindleOverrides: [MonitorDwindleSettings]
    var monitorGapOverrides: [MonitorGapSettings]
    var monitorBorderOverrides: [MonitorBorderSettings]

    struct General: Codable, Equatable {
        var hotkeysEnabled: Bool
        var systemHyperTrigger: SystemHyperTrigger
        var hyperKeyModifiers: HyperKeyModifiers
        var defaultLayoutType: LayoutType
        var ipcEnabled: Bool
        var animationsEnabled: Bool
        var animationSpeed: Double?
        var slideWorkspaceSwitches: Bool?
        var workspaceSlideDirection: WorkspaceSlideDirection?
        var focusBorderFadeIn: Bool?
        var focusBorderFadeInDuration: Double?
        var showSecureInputExplanation: Bool?
        var workspaceAutoBackAndForth: Bool?
        var workspaceSwitchWrapAround: Bool?
        var restoreReopenedAppWindows: Bool?
    }

    struct Monitors: Codable, Equatable {
        var ranking: [OutputId]
    }

    struct Appearance: Codable, Equatable {
        var tabRailAppIcons: Bool
        var tabRailMode: TabRailMode
    }
}

extension SettingsFileModel.General {
    fileprivate init(export: SettingsExport) {
        self.init(
            hotkeysEnabled: export.hotkeysEnabled,
            systemHyperTrigger: export.systemHyperTrigger,
            hyperKeyModifiers: export.hyperKeyModifiers,
            defaultLayoutType: export.defaultLayoutType,
            ipcEnabled: export.ipcEnabled,
            animationsEnabled: export.animationsEnabled,
            animationSpeed: AnimationSpeed.normalized(export.animationSpeed),
            slideWorkspaceSwitches: export.slideWorkspaceSwitches,
            workspaceSlideDirection: export.workspaceSlideDirection,
            focusBorderFadeIn: export.focusBorderFadeIn,
            focusBorderFadeInDuration: FocusBorderFadeDuration.normalized(export.focusBorderFadeInDuration),
            showSecureInputExplanation: export.showSecureInputExplanation,
            workspaceAutoBackAndForth: export.workspaceAutoBackAndForth,
            workspaceSwitchWrapAround: export.workspaceSwitchWrapAround,
            restoreReopenedAppWindows: export.restoreReopenedAppWindows
        )
    }

    func applyWorkspaceBehavior(to export: inout SettingsExport) {
        export.workspaceSlideDirection = workspaceSlideDirection ?? .swipe
        export.workspaceAutoBackAndForth = workspaceAutoBackAndForth ?? false
        export.workspaceSwitchWrapAround = workspaceSwitchWrapAround ?? true
        export.restoreReopenedAppWindows = restoreReopenedAppWindows ?? false
        export.focusBorderFadeIn = focusBorderFadeIn ?? false
        export.focusBorderFadeInDuration = FocusBorderFadeDuration.normalized(
            focusBorderFadeInDuration ?? FocusBorderFadeDuration.defaultValue
        )
    }
}

extension SettingsFileModel.Appearance {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tabRailAppIcons = try container.decodeIfPresent(Bool.self, forKey: .tabRailAppIcons) ?? false
        tabRailMode = try container.decodeIfPresent(TabRailMode.self, forKey: .tabRailMode) ?? .reserved
    }

    func apply(to export: inout SettingsExport) {
        export.tabRailAppIcons = tabRailAppIcons
        export.tabRailMode = tabRailMode
    }
}

extension SettingsFileModel {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        general = try container.decode(General.self, forKey: .general)
        KeySymbolMapper.setHyperKeyModifiers(general.hyperKeyModifiers)
        focus = try container.decode(SettingsExport.Focus.self, forKey: .focus)
        focus.edgeNavigationInterval = FocusSettings.normalizedEdgeNavigationInterval(focus.edgeNavigationInterval)
        mouseWarp = try container.decode(SettingsExport.MouseWarp.self, forKey: .mouseWarp)
        routing = try container.decode(SettingsExport.Routing.self, forKey: .routing)
        monitors = try container.decodeIfPresent(Monitors.self, forKey: .monitors)
        gaps = try container.decode(SettingsExport.Gaps.self, forKey: .gaps)
        niri = try container.decode(SettingsExport.Niri.self, forKey: .niri)
        niri.edgeGaps = niri.edgeGaps ?? true
        niri.moveWindowStacksIntoColumn = niri.moveWindowStacksIntoColumn ?? true
        dwindle = try container.decode(SettingsExport.Dwindle.self, forKey: .dwindle)
        borders = try container.decode(SettingsExport.Borders.self, forKey: .borders)
        overview = try container.decode(SettingsExport.Overview.self, forKey: .overview)
        windowSwitcher = try Self.decodeOptionalTable(.windowSwitcher, from: container) ?? .init()
        keyboardModes = try Self.decodeOptionalTable(.keyboardModes, from: container) ?? .init()
        floating = try Self.decodeOptionalTable(.floating, from: container) ?? .init()
        fullScreen = try Self.decodeOptionalTable(.fullScreen, from: container) ?? .init()
        keepRunning = try Self.decodeOptionalTable(.keepRunning, from: container) ?? .init()
        gestures = try container.decode(SettingsExport.Gestures.self, forKey: .gestures)
        scratchpads = try container.decode(SettingsExport.Scratchpads.self, forKey: .scratchpads)
        workspaceBar = try container.decode(SettingsExport.WorkspaceBar.self, forKey: .workspaceBar)
        appearance = try container.decode(Appearance.self, forKey: .appearance)
        hotkeys = try Self.decodeHotkeys(from: container)
        workspaces = try container.decode([WorkspaceConfiguration].self, forKey: .workspaces)
        appRules = try container.decode([AppRule].self, forKey: .appRules)
        monitorOrientationOverrides = try container.decodeIfPresent(
            [MonitorOrientationSettings].self,
            forKey: .monitorOrientationOverrides
        ) ?? []
        monitorNiriOverrides = try container
            .decodeIfPresent([MonitorNiriSettings].self, forKey: .monitorNiriOverrides) ?? []
        monitorDwindleOverrides = try container.decodeIfPresent(
            [MonitorDwindleSettings].self,
            forKey: .monitorDwindleOverrides
        ) ?? []
        monitorGapOverrides = try container
            .decodeIfPresent([MonitorGapSettings].self, forKey: .monitorGapOverrides) ?? []
        monitorBorderOverrides = try Self.decodeOptionalTable(.monitorBorderOverrides, from: container) ?? []
    }
}

extension SettingsFileModel {
    init(export: SettingsExport) {
        general = General(export: export)
        focus = export.focus
        focus.edgeNavigationInterval = FocusSettings.normalizedEdgeNavigationInterval(focus.edgeNavigationInterval)
        mouseWarp = export.mouseWarp
        routing = export.routing
        monitors = export.monitorRanking.isEmpty ? nil : Monitors(ranking: export.monitorRanking)
        gaps = export.gaps
        niri = export.niri
        dwindle = export.dwindle
        borders = export.borders
        overview = export.overview
        windowSwitcher = export.windowSwitcher
        keyboardModes = export.keyboardModes
        floating = export.floating.normalized()
        fullScreen = export.fullScreen
        keepRunning = export.keepRunning
        gestures = export.gestures
        scratchpads = export.scratchpads
        workspaceBar = export.workspaceBar
        appearance = Appearance(
            tabRailAppIcons: export.tabRailAppIcons,
            tabRailMode: export.tabRailMode
        )
        hotkeys = export.hotkeyBindings
        workspaces = export.workspaceConfigurations
        appRules = export.appRules
        monitorOrientationOverrides = export.monitorOrientationSettings
        monitorNiriOverrides = export.monitorNiriSettings
        monitorDwindleOverrides = export.monitorDwindleSettings
        monitorGapOverrides = export.monitorGapSettings
        monitorBorderOverrides = export.monitorBorderSettings
    }

    func toSettingsExport() -> SettingsExport {
        var export = SettingsExport(
            hotkeysEnabled: general.hotkeysEnabled,
            focus: focus,
            mouseWarp: mouseWarp,
            routing: routing,
            monitorRanking: monitors?.ranking ?? [],
            gaps: gaps,
            niri: niri,
            workspaceConfigurations: workspaces,
            defaultLayoutType: general.defaultLayoutType,
            borders: borders,
            overview: overviewForExport(),
            windowSwitcher: windowSwitcher,
            keyboardModes: keyboardModes,
            floating: floating,
            fullScreen: fullScreen,
            keepRunning: keepRunning,
            hotkeyBindings: hotkeys,
            systemHyperTrigger: general.systemHyperTrigger,
            hyperKeyModifiers: general.hyperKeyModifiers,
            scratchpads: scratchpads,
            workspaceBar: workspaceBar,
            appRules: appRules,
            monitorOrientationSettings: monitorOrientationOverrides,
            monitorNiriSettings: monitorNiriOverrides,
            dwindle: dwindle,
            monitorDwindleSettings: monitorDwindleOverrides,
            monitorGapSettings: monitorGapOverrides,
            monitorBorderSettings: monitorBorderOverrides,
            ipcEnabled: general.ipcEnabled,
            gestures: gesturesForExport(),
            animationsEnabled: general.animationsEnabled,
            animationSpeed: AnimationSpeed.normalized(general.animationSpeed ?? 1),
            slideWorkspaceSwitches: general.slideWorkspaceSwitches ?? false,
            showSecureInputExplanation: general.showSecureInputExplanation ?? true,
        )
        general.applyWorkspaceBehavior(to: &export)
        appearance.apply(to: &export)
        return export
    }

    private func overviewForExport() -> SettingsExport.Overview {
        var overview = overview
        overview.enabled = overview.enabled ?? true
        overview.animation = overview.animation ?? .zoom
        overview.matchFocusBorder = overview.matchFocusBorder ?? true
        overview.invertScrollDirection = overview.invertScrollDirection ?? false
        overview.mouseScrollSpeed = overview.mouseScrollSpeed ?? 1
        return overview
    }

    private static func decodeHotkeys(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [HotkeyBinding] {
        let persisted = try container.decode([PersistedHotkeyBinding].self, forKey: .hotkeys)
        return try HotkeyBindingRegistry.resolve(persisted)
    }

    private static func decodeOptionalTable<Table: Decodable>(
        _ key: CodingKeys,
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> Table? {
        try container.decodeIfPresent(Table.self, forKey: key)
    }

    private func gesturesForExport() -> SettingsExport.Gestures {
        var gestures = gestures
        gestures.workspaceSwipeEdgeBehavior = gestures.workspaceSwipeEdgeBehavior ?? .cycle
        gestures.workspaceSwipeSensitivity = gestures.workspaceSwipeSensitivity ?? SettingsExport.Gestures
            .defaultWorkspaceSwipeSensitivity
        gestures.overviewGestureEnabled = gestures.overviewGestureEnabled ?? false
        gestures.overviewGestureFingerCount = gestures.overviewGestureFingerCount ?? .four
        gestures.windowMoveEnabled = gestures.windowMoveEnabled ?? false
        gestures.windowMoveFingerCount = gestures.windowMoveFingerCount ?? .four
        gestures.windowResizeEnabled = gestures.windowResizeEnabled ?? false
        gestures.windowResizeFingerCount = gestures.windowResizeFingerCount ?? .three
        gestures.windowMoveSensitivity = gestures.windowMoveSensitivity ?? SettingsExport.Gestures
            .defaultMoveSensitivity
        gestures.windowGestureSensitivity = gestures.windowGestureSensitivity ?? SettingsExport.Gestures
            .defaultResizeSensitivity
        gestures.dwindleGroupDragAcrossDisplays = gestures.dwindleGroupDragAcrossDisplays ?? .group
        gestures.mouseMoveModifier = gestures.mouseMoveModifier ?? .off
        gestures.mouseResizeModifier = gestures.mouseResizeModifier ?? .off
        return gestures
    }
}
