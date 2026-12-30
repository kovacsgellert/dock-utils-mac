<img src="assets/icon-1024.png" width="128" alt="DockUtils icon">

# DockUtils

Small utilities for the macOS Dock: a keyboard app switcher, Dock clones for your other displays and per-window Dock icons. A menu-bar app for macOS 14+, Apple Silicon and Intel.

## Features

**Dock shortcuts**
- Hold **Control+Option** for numbered glass badges on your running apps' Dock icons, then press **1–9** or **0** (the 10th app) to switch to that app.
- Press an app's number while it's frontmost to hide it. For an app with several windows, each press cycles to its next window instead.
- Badge delay, adjustable from 0 to 500 ms (100 ms by default), so quick Control+Option+letter combos don't flash badges.
- **Badges always visible:** optional small badges that stay on the Dock icons without holding anything. On the Dock clones each running app gets a card instead, with its number next to its icon (below it on a side clone), and on bottom clones optionally its name (or a window icon's window title).
- Badges follow the Dock's position (bottom, left, right), stay clear of the Dock's menus and Control+Option-clicks, and hide over full-screen apps (except on a clone you've revealed there).

**Dock clones** (off by default)
- A clone of the Dock on every display the real Dock isn't on: same apps, folders and Trash in the same order, with running indicators, unread badges and hover labels. Matches the Dock's icon size, auto-hide and light/dark look.
- **Position per display:** the bottom, left or right edge, centered or at either end, or no clone. Each display remembers its choice.
- **Size per clone:** drag a clone's separator to resize its icons, as on the Dock. Each display remembers its size.
- Clicking an item works like clicking it on the Dock. Right-click for the Dock's menu (the app's windows, Show in Finder, Show All Windows, Hide, Quit; Hide Others and Force Quit with Option). Drop files on an app or the Trash.
- Number badges show on the clones too, so the shortcuts work from any display.
- **Keep windows clear of the clones:** zoomed and tiled windows stop at a clone's edge, as at the real Dock.
- **Replace the macOS Dock:** hide the real Dock and use a clone on its display too. The Dock comes back when you turn it off, quit DockUtils or press Command+Option+D, and by itself if DockUtils crashes.

**Widgets** (on the Dock clones)
- Choose what goes after the clones' separator, in your order: the Dock's folders, Trash, the time, today's date, battery level, CPU and memory use, the weather and a Pomodoro timer, in large digits.
- The same everywhere, or different on each display.

**Window icons** (off by default, chosen per app; on the Dock clones)
- An icon for each window of the apps you choose, e.g. one per VS Code window, right next to the app's icon, each with its own shortcut number.
- Click an icon or press its number to bring that window forward. Right-click it to close the window.

**General**
- Settings window with a tab per feature, plus a menu-bar icon you can hide.
- Start at login, and a light, dark or system appearance for the settings and badges.
- Every setting lives in a plain `config.yml`, safe to edit by hand, script or sync across machines. Edits apply as soon as you save.
- Command line: `--list` the numbered apps, `--activate <n>` to switch to one.
- Install with Homebrew, a DMG or a PKG. Updates keep the Accessibility permission.

Formerly DockShortcuts (`dock-shortcuts-mac`).

![Numbered glass badges above the Dock](screenshots/dock-overlay.png)

## Dock shortcuts

1. Hold **Control+Option** — frosted number badges appear beside each running app's Dock icon (100 ms delay, so quick `Control+Option+letter` combos stay clean).
2. Press **1–9**, **0** (0 = 10th app) — the matching app activates, or hides if it's already frontmost. If the app has multiple windows open, repeat presses cycle through its windows instead of hiding (unless they have [icons of their own](#window-icons): then the app's number brings forward the window its icon stands for).
3. Release **Control+Option** — badges disappear.

Badge placement follows the Dock automatically (left / right / bottom) based on icon geometry.

## Dock clones on other displays

Optional, off by default: **Settings → Dock Clones → Show Dock clones on other displays** (or `dock_clones: true`) puts a clone of the Dock on every display the real Dock isn't on, like ExtraDock's Live Dock.

- Same items in the same order (apps, separator, folders, Trash), with running indicators, badges (unread counts) and hover labels. Matches the Dock's icon size, auto-hide (and its delay, `autohide-delay`) and by default its position (bottom/left/right).
- Over a full-screen app a clone hides and slides out when the pointer rests at its edge, as the Dock does there.
- **Position per display:** Settings → Dock Clones shows your displays as they're arranged. Click near a display's bottom, left or right edge to put its clone there, at either end or centered; click the middle of a display to make it follow the Dock again or to turn its clone off. Each display remembers its choice (by display UUID), so it comes back when you reconnect that display. Displays you haven't set follow the Dock.
- **Size per clone:** drag a clone's separator toward the screen's middle to make its icons bigger, or toward the edge to make them smaller, as on the Dock (16 to 128 pt). Each display remembers its size; right-click the separator and choose **Use the Dock's Icon Size** to follow the Dock again. Clones you haven't resized follow the Dock's icon size.
- Clicking an app presses the real Dock item, so it launches, activates or un-minimizes exactly like a Dock click. Folders and Trash open in Finder.
- Right-click (or Control-click) an app for a menu like the Dock's: its windows (pick one to bring it forward), Options → Show in Finder, Show All Windows, Hide/Show and Quit, with Hide Others and Force Quit while holding Option. Right-click the separator for DockUtils Settings or Dock Settings. Drop files on an app to open them with it, or on the Trash to move them there.
- Light or dark like the real Dock: the clones follow the system appearance, not DockUtils' own Appearance setting.
- Follows Dock changes, display connect/disconnect and rearrangement, and the real Dock moving between displays.
- The number badges (hold Control+Option, or always visible) show on the clones too, so Control+Option+number works from whichever display you're looking at. Always visible, they sit on cards: each running app's icon with its number beside it on a bottom clone, and below it on a side clone. With **Show app names and window titles** (Settings → Shortcuts), bottom clones' cards add the app's name, or a window icon's window title, cut to fit; side clones keep their width and show no names. A card is longer than an icon along the clone.
- **Keep windows clear of the clones** (on by default): zoomed, filled and tiled windows stop at a clone's edge, as they do at the real Dock.

How windows are kept clear: the real Dock reserves space by shrinking `NSScreen.visibleFrame`, which window managers, zoom and tiling size windows to, and there's no public API to reserve more. SkyLight's private `SLSSetDockRectWithOrientation` sets the Dock's reserved rect (one for all displays; every display it crosses loses that band), and DockUtils could set it, but running apps only take the new value from the broadcast (window-server notification 1201) the Dock sends after setting it, and the window server delivers that only from the Dock: only apps launched afterwards would see it. Instead, DockUtils watches other apps' windows through Accessibility (`kAXWindowResizedNotification`, `kAXWindowMovedNotification`) and shrinks a window whose edge is at (or within a 16 pt tiling margin of) the screen edge under a clone: at once, and again once a resize or move settles (for animated zoom and tiling). Window managers often only move a window into a same-sized tile, so moves count too, but mouse drags don't, so you can still drag windows over a clone. The catch: a window a shortcut puts under a clone shows there for a frame or two (longer with an animated zoom or tile) before it's pulled back.

Limitations: minimized windows aren't mirrored, folders don't pop up as stacks (or accept drops), and there's no magnification, bounce, progress bars or rearranging by dragging.

### Replacing the Dock

Optional, off by default: **Settings → Dock Clones → Replace the macOS Dock** (or `dock_clones_replace_dock: true`, with `dock_clones: true`) hides the real Dock and puts a clone on its display as well, placed like the others (Settings → Dock Clones → Position).

The Dock is hidden the usual way, not stopped: auto-hide on, with a 1000-second delay before it shows (`autohide` and `autohide-delay` in `com.apple.dock`), then the Dock is restarted. It keeps running, so Mission Control, Spaces, Command+Tab and the clones' clicks work as before. The clones auto-hide if your Dock did before it was hidden. Finder, which is always running, shows on the clones only while it has a window open (on any Space, or minimized), and the shortcut numbers skip it otherwise.

Before changing those two settings DockUtils saves their old values to `~/Library/Application Support/DockUtils/dock-backup.plist`, and it puts them back (and restarts the Dock) when:

- you turn the setting or Dock clones off, or choose **Bring Back the macOS Dock** in the menu-bar menu;
- DockUtils quits, or gets SIGTERM, SIGINT (Ctrl+C) or SIGHUP;
- DockUtils crashes or is force-quit: a small watchdog process (DockUtils' own binary, run as `dock-utils --dock-watchdog <pid>`, in Activity Monitor as `dock-utils`) waits for DockUtils to exit and restores the Dock if DockUtils didn't;
- Accessibility is turned off for DockUtils, or it can't read the Dock for 10 seconds: no clone could be shown;
- DockUtils starts and finds a backup it isn't using (e.g. after a power cut).

**Command+Option+D**, the system shortcut for Dock auto-hide, always brings the Dock back, as does turning off "Automatically hide and show the Dock" in System Settings: DockUtils sees the Dock's settings change, puts back the rest of them and leaves the Dock alone until you turn the setting off and on again.

If all else fails, from a terminal:

```sh
/Applications/DockUtils.app/Contents/MacOS/dock-utils --restore-dock
# or without DockUtils:
defaults delete com.apple.dock autohide-delay; defaults write com.apple.dock autohide -bool false; killall Dock
```

Limitations: the Dock restarts (a second without it) each time it's hidden or brought back, including at every launch and quit of DockUtils. Auto-hide for the clones follows the Dock's setting from before it was hidden: to change it, turn replacing off, change it in System Settings, and turn replacing back on.

## Widgets

**Settings → Icons & Widgets** (or `dock_clones_widgets` in config.yml) sets what the Dock clones show after their separator, in the list's order (the top row comes first: leftmost on a bottom clone, topmost on a side one). Check the ones you want and drag rows to reorder them:

- **Folders from the Dock:** the Dock's own folders and stacks (Downloads…), as on the Dock.
- **Trash:** as on the Dock; drop files on it to move them to the Trash.
- **Clock:** the time in digits, 12- or 24-hour as macOS is set (14:05 along a bottom clone; hours over minutes on a side one). Click to open Clock.
- **Calendar:** today's date: weekday and date on one line along a bottom clone (SUN 13 Dec), stacked on a side one. Click to open Calendar.
- **Battery:** a gauge and the charge (green while plugged in, red when low). Hover for time left or charging; click for Battery settings. Only on Macs with a battery.
- **CPU Usage:** all cores' combined use, updated every 2 seconds. Click to open Activity Monitor.
- **Weather:** the temperature and conditions, updated every 15 minutes, in the unit macOS is set to. Hover for what it feels like and the day's high and low; click to open Weather. Shows where your Mac is (macOS asks for permission) or the city set under **Weather for** (`weather_location`). [Weather data by Open-Meteo.com](https://open-meteo.com/).
- **Pomodoro Timer:** click to start, pause and continue. 25 minutes of focus, then a 5-minute break; 15 minutes after every fourth focus. The card's edge runs out with the time: red for focus, green for a break. Breaks start by themselves, a focus waits for a click. A sound and a notification tell you when either ends. Right-click to skip or reset. Set the lengths in Settings (`pomodoro_minutes`).
- **Memory Usage:** memory in use, as Activity Monitor's Memory Used counts it (app memory, wired and compressed), as a share of the Mac's memory. Hover for gigabytes; click to open Activity Monitor.

Each widget sits on a card of its own. Widgets take more room along the clone than an icon, so the digits stay large: wider on a bottom clone, taller on a side one. Hover the clock or calendar for the full date. Readings are only taken while a widget shows them. The weather widget is the only part of DockUtils that uses the network: while it's on a clone, it sends your approximate location (to about a kilometer) or the city you typed to Open-Meteo.com, and nothing else.

**Per display:** pick a display in the Widgets section of Settings → Icons & Widgets and turn on **Different widgets on this display** to give its clone a list of its own (starting as a copy of All Displays'). Displays without their own list show All Displays'.

Right-click a widget to open its app, for its settings (Date & Time, Battery), Remove from Dock or Widget Settings. With more than one clone, Remove from Dock takes it off that clone only (giving that display its own list). Widgets have no shortcut numbers. By default the clones show the Dock's folders and Trash, as before.

## Window icons

Optional, per app: **Settings → Icons & Widgets → Add App…** (or `window_icons_apps: com.microsoft.VSCode, …`) gives each window of the chosen apps its own icon on the Dock clones. With three VS Code windows open you get three icons side by side: VS Code's own, then one for each other window. Needs Dock clones; [replace the macOS Dock](#replacing-the-dock) to have them on every display.

- Each window icon has the app's icon and its window's title as its label, and gets its own shortcut number (Control+Option+number), counted in the clones' order.
- Clicking it, or pressing its number, brings that window forward. Right-click it for **Close Window**, or **Remove from Dock** to leave that window without an icon until it's closed.
- The app's own icon stands for its oldest window: clicking it, or pressing its number, brings that one forward. It keeps the app's unread badge.
- A window with tabs (Finder, Safari) counts as one window, whichever tab is selected.
- Window icons are the clones' own: the real Dock doesn't show them. While it's visible, its number badges skip the numbers window icons have on the clones.

How: DockUtils follows the chosen apps' windows through Accessibility (a quick poll while any is chosen) and adds an item per window to the clones, after the app's item. Windows on other Spaces keep their icons: DockUtils follows them by window number. A click raises the window through Accessibility.

Under the hood: Dock icon positions come from the Accessibility API (`AXDockItem` elements of the Dock process), key interception via `CGEventTap`, badges are borderless `NSPanel`s with `NSVisualEffectView`.

## Requirements

- macOS 14+, Apple Silicon or Intel
- Swift toolchain (`xcode-select --install` is enough; full Xcode not required)
- **Accessibility permission**: the app needs it to read Dock icon positions and listen for the Control+Option shortcut, and for Dock clones to press Dock items and resize other apps' windows. Grant it in `System Settings → Privacy & Security → Accessibility` for your terminal (or the built binary) on first run.

## Build

```sh
swift build
./scripts/test.sh   # swift test, plus the paths Swift Testing needs without Xcode
./scripts/dev-app.sh   # build and launch "DockUtils Dev.app" for testing
```

`dev-app.sh` builds a separate app (`com.kovacsgellert.dock-utils.dev`, next to an installed DockUtils) signed with a local self-signed certificate it creates in `~/.codesign-dev` on first run, so you grant it Accessibility once and the grant survives rebuilds. It shares DockUtils' config.yml; quit the installed DockUtils while testing.

## Install a released version

Via Homebrew:

```sh
brew tap kovacsgellert/tap
brew install --cask dock-utils
```

Or manually:

1. Download `dock-utils-<version>-macos-universal.dmg` from the [Releases page](https://github.com/kovacsgellert/dock-utils-mac/releases), open it, and drag **DockUtils** into **Applications**. (Prefer a guided install? Use `dock-utils-<version>-macos-universal.pkg` instead — it puts the app into `/Applications` automatically.)
2. Neither is notarized, so Gatekeeper blocks the first launch. On macOS 15 (Sequoia) and later, try to open the app once, then go to `System Settings → Privacy & Security`, scroll down and click **Open Anyway**. On macOS 14, right-click the app and choose **Open** instead.
3. Grant Accessibility permission when prompted (`System Settings → Privacy & Security → Accessibility`).
4. A settings window opens on first launch: toggle **Start automatically when you log in** if you want it always running. The window can be reopened anytime from the menu-bar icon.

### Updating

Update with `brew upgrade --cask dock-utils`, or by dragging the new version over the old one in Applications. Releases are signed with the same certificate, so the Accessibility permission carries over.

Coming from DockShortcuts: DockUtils is a new app as far as macOS is concerned (new name and bundle id `com.kovacsgellert.dock-utils`). Your `~/.config/dock-shortcuts/config.yml` is copied over on first launch. Grant Accessibility to **DockUtils**, then remove the old **DockShortcuts** entry there with **−** and delete `DockShortcuts.app` if it's still in Applications.

### Releasing

Releases are built automatically: pushing a version tag like `0.1.0` triggers the `Release` workflow, which packages the `.app`, builds the DMG, and attaches it to the GitHub Release.

Releases are signed with a self-signed certificate (no paid Apple Developer ID), stored in the `SIGNING_P12_BASE64` and `SIGNING_P12_PASSWORD` repository secrets. A stable signature is what lets macOS keep the Accessibility permission across updates; ad-hoc signatures change with every build. The workflow refuses to publish a release without it. The certificate is shared by all of the author's Mac apps (macOS keys permissions on bundle id + certificate, so apps stay separate); it was created once with `scripts/make-signing-cert.sh` into `~/.codesign/`. Keep its `.p12` and password backed up: a new certificate means every user has to grant Accessibility again. To sign a local build the same way, run `SIGNING_P12=<path> SIGNING_P12_PASSWORD=<password> ./scripts/package-app.sh`.

## Configuration file

Settings live in `~/.config/dock-utils/config.yml` — plain `key: value` pairs, safe to edit by hand or manage with scripts across machines. If `XDG_CONFIG_HOME` is set, `$XDG_CONFIG_HOME/dock-utils/config.yml` is used instead.

```yaml
start_at_login: false
show_menu_bar_icon: true
appearance: system  # system | light | dark
badge_delay_ms: 100  # 0...500
badges_always_visible: false  # persistent mini-badges on Dock icons
badges_show_titles: false  # with them: app names and window titles on the clones' cards
dock_clones: false  # clone the Dock onto your other displays
dock_clones_keep_windows_clear: true  # shrink zoomed/tiled windows out of the clones
dock_clones_replace_dock: false  # hide the macOS Dock: a clone on its display too
dock_clones_widgets: folders, clock, calendar, trash  # after the clones' separator, in order: folders, clock, calendar, battery, cpu, memory, weather, timer, trash
weather_location: Paris  # a city (Paris, or Portland, Maine); empty: where this Mac is
pomodoro_minutes: 25, 5, 15  # focus, short break, long break
window_icons_apps: com.microsoft.VSCode  # bundle ids, comma-separated: a clone icon per window
dock_clones_display_37d8832a-2d66-02ca-b9f7-8f30a301b230: left-start  # DELL U2720Q
```

The `dock_clones_display_<uuid>` lines are the per-display clone positions, written by the settings window: `bottom`, `left` or `right`, optionally followed by `-start` or `-end` (the left or top end of the edge, or the right or bottom end), `off`, or `follow` (the Dock's edge). A resized clone adds its icon size, and a display with its own widgets its list (space-separated, or `none`): `bottom-end, size 40, widgets clock calendar trash`. Displays without a line follow the Dock and show `dock_clones_widgets`. The comment names the display.

The file is created on first launch (existing installs migrate their current settings into it). Hand edits apply as soon as the file is saved, no relaunch needed. Everything is also editable from the settings window (**General → Open config.yml** opens the file); changes made there update values in place and keep your comments.


## Usage

List running Dock apps and their badge numbers:

```sh
swift run dock-utils --list
```

Activate an app by number (same as pressing it while holding Control+Option):

```sh
swift run dock-utils --activate 2
```

Bring the Dock back if DockUtils left it hidden (see [Replacing the Dock](#replacing-the-dock)):

```sh
swift run dock-utils --restore-dock
```

Run the daemon (hold Control+Option to badge, press a number to switch, `Ctrl+C` to quit):

```sh
swift run dock-utils --daemon
```

## AI usage disclosure

This app is completely vibe-coded — designed and written with an AI coding assistant, no hand-written code.

## License

MIT — see [LICENSE](LICENSE).

