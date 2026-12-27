// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension SettingsStore {
    func toExport() -> SettingsExport {
        var export = SettingsExport(
            hotkeysEnabled: hotkeysEnabled,
            focus: focus.export(),
            mouseWarp: pointer.export(),
            routing: monitors.export(),
            monitorRanking: monitors.ranking,
            gaps: gaps.export(),
            niri: niri.export(),
            workspaceConfigurations: workspaces.configurations,
            defaultLayoutType: workspaces.defaultLayoutType,
            borders: borders.export(),
            overview: overview.export(),
            windowSwitcher: windowSwitcher.export(),
            keyboardModes: keyboardModes.export(),
            floating: floating.export(),
            fullScreen: fullScreen.export(),
            keepRunning: keepRunning.export(),
            hotkeyBindings: hotkeyBindings,
            systemHyperTrigger: systemHyperTrigger,
            hyperKeyModifiers: hyperKeyModifiers,
            scratchpads: SettingsExport.Scratchpads(labels: scratchpadLabels, autoHide: scratchpadAutoHide),
            workspaceBar: workspaceBar,
            appRules: appRules,
            monitorOrientationSettings: monitors.orientationOverrides,
            monitorNiriSettings: niri.monitorOverrides,
            dwindle: dwindle.export(),
            monitorDwindleSettings: dwindle.monitorOverrides,
            monitorGapSettings: gaps.monitorOverrides.filter(\.hasOverrides),
            monitorBorderSettings: borders.monitorOverrides,
            ipcEnabled: ipcEnabled,
            gestures: gestures.export(),
            animationsEnabled: animationsEnabled,
            animationSpeed: animationSpeed,
            slideWorkspaceSwitches: slideWorkspaceSwitches,
            showSecureInputExplanation: showSecureInputExplanation
        )
        workspaces.exportBehavior(into: &export)
        exportWindowBehavior(into: &export)
        return export
    }

    private func exportWindowBehavior(into export: inout SettingsExport) {
        export.tabRailAppIcons = tabRailAppIcons
        export.tabRailMode = tabRailMode
        export.workspaceSlideDirection = workspaceSlideDirection
    }

    func applyServiceSettings(_ export: SettingsExport) {
        ipcEnabled = export.ipcEnabled
        gestures.apply(export.gestures)
        animationsEnabled = export.animationsEnabled
        animationSpeed = export.animationSpeed
        slideWorkspaceSwitches = export.slideWorkspaceSwitches
        workspaceSlideDirection = export.workspaceSlideDirection
        showSecureInputExplanation = export.showSecureInputExplanation

        tabRailAppIcons = export.tabRailAppIcons
        tabRailMode = export.tabRailMode
    }
}
