# Galene, the whole guide

A tiling window manager for the Mac. It puts your windows side by side, so you don't have to arrange them. *Galene* (γαλήνη) is Greek for a calm sea, and the name of a sea nymph.

It is a changed version of [OmniWM](https://github.com/OmniNull/OmniWM) 0.9.6 by OmniNull and contributors. They did not make this version and do not support it, so please don't send them questions or bug reports about it. It also has nothing to do with the video conferencing server that is called Galène.

## What you need

- a Mac with Apple Silicon and macOS 26 or later
- **Displays have separate Spaces** turned on in System Settings > Desktop & Dock > Mission Control
- no other window manager running at the same time

System Integrity Protection stays on.

## Build and install

The Command Line Tools with Swift 6.3 are enough. Xcode is not needed.

```bash
xcode-select --install                  # if you don't have the tools yet
git clone https://github.com/Kalon-apps/Galene.git
cd Galene
Scripts/package-app.sh release dev      # makes dist/Galene.app
```

Move `dist/Galene.app` to your Applications folder and open it. Then link the command, so that you can use it in the terminal:

```bash
ln -s /Applications/Galene.app/Contents/MacOS/galenectl /opt/homebrew/bin/galenectl
```

The app is signed on your own Mac without a certificate. macOS therefore asks for the permissions again after each new build.

## Permissions

| Permission | What for |
| --- | --- |
| Accessibility | to see, move and resize windows |
| Input Monitoring | for shortcuts, the mouse and the trackpad |
| Screen Recording | for the pictures in Overview, the window switcher and swipes; Galene works without it |

## Use

Open Galene again while it runs to see its settings. There is no icon in the menu bar.

The `galenectl` command does the same things from a terminal or a script:

```bash
galenectl command switch-workspace 2
galenectl command open-settings
galenectl command quit
galenectl query windows
galenectl help
```

### Move and resize with the pointer

Both are off until you choose keys for them in Settings → Mouse & Trackpad → Mouse, and both work on tiled and floating windows.

- **Move:** choose a *Left-Drag Move Modifier*, for example Option. Hold it and drag anywhere inside a window. A click without a drag still goes to the app, at the moment you let the button go.
- **Resize without a click:** give *Resize Window Under Pointer* a shortcut, for example Option+Z. Press it over a window and move the pointer: the nearest edges follow, and the neighbours take or give the space. Only the modifier has to stay down. Let it go to keep the size, or press Escape to put it back.

The same in `settings.luau`:

```lua
gestures = {
    mouseMoveModifier = "option",
},
hotkeys = {
    { id = "resizeWindowUnderPointer", binding = "Option+Z" },
},
```

### Close and hide

*Close Focused Window* closes the window in front. When it was the app's last one, the app ends too, and nothing can stop that: Galene asks the app to close and to quit, and an app that answers with a question ("Save changes?"), or whose window does not go away, is killed within a second. **Unsaved work is then lost without a warning.** An app whose windows are gone gets up to five seconds to store what it wants.

Only the window closes, and the app goes on, when

- the app has another window, also a minimized one. A question that comes up then stays, because killing the app would take the other window too
- the app lives in the menu bar or in the background
- it is the Finder, the Dock or another part of the desktop, or Kalon
- it is on the list of apps that are [always kept running](#always-keep-running)

Closing a window in the window switcher, in the overview or with `galenectl window close` only presses its close button, and never ends an app.

*Hide Focused App*, Option + Control + Q, puts the app away with all its windows and leaves it running. *Close Focused Window* has no shortcut until you choose one. A settings file from before this version keeps the shortcuts it has. Change them in Settings → Keyboard Shortcuts, or in `settings.luau`:

```lua
hotkeys = {
    { id = "closeFocusedWindow", binding = "Option+Q" },
    { id = "hideFocusedApp", binding = "Control+Option+Q" },
},
```

### Always keep running

When an app on this list quits or crashes, Galene opens it again after about three seconds, behind your other windows. That also happens when you quit it yourself: take it off the list to close it for good. Galene, Thyra and Kalon are on it from the start. Change it in Settings → General → Always Keep Running, or in `settings.luau`, by bundle identifier:

```lua
keepRunning = {
    apps = { "dev.galene.Galene", "dev.thyra.Thyra", "dev.kalon.Kalon" },
},
```

- Only an app that was running is brought back. One that is not running when Galene starts, or is not on this Mac, is left alone.
- After three ends within a minute Galene stops and tells you once. Open the app yourself, and it is kept again.
- Nothing is opened while the Mac logs out, restarts or shuts down.
- An app that is being replaced is not opened before every file of it is there, as its signature says. An app whose files were changed after it was signed is therefore not opened again either, and Galene tells you.
- Galene cannot bring itself back. Kalon does that, by the same rules, as long as Galene is on the list. For this Galene writes the list to `~/.local/state/galene/keep-running`.

**Installers and scripts** that quit an app and replace it say so first, with one line:

```bash
touch ~/Library/Caches/keep-running-paused
```

For two minutes from then on, neither Galene nor Kalon opens anything. Do it again to start the two minutes anew, or delete the file to end them. There is nothing to clean up: a pause that is forgotten ends by itself, and an app that is not running again by then is opened.

### Floating windows

*Toggle Focused Window Floating* takes a window out of the tiles and back. A window made to float takes 60 % of the width and 70 % of the height of its display and is centered, so you see at once that it floats. Move or resize it and it comes back to that place the next time you make it float, until Galene is restarted or the window floats in another way, for example in a scratchpad.

Change the size, or switch it off to keep the size of the tile, in Settings → Layouts → Floating, or in `settings.luau`:

```lua
floating = {
    resizeOnToggle = true,
    widthPercent = 60,
    heightPercent = 70,
},
```

Both numbers go from 20 to 100. Windows that float by themselves, such as dialogs, keep their own size.

### Full screen that stays in its workspace

macOS puts a full screen window into a space of its own, outside your workspaces. *Full Screen in Workspace* fills the whole display instead, without gaps, border or tab rail, and the window stays in its workspace: switch away and back and it is still there. Use it again and the window is back in its place, tiled or floating. Choose a key for it in Settings → Hotkeys.

The switches in Settings → Layouts → Full Screen:

- The green button and Control+Command+F do the same. Option+click on the green button and the menu that opens when the pointer rests on it stay as macOS made them.
- Off by default, because the window visibly goes there and back: an app that goes full screen by its own button or key is brought back once and then fills the display in its workspace. The next time you use that button or key, the window goes back to its place. An app that goes in again at once is left there. Browsers and apps built from web pages are left alone here, because they would end the full screen of the video together with that of the window; use the key or the green button for them.
- The strip beside the notch is filled too when the menu bar hides itself. An app that stays below the notch or keeps a shape of its own gets black around it.

```lua
fullScreen = {
    replacesNative = true,
    bringsAppsBack = false,
    coversNotchStrip = true,
},
```

In the splitting layout, another tiled window that opens or takes the focus ends the full screen; floating windows and dialogs lie in front of it. In the scrolling layout it stays in the strip. `galenectl query windows --fields window-id,display,covers-display` tells which window is in front in this way.

### Opening and closing the overview

The workspace in front shrinks as one picture until all workspaces are in view, and closing goes the same way back into the one you chose. While it closes, keys already go to the window you chose, and clicks to the real windows as soon as these stand in their places. Until then, for a quarter of a second at most, a click does nothing. If you closed the overview with a click, a second click at the same place does nothing either, until the picture is gone, you move the pointer or scroll, or half a second has passed, so a quick double click presses nothing in the window below. The Dock and a separate bar stay above and do not move.

Choose how it opens in Settings → Overview → Overview Animation, or in `settings.luau`:

```lua
overview = {
    animation = "zoom",
},
```

`"zoom"` is the default, `"fade"` moves nothing, and `"none"` shows the overview at once. Zoom needs Screen Recording; without it the overview fades. With animations switched off or Reduce Motion on, it is always there at once.

## Settings

Everything is in `~/.config/galene`:

- `settings.luau` holds what you choose in the settings window. You can edit it by hand too; a saved change applies at once.
- `init.luau` is optional and holds your own shortcuts and scripts. See [the init.luau reference](init-luau.md).

Coming from OmniWM? Copy your `settings.luau` and change `omniLayout` to `galeneLayout` in it. In `init.luau`, `omniwm` is now called `galene`. Settings for things that are gone are ignored.

## What is different from OmniWM

The changes were made from December 2026 on. The Git history has the date of each one.

- **Closing ends the app.** `close-focused-window` closes the window in front and, when it was the last one, also ends its app, whatever the app has to say about it: see [Close and hide](#close-and-hide). When the last window of a workspace goes away, you stay on that workspace.
- **Less in it.** The workspace bar, OmniShell and its widgets, the Dynamic Island, the Hidden Bar, the menu bar icon, the command palette with launcher and clipboard history, Menu Anywhere, app themes, Keep Awake, the drop-down terminal, and the community, welcome and update pages are gone. It never looks for new versions.
- **Made to work with a separate bar**, such as Kalon. `galenectl subscribe workspace-bar,windows-changed,layout-changed` reports every window that opens, moves, closes or gets the keyboard. The list for bars has one entry per app, always shows empty workspaces and leaves out the apps in `workspaceBar.excludedBundleIDs`.
- **Move and resize with the pointer.** The modifier for moving also works on floating windows and gives a click without a drag back to the app. A new action resizes the window under the pointer while a modifier is held, without a click.
- **A size of its own for floating windows.** A tiled window that you make float takes a set share of the display, or the place you last gave it, instead of the size of its tile.
- **Full screen that stays in its workspace.** A window fills its display without a space of its own; the green button, Control+Command+F and apps that go full screen by themselves can use it.
- **An overview that zooms.** Each workspace is one picture, wallpaper and windows together, and only its size and place change on the way in and out. Fade and None are there too.
- **Its own name.** App, command, folders and the name used in scripts are all new, so the settings of the two never mix.

The rest is meant to work as in OmniWM 0.9.6: Niri and Dwindle layouts, tabs and groups, workspaces, several displays, app rules, scratchpads, Overview, the window switcher, gestures, borders and dimming. The [OmniWM documentation](https://omniwm.app) describes these parts well; read `galenectl` where it says `omniwmctl`.

## Family

Galene works alone, and together with [Kalon](https://github.com/Kalon-apps/Kalon), the status bar, [Thyra](https://github.com/Kalon-apps/Thyra), the launcher, and [Theke](https://github.com/Kalon-apps/Theke), the file manager.

## Work on it

`make test` runs the tests. [CONTRIBUTING.md](../CONTRIBUTING.md) has the rest.

## Thanks and license

Thank you to OmniNull and all [contributors of OmniWM](https://github.com/OmniNull/OmniWM/graphs/contributors). Almost everything here is their work.

[GNU General Public License v2.0 only](../LICENSE), like OmniWM. Copyright (C) 2026 OmniNull and the OmniWM contributors. Every source file keeps its license header.

Galene also contains Luau and Lua (`Sources/GaleneLuau`), swift-toml and toml++ (`Resources/Licenses`). Their notices must stay with every copy, and whoever gets the app must be able to get this source code.
