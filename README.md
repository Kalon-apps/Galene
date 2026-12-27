<img src="docs/icon.png" width="128" alt="A boat with a painted eye lies among the reeds">

# Galene

A tiling window manager for the Mac. Windows find their own place, so you don't have to arrange them. *Galene* (γαλήνη) is Greek for a calm sea.

<table>
<tr><td width="50%"><img src="docs/pictures/tiles.jpg" alt="Side by side"><br>Side by side</td><td width="50%"><img src="docs/pictures/row.jpg" alt="A row you scroll through"><br>A row you scroll through</td></tr>
<tr><td width="50%"><img src="docs/pictures/float.jpg" alt="One window that floats"><br>One window that floats</td><td width="50%"><img src="docs/pictures/full.jpg" alt="Full screen, in its own workspace"><br>Full screen, in its own workspace</td></tr>
</table>

<sub>Put together from pictures of real windows.</sub>

## Features

- **Scrolling layout** like niri
- **Dwindle layout** like Hyprland
- **Workspaces**, also across several displays
- **Tabbed columns**
- **Floating windows** and scratchpads
- **Window rules** for each app
- **Overview** with zoom
- **Window switcher**
- **Auto-restart** for apps you always want running
- **Mouse move and resize** with a modifier key
- **Trackpad gestures**
- **Full screen inside a workspace**
- **Gaps, borders and inactive window dimming**
- **Undo** for layout changes
- **Key modes** like submaps in Hyprland
- **Custom hotkeys** for every action
- **Luau scripting**
- **Command line tool** `galenectl` with events, for bars and scripts
- **No need to disable SIP**

## Install

You need a Mac with Apple Silicon and macOS 26 or later.

```sh
brew tap kalon-apps/tap
brew trust kalon-apps/tap
brew install --cask galene
```

Or take the disk image from the [releases](https://github.com/Kalon-apps/Galene/releases) and drag the app into Applications.

macOS stops it the first time, because it is not registered with Apple. Open it once, then go to System Settings, Privacy & Security, and click **Open Anyway**.

Galene needs Accessibility and Input Monitoring. Screen Recording is only for the pictures when you zoom out. Turn on **Displays have separate Spaces** in System Settings, and quit any other window manager.

To build it yourself, see the [guide](docs/guide.md).

## Where it comes from

Galene is a changed version of [OmniWM](https://github.com/OmniNull/OmniWM) 0.9.6 by OmniNull and its [contributors](https://github.com/OmniNull/OmniWM/graphs/contributors). Almost everything here is their work. Thank you. They did not make this version and do not support it, so please send questions about Galene here. What was changed is in the [guide](docs/guide.md#what-is-different-from-omniwm).

## Family

Works alone. Better together.

<table><tr><td align="center"><a href="https://github.com/Kalon-apps/Kalon"><img src="docs/family/kalon.png" width="56" alt=""><br>Kalon</a><br><sub>the bar</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Thyra"><img src="docs/family/thyra.png" width="56" alt=""><br>Thyra</a><br><sub>the launcher</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Theke"><img src="docs/family/theke.png" width="56" alt=""><br>Theke</a><br><sub>the file manager</sub></td><td align="center"><a href="https://github.com/Kalon-apps/Galene"><img src="docs/family/galene.png" width="56" alt=""><br>Galene</a><br><sub>the window manager</sub></td></tr></table>

## Licence

[GPL-2.0 only](LICENSE), like OmniWM. Copyright (C) 2026 OmniNull and the OmniWM contributors. Luau, Lua, swift-toml and toml++ have their own licences, in `Sources/GaleneLuau` and `Resources/Licenses`.
