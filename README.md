# LaunchGrid

A macOS app launcher in the spirit of the old Launchpad: a paged, full-screen (or windowed) grid of your apps with instant search, folders, custom ordering and global shortcuts. Written in plain Swift (AppKit + SwiftUI), with no third-party dependencies and no network access.

> **Independent project.** LaunchGrid was built as a personal project inspired by [LaunchOS](https://launchosapp.com) and has no affiliation with Remix Design Studio. No code, assets or text from LaunchOS were copied; everything here was written from scratch based on observed behavior. "LaunchOS" is a trademark of its respective owners.

> **Language note.** The app's interface is currently in Brazilian Portuguese (pt-BR).

## Features

| Area | What you get |
|---|---|
| **Open it** | Configurable global shortcut, the F4 / Launchpad key (Touch Bar), a hot corner on any corner (with an optional modifier key) and a trackpad pinch (3, 4 or 5 fingers) |
| **Navigate** | Pages with drag and momentum, arrow keys, page dots (you can slide across them), type-to-search |
| **Order** | Sort by name, date added, last opened, usage frequency, or **Custom**; dragging an icon switches to Custom |
| **Edit mode** | Press and hold an icon: icons wiggle and removable apps get a × button |
| **Dock** | Drag an app from the grid onto the Dock |
| **Folders** | Create from the context menu, drag an app onto a folder, rename, take an app out, ungroup |
| **Batch actions** | ⌘+click several apps → new folder, move to folder, or hide them all at once |
| **Layout** | Import the system Launchpad layout, export/import backups (`.lgbackup`), auto-organize into folders by category |
| **Apps** | Hide/unhide, reveal in Finder, uninstall (shows the associated files first and moves everything to the Trash) |
| **Appearance** | Full screen or window, dark background, blurred wallpaper or glass effect, configurable grid size, hide names, choose which display it opens on, menu bar icon and/or Dock icon |

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`) to build

## Install

```bash
git clone <repository-url> launchgrid
cd launchgrid
./build.sh --install
```

`build.sh` compiles with `swiftc`, assembles `LaunchGrid.app`, signs it and (with `--install`) copies it to `/Applications` and launches it. Without `--install`, the app is left in `build/LaunchGrid.app`.

About signing: macOS ties permissions (Accessibility, Full Disk Access) to the app's signature. Without a certificate, `build.sh` signs ad hoc and **you will have to grant the permissions again after every build**. To keep them, create a self-signed code-signing certificate in Keychain Access and set its name in `LG_SIGN_IDENTITY` (environment variable, or a `.build.local` file at the repo root, which git ignores):

```bash
echo 'LG_SIGN_IDENTITY="My Local Certificate"' > .build.local
```

Use `LG_ADHOC=1 ./build.sh` to force ad hoc signing. The default bundle id is `com.matheus.launchgrid`; change it in `build.sh` if you distribute your own build.

## Permissions

LaunchGrid only asks for what each feature needs, and it works without any of them (with fewer features):

| Permission | Used for | Without it |
|---|---|---|
| **Accessibility** | Global shortcut, F4 key and trackpad pinch | Those triggers don't work; everything else does |
| **Full Disk Access** | Sorting by **usage frequency** (reads macOS's app usage history) | Falls back to Spotlight's use counter |

Everything runs locally. Nothing is sent over the network.

## Usage

- **Open/close:** the shortcut set in Settings, F4, the hot corner or the pinch. `Esc` closes. Clicking an empty area also closes (configurable).
- **Main menu:** the button next to the search field → Settings, Sort By, Display Mode, Scroll Sensitivity, Layout (import/export/organize).
- **Reorder:** drag an icon. The order on screen becomes the *Custom* order (replacing a previously saved one). Hold it over a side margin to change page.
- **Add to the Dock:** drag an app onto the Dock.
- **Delete:** press and hold an icon, then click its ×. Esc or a click on an empty area leaves edit mode.
- **Folders:** right-click an app → *New folder with this app*, or drag an app onto a folder.
- **Several at once:** ⌘+click to select, then right-click.
- **Uninstall:** right-click → *Uninstall…* lists everything that will be moved to the Trash and asks for confirmation. System apps can't be uninstalled.

## Where data lives

| What | Where |
|---|---|
| Layout (order, folders, aliases) | `~/Library/Application Support/LaunchGrid/layout.json` |
| Preferences | `UserDefaults` (`com.matheus.launchgrid`) |

The layout file is versioned JSON and identifies apps by **bundle id**, so moving an app to another folder doesn't lose its position.

## How the code works

About 1,800 lines in `Sources/`, no third-party packages.

```
Sources/
├── main.swift            Entry point (accessory app: no Dock icon by default)
├── AppDelegate.swift     One overlay window per display, shortcut/F4 (event tap), scroll gestures, menu bar
├── AppStore.swift        Scans app folders; reads name, icon, category and dates (Spotlight)
├── LauncherView.swift    Model (sorting, folders, selection) and SwiftUI views (grid, cells, open folder)
├── CellInteraction.swift AppKit layer per icon: click, long press, drag and drop, context menu
├── LayoutStore.swift     JSON layout persistence keyed by bundle id; folder operations
├── LayoutTransfer.swift  Import from the system Launchpad, backup/restore, organize by category
├── UsageStats.swift      Per-app usage time (read-only SQLite)
├── Triggers.swift        Hot corner (timer) and pinch (listen-only event tap)
├── Uninstaller.swift     Finds associated files and moves them to the Trash
├── Settings.swift        Preferences (UserDefaults) and background/wallpaper
└── SettingsView.swift    Settings window
```

Design notes worth knowing:

- **Ordering model.** `LauncherModel.reorder()` builds the top-level list (apps outside folders + folders) and a flat list used for search. In Custom order, folders take part in the ordering as `folder:<id>`. In other sort modes, folders come first.
- **Folders.** A folder is an `AppItem` with `isFolder = true` and `children`. Its icon is drawn into an `NSImage` (a 3×3 grid of the inner icons), so the grid treats apps and folders the same way.
- **Usage frequency.** `UsageStats` opens macOS's usage database read-only and sums usage time per bundle id over the last 30 days. If access is denied, the app falls back to Spotlight's counter and keeps working.
- **Launchpad import.** `LaunchpadImport` reads the Dock's SQLite database (`items`, `apps`, `groups`): root → pages → apps or groups, and converts it into an order plus folders. It is strictly read-only.
- **Triggers.** F4 and the shortcut use an active event tap (so the key can be consumed). The pinch uses a listen-only tap and counts fingers. The hot corner is a 0.1 s timer over the mouse position, and it ignores "inner" corners between two displays.
- **Performance.** Icons are loaded off the main thread during the scan, and the grid only renders the current page and its neighbors.

### Environment variables (debugging)

| Variable | Effect |
|---|---|
| `LG_DEBUG=1` | Logs keys/gestures |
| `LG_LAYOUT_PATH=/path/layout.json` | Uses a different layout file (useful in tests) |
| `LG_ADHOC=1` | Makes `build.sh` sign ad hoc |
| `LG_SIGN_IDENTITY` | Code-signing certificate used by `build.sh` |

Command-line argument: `--show` opens the launcher as soon as the app starts.

## Known limitations

- The app is not notarized; on another machine macOS may ask you to allow it in *System Settings → Privacy & Security*.
- The pinch gesture and hot corner may conflict with the system's own; turn off the equivalent in macOS settings if needed.
- The pinch depends on Accessibility and hasn't been tested on every trackpad model.

## Contributing

Issues and pull requests are welcome. The project has no dependencies: `./build.sh` is all you need to build. Before opening a PR, run `swiftc -typecheck Sources/*.swift` and try your change in the UI (folders, drag and drop, hot corner).

## License

MIT — see [LICENSE](LICENSE).
