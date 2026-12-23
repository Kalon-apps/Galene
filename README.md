# OmniWM, lean fork

A tiling window manager for Apple Silicon Macs with macOS 26 or later. System Integrity Protection stays on.

This is a **modified version of [OmniWM](https://github.com/OmniNull/OmniWM) 0.9.6** by OmniNull. It is not made, checked or supported by the authors of OmniWM. Please don't send them bug reports about this fork.

## What was changed

The changes were made from December 2026 on. The Git history holds the date of every one.

**Removed:** the workspace bar, OmniShell and its widgets, the Dynamic Island, the Hidden Bar, the menu bar icon, the command palette with the launcher, clipboard history and Menu Anywhere, app theming, Keep Awake, the drop-down terminal, and the community, welcome and update pages.

**Kept, and meant to work as in 0.9.6:**

- Niri and Dwindle layouts, tabs and groups, animations
- workspaces, several displays, app rules, scratchpads, Overview and the window switcher
- moving and resizing with the mouse, trackpad gestures, focus follows mouse, borders and dimming
- `settings.luau`, `init.luau` with shortcuts, events and launch actions, and the settings window
- the local IPC server with `omniwmctl`

**Different:**

- Opening the app again while it runs opens the settings window. `omniwmctl command open-settings` does the same.
- `omniwmctl command quit` quits the app.
- A `settings.luau` written for 0.9.6 loads as it is. The settings of removed features are ignored.
- The `workspace-bar` query and subscription are still there for bars made by others. The list always has one entry per app, always shows empty workspaces, and leaves out the apps in `workspaceBar.excludedBundleIDs`. Switching to the next or previous workspace always visits empty ones too.
- The app never looks for new versions.

## Requirements

- the Accessibility and Input Monitoring permissions, and Screen Recording for previews
- **Displays have separate Spaces** turned on in System Settings > Desktop & Dock > Mission Control

## Build

The Command Line Tools with Swift 6.3 are enough. Xcode is not needed.

```bash
swift build -c release --product OmniWM
swift build -c release --product omniwmctl
make test
```

More in [CONTRIBUTING.md](CONTRIBUTING.md).

## Documentation

The [OmniWM documentation](https://omniwm.app) still describes the parts that were kept: [layouts](https://omniwm.app/guides/layouts/), [shortcuts](https://omniwm.app/guides/keyboard-shortcuts/), [settings](https://omniwm.app/config/settings-reference/), [app rules](https://omniwm.app/features/app-rules/) and [`omniwmctl`](https://omniwm.app/reference/cli/overview/). For scripts, use the [init.luau reference](docs/init-luau.md) in this folder.

## License

[GNU General Public License v2.0 only](LICENSE), like OmniWM itself. Copyright (C) 2026 OmniNull and the [OmniWM contributors](https://github.com/OmniNull/OmniWM/graphs/contributors).

Every source file keeps its license header. The notices of Luau and Lua are in `Sources/OmniWMLuau`, those of swift-toml and toml++ in `Resources/Licenses`. All of them must stay with every copy, and anyone who gets the app must be able to get this source code.
