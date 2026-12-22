<img src="docs/icon.png" width="128" alt="Tyler's icon: a tall white piece and two smaller ones on a dark plate">

# Tyler

[Español](README.es.md)

A small macOS menu bar app that puts the window in front in a half, a third or the middle of the screen, with four arrows, a floating panel or a visual menu. It also saves groups of apps, each in its place, and puts them back with one shortcut.

I was tired of apps like Rectangle and wanted my own: only what I use, as small as it can be, and mine to change. So I had it made in a couple of evenings with Claude Code. If you want it, here it is. It is about 3,200 lines of Swift in twelve files, small enough to read in one sitting and to change into yours.

<img src="docs/menu.png" width="184" alt="The menu: a grid of twelve layout diagrams in three rows, with Expand highlighted">

## Four arrows and a panel

There are five shortcuts to remember. Four are the arrows, and pressing one again gives the next size:

| Shortcut | First press | Again | And again |
| --- | --- | --- | --- |
| ⌃⌥← | Left half | Left third | Left two thirds |
| ⌃⌥→ | Right half | Right third | Right two thirds |
| ⌃⌥↑ | Expand (90 % of the screen) | Center third | Center (a smaller window in the middle) |
| ⌃⌥↓ | Restore: back to the size the window had | | |

The fifth, ⌃⌥Space, opens the panel: every position of the menu floating in the middle of the screen, each with a key under it. Press that key, or click, and the window goes there. The keys sit on the keyboard the way the diagrams sit on the panel (1 2 3 4, Q W E R, A S D F); the arrow keys and Return work too, and Esc or a click anywhere else closes it.

<img src="docs/panel.png" width="366" alt="The panel: twelve layout diagrams in three rows, each with a key under it, Center Third highlighted">

Every shortcut can be changed in Settings, any position can have one of its own, and the repeating can be turned off.

### More positions

The menu and the panel start with twelve positions. Settings → Positions shows the menu on top and, below it, everything else you can add: two thirds, fourths, three fourths, top and bottom halves, corners, sixths and Fill. Click one, or drag it up, and it joins the menu; select it there to give it a shortcut, move it or remove it. And if the one you want is not there, you draw it: drag across a small screen and that is where the window will go.

<img src="docs/positions.png" width="460" alt="Settings, Positions tab: the menu's positions on top with their shortcuts, and the ones that can be added below">

<img src="docs/editor.png" width="424" alt="The sheet to draw a position: a screen in a grid with nine of twelve columns filled">

## How small it is

Measured on the version in this repository, on an Apple silicon Mac with macOS 27:

| | |
| --- | --- |
| The app on disk | 1.0 MB |
| The download | 0.7 MB |
| Memory while it waits in the menu bar | 14 MB |
| Processor and energy while it waits | 0 |

It does nothing until a shortcut is pressed: no timers, no polling, no helper processes. The Settings window is the one heavy part (SwiftUI); it is loaded only when opened, and takes about 30 MB that stay in use until Tyler is quit.

## Install

You need a Mac with Apple silicon and macOS 13 or later. It has only been used on macOS 27.

### Download it

1. Download `Tyler.zip` from the [latest release](https://github.com/pdepablocom/tyler/releases/latest), open it, and move Tyler to your Applications folder.
2. Open it. macOS will refuse the first time, because Tyler is not signed with an Apple developer account. Go to System Settings → Privacy & Security, scroll down to the line about Tyler, and click Open Anyway.
3. Turn Tyler on in System Settings → Privacy & Security → Accessibility. Without that permission it cannot move windows.

Its icon appears in the menu bar: a tall tile with two smaller ones beside it.

### Or build it yourself

It takes one command and a few seconds, with Apple's Command Line Tools (`xcode-select --install`). Xcode is not needed.

```bash
git clone https://github.com/pdepablocom/tyler.git && cd tyler && ./build.sh
```

```bash
open build/Tyler.app
```

Then turn Tyler on under Accessibility, as above.

### Keeping the permission when you rebuild

Without a signing identity the app is signed ad hoc, and macOS treats every build as a new app: after each rebuild you have to remove Tyler from the Accessibility list and add it again. To avoid that, create a self-signed code signing certificate once (Keychain Access → Certificate Assistant → Create a Certificate…, type Code Signing) and build with it:

```bash
SIGN_ID="the name of your certificate" ./build.sh
```

## The menu

The menu bar icon opens a grid with one diagram per command. Pointing at one shows its name and shortcut on the top line; a click places the window in front. While nothing is pointed at, that line names the app whose window will move. Below the grid, "Edit Positions…" opens Settings where the menu is changed, followed by your saved workspaces and "Save Workspace…".

## Workspaces

A workspace is a list of apps, each with its place: WhatsApp in the first third and Slack in the other two, for example.

<img src="docs/workspaces.png" width="460" alt="Settings, Workspaces tab: a workspace with WhatsApp in the first third and Slack in the last two thirds">

- **Save:** arrange your windows and choose "Save Workspace…" in the menu, or "Save Current Windows as a Workspace" in Settings. Tyler saves one window per app from the ones you can see on that screen; windows buried under others are left out. A window that matches a position (a third, a half) is saved as that position; otherwise it is saved exactly where it is ("As Saved").
- **Apply:** with its shortcut (the first one gets ⌃⌥1, the second ⌃⌥2…), from the menu, or with Apply in Settings. Every app goes to its place on the screen you are using; the ones that are closed are opened and placed as soon as they have a window. The first app of the list ends up in front.
- **Edit:** in Settings → Workspaces you change the name, the shortcut and each app's position, remove apps, or add any app that is open.

Limits: it moves one window per app (the main one); a full-screen window is left alone; and if an app's window is on another Mission Control desktop, macOS switches to that desktop instead of bringing the window, because there is no public way to move windows between desktops.

## Settings

Open them from the menu (⌘,) or by opening Tyler again while it is running. There are three tabs:

- **Positions:** what is in the menu on top, and what can be added below. Select a position of the menu to change its shortcut: click the shortcut and press the new keys; Delete clears it and Esc cancels. A shortcut belongs to one command or workspace: giving it to another takes it from the first. If another app already has it, the row says so. Only the positions in the menu have a working shortcut.
- **Workspaces:** your saved groups.
- **General:** the gap between windows and around the screen (0 to 24 pt), how much Expand takes (70 to 100 %), how much Center takes (40 to 80 %), the shortcut that shows the panel, whether pressing a shortcut again changes the size, Launch at login, and a button that restores the default menu, shortcuts and sizes (workspaces and the positions you drew are not touched).

The values are kept in the app's preferences (`defaults read com.pdepablo.tyler`).

## From a terminal

While Tyler is running, the same executable passes it commands and prints what happened:

```bash
build/Tyler.app/Contents/MacOS/Tyler status
```

```bash
build/Tyler.app/Contents/MacOS/Tyler left-half
```

- `status` says whether it has Accessibility access, where its icon is, and which shortcuts the system refused.
- `shortcuts` lists every command's shortcut.
- `settings` opens the Settings window, and `panel` opens or closes the panel.
- `workspaces` lists the saved workspaces, `capture` says which windows it would save right now (without saving anything), and `apply <name>` applies one.
- A command's id (`first-third`, `left-half`, `last-three-fourths`, `top-right`, `restore`… any position of the library, in the menu or not) moves the window in front and reports from where to where.

To look at the interface without opening it, `Tyler --render-ui <folder>` draws the menu's grid, the panel, the three Settings tabs and the drawing sheet into PNGs.

## Make it yours

| File | What it does |
| --- | --- |
| `Sources/Layout.swift` | The library of positions, their default shortcuts, the rings a repeated shortcut walks, and the geometry |
| `Sources/Settings.swift` | What is saved: the menu, shortcuts, drawn positions, gap, sizes and workspaces |
| `Sources/WindowMover.swift` | Reads and moves windows through the Accessibility API; saves and applies workspaces |
| `Sources/HotKeys.swift` | Global shortcuts |
| `Sources/Picker.swift` | The grid of positions, small in the menu and large with keys in the panel, and the diagram of each position |
| `Sources/Panel.swift` | The floating panel that ⌃⌥Space opens |
| `Sources/SettingsWindow.swift` | The Settings window and the sheet to draw a position (SwiftUI, loaded only when it opens) |
| `Sources/AppDelegate.swift` | The menu bar menu and the launch |
| `Sources/Icon.swift` | The menu bar icon and the app icon, both drawn in code |
| `Sources/Remote.swift` | The commands that arrive from a terminal |
| `Sources/SelfTest.swift` | Checks of the geometry, run by `build.sh` |
| `Sources/main.swift` | Decides between the app, a terminal command and the build's own tools |

A new position is one line in `Commands.library` in `Layout.swift`: it shows up in the library, in workspaces and in the terminal. `Commands.defaults` is what the menu starts with and `Commands.rings` is what a repeated shortcut walks. The icon's glass is a handful of numbers in `Icon.Glass`.

## License

MIT. See [LICENSE](LICENSE).
