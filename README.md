# TidyGrid

A small menu bar app for macOS 12+ that works like the retired Window Tidy:
drag any window by its title bar, a row of layout icons pops up, drop the window on one and it snaps into place.

- **Layouts**: as many as you like, each with its own grid. Edit them in Settings → Layouts (drag across the grid to choose the area).
- **Multiple screens**: the icons follow the cursor to whichever screen you drag onto, and the layout is applied there.
- **Follow Mouse**: optionally the icons pop up right below the cursor instead of at a screen edge: to its right on the left third of the screen, centered in the middle, to its left on the right third.
- **Option key**: hold it to hide the icons while dragging (or switch to "show only with Option").
- **Quick Layout** (⌃⌥Space or the menu): drag across a grid to place the active window once, without saving a layout.
- **Move Active Window to This Screen**: rescues windows stuck on a disconnected display.
- **Shortcuts** (optional): ⌃⌥⌘1–9 apply the first nine layouts.
- **Arrangements**: "Save Arrangement…" in the menu stores the position of every open window under a name
  (Home, Office, …), "Restore Arrangement" puts them back. Windows are matched by app and title. Apps that
  aren't running and minimized or full screen windows are skipped. A window whose screen is gone is scaled onto
  the main screen.

TidyGrid needs Accessibility access (System Settings → Privacy & Security → Accessibility).

## Install

```bash
brew tap bombadiltom/tap
brew trust --cask bombadiltom/tap/tidygrid
brew install --cask bombadiltom/tap/tidygrid
```

Or download `TidyGrid-<version>.zip` from [Releases](https://github.com/bombadiltom/tidygrid/releases) and move the app to Applications.
Releases are signed with a Developer ID and notarized by Apple, so they open without warnings.

Then allow TidyGrid under Accessibility. Layouts and settings are per Mac.

## Build

```bash
./build.sh                          # builds build/TidyGrid.app (Apple silicon + Intel)
./build.sh install                  # also copies it to /Applications and starts it
./build.sh deploy macmini macmini2  # installs and starts it on other Macs over SSH
./build.sh release                  # notarizes it, publishes a GitHub release and updates the Homebrew cask
```

`release` needs a clean, pushed HEAD, a "Developer ID Application" certificate and a notarytool keychain profile
(see the top of `build.sh`). It uses the version in `Resources/Info.plist`: bump `CFBundleShortVersionString`
for a new release; re-running with the same version replaces the zip in the existing release.

Every build is signed with the same certificate (Developer ID, else Apple Development), so the Accessibility
permission survives rebuilds and switching between Homebrew and local builds.

## Diagnostics

```bash
pkill -x TidyGrid; open -a /Applications/TidyGrid.app --args --self-test com.apple.finder
```

moves Finder's front window through every layout on every screen, then saves and restores an arrangement of all
open windows, and writes wanted vs. actual frames to `~/Library/Logs/TidyGrid-selftest.log`. Launch it with `open` so macOS checks TidyGrid's Accessibility access,
not the terminal's.

## License

MIT, see [LICENSE](LICENSE).
