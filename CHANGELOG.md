# Changelog

## 3.1.1

### Fixed

- Window icons: tabs of one window (in Finder, for example) no longer get
  an icon each
- Window icons: clicking the app's own icon, or pressing its number, brings
  forward the window it stands for. It used to be whichever window the app
  had active last, such as a Teams meeting instead of the main window
- Window icons: the app's own icon stands for its oldest window after
  DockUtils restarts too, not for the one in front
- DockUtils shows in the Dock, on the clones and in Command+Tab while its
  Settings window is open
- Dock clones and badges no longer stay over a full-screen VLC video, or
  other apps that go full screen by covering the display with a borderless
  window instead of moving to a Space of their own
- Apps that take a while to launch, such as Spotify, keep clear of the
  clones too: DockUtils gave up watching their windows after one try, and
  missed windows opened before it

## 3.1.0

### New

- Pomodoro timer widget: click to start or pause; the card's edge runs
  out with the time. A sound and a notification when a focus or break
  ends. Lengths in Settings → Icons & Widgets (`pomodoro_minutes` in
  config.yml)
- Weather widget: temperature and conditions where your Mac is, or in a
  city set in Settings → Icons & Widgets (`weather_location`). Data from
  Open-Meteo.com, asked for only while the widget is on a clone

### Changed

- Each widget sits on a card of its own, so neighbors no longer run
  together. On side clones the battery, CPU and memory percentages are a
  little smaller to fit

## 3.0.1

### Fixed

- While the clones replace the Dock, its display no longer keeps a
  Dock-sized strip reserved: maximized and tiled windows there stopped
  that far from the Dock's edge. A Dock that starts auto-hidden kept the
  space the one before it held until told again that auto-hide is on;
  DockUtils now does that each time the Dock starts
- Dock restarts (by DockUtils, a crash or `killall Dock`) are noticed
  again: macOS announces no launch for the Dock

## 3.0.0

### New

- Widgets: battery level, CPU usage and memory usage. Click battery for
  Battery settings, CPU or memory for Activity Monitor; hover for details
- Widgets per display: Settings → Icons & Widgets → pick a display and
  turn on Different widgets on this display. Stored in config.yml after
  the display's placement: `bottom, widgets clock calendar trash`
- Always-visible badges on the Dock clones: each running app on a card
  with its number next to its icon (below it on a side clone), and on
  bottom clones optionally its name or window title (Settings →
  Shortcuts → Show app names and window titles, `badges_show_titles` in
  config.yml)

### Changed

- Settings has four tabs instead of six: General (with About), Shortcuts,
  Dock Clones, and Icons & Widgets (widgets and window icons together)
- The calendar widget shows the weekday and date on one line along a
  bottom clone
- Removing a widget from a clone's menu takes it off that clone only
  when there are several

### Fixed

- Windows snapped to a bottom quarter with a window manager (Vorssaint's
  Control+Option+J/K) no longer leave a gap the clone's depth above them

## 2.6.0

### New

- Widgets: choose what the Dock clones show after their separator, and
  in which order, in Settings → Widgets: the Dock's folders, Trash, the
  time and today's date. Clock and calendar show large digits, in a
  slot wider than an icon on a bottom clone and taller on a side one;
  click them to open Clock or Calendar, hover for the full date. Stored in
  config.yml as `dock_clones_widgets`; by default the clones show the
  Dock's folders and Trash, as before
- Dock clones: resize each clone on its own by dragging its separator,
  as on the Dock. Each display remembers its icon size (stored in
  config.yml after its placement: `bottom-end, size 40`); right-click
  the separator and choose Use the Dock's Icon Size to follow the Dock
  again

### Changed

- The settings window is wider, so all its tabs fit in the toolbar

## 2.5.0

### New

- Dock clones: replace the macOS Dock. Settings → Dock Clones →
  Replace the macOS Dock hides the real Dock and puts a clone on its
  display too. The Dock comes back, with its settings as they were, when
  you turn this off, choose Bring Back the macOS Dock in the menu-bar
  menu, press Command+Option+D or quit DockUtils, and by itself if
  DockUtils crashes. `dock-utils --restore-dock` brings it back from the
  command line. Stored in config.yml as `dock_clones_replace_dock`.
  Finder shows on the clones only while it has a window open

### Changed

- Window icons are now on the Dock clones only, right next to their
  app's icon (they used to sit after the Dock's kept apps), labeled by
  their window's title. Their shortcut numbers follow the clones'
  order. The real Dock no longer shows them: no more helper apps in the
  Dock, Command+Tab or Application Support. Remove from Dock replaces
  quitting a window's icon
- DockUtils quits cleanly on SIGTERM, SIGINT and SIGHUP (e.g. Ctrl+C
  on `--daemon`)
- Dock clones stay over full-screen apps, hidden until the pointer rests
  at their edge, as the Dock does there, instead of disappearing
- Auto-hidden Dock clones wait for the Dock's own reveal delay
  (`autohide-delay`) before sliding out, instead of popping out at the
  slightest touch of the edge
- Settings: ⌘W closes the window, ⌘Q quits and ⌘, opens it while it's
  open, text fields take the usual editing shortcuts, and the window
  opens where you last left it instead of centered
- The menu-bar menu reads Settings… ⌘, and Quit DockUtils ⌘Q
- config.yml accepts quoted values (`appearance: "dark"`)
- Keep windows clear of the clones: a window a shortcut or window
  manager puts under a clone is pulled back at once, instead of 0.15 s
  after its last move or resize, so it barely shows there

### Fixed

- An auto-hidden Dock clone no longer slides away from under the
  pointer when an app launches or quits or a badge changes
- A Dock clone's hover label no longer stays stuck on screen when the
  Dock changes while the pointer is over an item; clones update their
  icons in place instead of being rebuilt on every launch, quit and
  unread count
- Control+Option badges no longer stay on screen when the release is
  missed (e.g. typing in a password field)

## 2.4.0

### New

- Window icons: a Dock icon for each window of the apps you choose in
  Settings → Window Icons, e.g. one per VS Code window. Each gets its
  own Control+Option number and shows on the Dock clones too; click it
  or press its number to bring that window forward, right-click it to
  close the window. The app's own icon stands for its oldest window;
  the others' icons sit after the Dock's kept apps, labeled "Visual
  Studio Code 2" and so on (the clones show the window's title). Quit a
  window's icon to leave that window off the Dock until it's closed.
  Stored in config.yml as `window_icons_apps`

### Fixed

- An empty setting in config.yml followed by its comment no longer reads
  the comment as its value

## 2.3.2

### Changed

- The Dock shortcuts are now on Control+Option instead of Option: hold
  Control+Option for the number badges, then press a number to switch
  apps. Option on its own, and Option+digit, go back to typing
  characters like ™ and £

## 2.3.1

### Fixed

- Always-visible badges on a bottom Dock or Dock clone are back on the
  icon's top-left corner: on the top right they covered the unread
  counts of apps like Teams and Outlook

## 2.3.0

### New

- Dock clones: right-click an app for a menu like the Dock's: its
  windows (pick one to bring it forward), Options → Show in Finder,
  Show All Windows, Hide and Quit, with Hide Others and Force Quit while
  holding Option. Right-click the separator for DockUtils Settings or
  Dock Settings

### Changed

- Dock clone menus open beside the bar, centered on the item, like the
  Dock's, instead of at the pointer
- Always-visible badges on a bottom Dock sit on the icon's top-right
  corner

### Fixed

- Always-visible badges on a bottom Dock clone sit at the bar's top
  edge instead of low over the icon
- Badges no longer cover the Dock's or the clones' right-click menus

## 2.2.0

### New

- Dock clones: choose where the clone goes on each display, from a map
  of your displays in Settings → Dock Clones: the bottom, left or right
  edge, centered or at either end, or no clone at all. Each display
  remembers its choice and gets it back when it's connected again;
  displays you haven't set follow the Dock, as before. Stored in
  config.yml as one `dock_clones_display_<uuid>` line per display

### Fixed

- Dock clones update when a different display is connected in the place
  of one with the same size

## 2.1.0

### New

- Runs on Intel Macs too: releases are a universal app. The downloads
  are now named `dock-utils-<version>-macos-universal.dmg` / `.pkg`
- Dock clones: right-click (or Control-click) an item for Hide/Show,
  Show in Finder and Quit; drop files on an app to open them with it, or
  on the Trash to move them there
- Settings shows an Accessibility warning on every tab while the
  permission is missing, with a button to System Settings
- Settings → General → Open config.yml

### Changed

- No badges while a mouse button is down, so Option-click and
  Option-drag (copying in Finder, duplicating in design apps) don't
  flash them over the Dock
- Dock clones follow the system's light/dark setting, like the real
  Dock, rather than DockUtils' own Appearance setting
- Changing a setting in the settings window keeps your comments and
  layout in config.yml
- Badge delay moves in 25 ms steps
- Running apps in the Dock's recent-apps section get numbers too
- The Dock is read once for the clones and always-visible badges
  together, not once per feature

### Fixed

- Apps past the 10th no longer get badges: the 11th showed "1", but
  Option+1 switched to the first app
- Holding Option+number no longer keeps cycling windows or flipping the
  app between hidden and shown
- The Option-hold badges could stay on screen after Option was released
- Badges land on the right side of the icons when the Dock is on a
  display other than the main one
- Always-visible badges redraw when the appearance switches between
  light and dark
- Option+digit is only taken when an app has that number, so keyboard
  layouts that type `[ ] | { }` with Option+digit keep working
- An unresponsive app can no longer stall badges and Dock clones for
  seconds at a time
- Start at login no longer turns itself back on at launch after being
  switched off in System Settings → General → Login Items; Settings
  explains how to allow it there instead

## 2.0.3

### Fixed

- Shortcut badges and Dock clones no longer show over a full-screen app
  (e.g. a full-screen video). They join every Space, so they stayed on top
  of full-screen Spaces too, where the real Dock hides. Now each display
  showing a full-screen app gets neither badges nor a clone, and both come
  back when it leaves full screen

## 2.0.2

### Fixed

- Settings opens in front of other windows when opened from the menu-bar
  icon (or after clicking the running app): the app is a menu-bar agent
  (`LSUIElement`), so ordering the window front while the app was inactive
  parked it behind the frontmost app's windows, with no Dock icon to bring
  it forward again. Opening Settings now activates the app first (which
  keeps it out of the Dock) and then raises the window above every other
  app

## 2.0.1

### Fixed

- Keep windows clear of the clones also works for window managers that
  only move a window (to a same-sized tile, or to another display), such as
  Vorssaint's quarter shortcuts. Dragging a window with the mouse still
  leaves it over a clone

## 2.0.0

DockShortcuts is now **DockUtils**: the number shortcuts plus a new,
optional Dock clone on every other display.

### New

- Dock clones (Settings → Dock Clones, off by default): a clone of the
  Dock on every display the real Dock isn't on, with the same items in
  the same order, running indicators, app badges (unread counts) and
  hover labels. Follows the Dock's position (bottom, left, right), icon
  size and auto-hide, and keeps up with apps launching, quitting, being
  pinned or reordered, and with displays being connected or rearranged.
  Clicking an icon behaves exactly like clicking it in the Dock
- Keep windows clear of the clones (on by default): zoomed, filled and
  tiled windows stop at a clone's edge, as they do at the real Dock
- Number badges also show on the Dock clones, so Option+number works
  from whichever display you're looking at

### Changed

- Renamed to DockUtils (`dock-utils-mac`, bundle id
  `com.kovacsgellert.dock-utils`, Homebrew cask `dock-utils`)
- Settings window has tabs: General, Dock Shortcuts, Dock Clones and
  About
- Always-visible badges on a side Dock sit at the icon's bottom corner
  facing the screen center, as close to the Dock's edge as fits (top-left
  for a bottom Dock, as before)
- Reacts to changes as they happen instead of polling: config.yml edits,
  Dock changes and the Accessibility permission being granted
- App icon: white dots and bar for more contrast

### Fixed

- Option+number restores an app's minimized window instead of hiding the
  app
- Always-visible badges stay on screen with the Dock on the left (macOS
  reports a left Dock's icon positions mirrored)

### Upgrading from DockShortcuts

macOS treats DockUtils as a new app. `brew upgrade` moves the
`dock-shortcuts` cask to `dock-utils`; for manual installs, delete
`DockShortcuts.app`. Then grant Accessibility to **DockUtils** and remove
the old **DockShortcuts** entry there. Settings, including start at
login, are copied from `~/.config/dock-shortcuts/` on first launch.

## 1.3.0

- No changes since 1.3.0-beta1

## 1.3.0-beta1

- Settings: Quit DockShortcuts button, so the app can be closed even with
  the menu bar icon hidden
- Releases are signed with a stable self-signed certificate, so macOS keeps
  the Accessibility permission across updates. Updating to this release from
  1.2.0 or older still needs one re-grant (see README → Updating)
- README: first-launch steps for macOS 15+ (Open Anyway)

## 1.2.0

- No changes since 1.2.0-beta1

## 1.2.0-beta1

- Option+number only triggers with Option alone: combos that add Cmd, Ctrl
  or Shift (e.g. Option+Cmd+Ctrl+4) pass through to other apps, and badges
  hide while those modifiers are held

## 1.1.0

- Repeat-pressing an app's number cycles through its windows when it has
  several open (instead of hiding it)
- Dev builds no longer touch the start-at-login item; the toggle is
  disabled there

## 1.0.0

- Rename to DockShortcuts (`dock-shortcuts-mac`): new bundle id
  `com.kovacsgellert.dock-shortcuts`, settings migrate automatically
  from the old config location

## 0.2.0

- Always-visible: holding Option no longer pops badges out (no visible change)
- Disable badge-delay slider when always-visible is on

## 0.2.0-beta1

- Always-visible Dock badges with live Dock tracking
- Settings: always-visible toggle, Appearance moved last

## 0.1.4

- Restore minimized Finder windows on switch

## 0.1.3

- Show app icon at top of README
- Versioned installer filenames

## 0.1.2

- Fix settings group boxes staying dark in light mode

## 0.1.1

- Fix `.pkg` to always install into `/Applications`

## 0.1.0

- Add app icon + menu-bar template (code-rendered)
- Wire custom icon into the `.app` bundle and menu bar
- Show settings window on reopen (Spotlight/click while running)
- Add show/hide menu-bar icon setting
- Retain status item, apply menu-bar visibility live
- Lay settings out as a grid: labels left, controls right
- Add About section in settings: author + repo link
- Restyle settings macOS-style: icon header, grouped sections
- Portable `~/.config` YAML settings store + configurable badge delay
- Settings: delay slider, disk-backed refresh, layout overflow fixes
- Add `--no-accessibility` flag for headless UI testing
- Group name + repo link under an About section
- Fix settings launch crash, footer centering, row rhythm
- Unify settings alignment: About leading, even row heights
- Show app name (+ version) as menu-bar menu header
- Menu-bar icon: mini dock with badge dots instead of 1-disc
- Match app icon to menu-bar motif; show version in settings
- Honor `XDG_CONFIG_HOME` for the config file location
- Add dock overlay screenshot to README
- Ship the app: `.app` bundle, DMG installer, settings, themes
- Open a new Finder window when switching to Finder with none open
- Add `.pkg` installer that puts the app into `/Applications`
- Hold Option to badge Dock icons, press number to switch apps
- Move sources to `src/`, add README, MIT license, AI disclosure
- Tag-triggered release workflow with install docs
