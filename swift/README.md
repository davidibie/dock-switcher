# Dock Switcher Swift

A standalone native macOS menu-bar app built with Swift and SwiftUI. This is a separate rewrite of the original Lua project; the original configuration and installed version remain untouched.

## Requirements
- macOS 13 or newer; Swift toolchain/Xcode Command Line Tools to build.
- No separate dockutil, Homebrew or Hammerspoon installation is required for the downloadable app. It includes the original signed, universal dockutil 3.1.3 helper and its third-party licenses. Source builds can use the bundled helper or fall back to a locally installed dockutil.
- Optional auto-switching uses the public NSWorkspace active-Space notification and a read-only SkyLight compatibility adapter (private, unsupported macOS symbols resolved dynamically). No Hammerspoon or IPC is required. A lightweight polling fallback detects missed notifications only while auto-switch is enabled. The adapter never moves or creates Spaces and pauses auto-switch if unavailable without changing the saved choice. This implementation is for local/GitHub distribution, not an App Store build. Do not enable auto-switching in both versions simultaneously.

## Downloaded app

[Beta tester guide](TESTING.md)
Open the disk image, drag Dock Switcher Swift.app onto the Applications folder, and open the app from Applications; then eject the mounted disk image. A read-only installer copy prompts you to install first instead of starting the controller. Alternatively, unzip the ZIP and move the app to Applications. Open Start Here.html for a beginner-friendly walkthrough. Technical documentation is organized in the Documentation folder. Set up profiles and assign your own desktops in Manage profiles. Existing profile data is stored locally; the download does not contain the developer's personal settings. The beta is locally ad-hoc signed, not notarized or distributed through the App Store. macOS may require the developer to obtain notarization before smooth public distribution.

## Launch at Login
Open the menu-bar icon and toggle **Launch at Login**. Install the app in Applications first for a stable path. macOS manages this preference independently of Dock profiles; if approval is needed, the menu shows that status and links to Login Items. Disable the toggle to stop automatic launch. No registration is performed unless the user explicitly enables it.

## Build and run
```sh
DOCK_SWITCHER_TEST_HELPER="$PWD/Vendor/dockutil-3.1.3/dockutil" swift run DockCoreChecks
UNIVERSAL_BUILD=1 ./build-app.sh
open 'dist/Dock Switcher Swift.app'
```
A fresh install does not apply a profile automatically. On a later launch with auto-switch enabled, the app checks the current mapped desktop and reconciles its layout. The first launch copies legacy profiles if they are found in the original project, otherwise starts with three defaults. Numeric Space bindings are imported once from the legacy Lua configuration without executing it. The new app uses its own Application Support folder. A menu-bar picker applies profiles; Manage profiles opens the nonactivating editor panel. It stays on the desktop where opened and does not take ownership of the system menu bar. Create, rename, delete, add/remove/reorder apps and spacers, capture the current Dock, import/export JSON profiles, and bind a focused Space or select a desktop by its Mission Control order. Space identifiers can change when desktops are recreated, so the editor labels invalid mappings as stale and lets you reassign them. The app requires explicit confirmation to capture, delete or import. Auto-switch is off by default for imported/default profiles.

## Protecting your original Dock
Before its first actual change, Dock Switcher safely saves a separate Original Dock snapshot; future switches never overwrite it. Use **Save Current Dock as Original…** to confirm your baseline proactively. When automatic switching is enabled, unassigned desktops restore that baseline instead of retaining the previous profile. The apps section is shared across Spaces; folders and other Dock preferences are untouched.

If upgrading from an earlier version that already has a rolling backup, switching pauses until you confirm a baseline. **Restore Previous Dock…** restores the pre-switch backup even after a successful switch; it may not be your original. Check the result, then choose **Save Current Dock as Original…**. **Restore Original Dock…** restores the permanent snapshot and disables automatic switching. Both explicit restoration choices preserve recovery data. If an original snapshot is invalid, the app refuses further writes instead of replacing it.

## Mission Control safety
Automatic switching waits until a mapped desktop is stable and the system overview has closed. It rechecks state immediately before applying preferences and restarting the Dock; if the overview opens mid-preparation, the operation is postponed. This uses only system overlay geometry, not screenshots or window titles, and requests no new permissions. A new gesture can still start between the last check and the OS restart; rapid-swipe and Intel physical validation remain required.

## Extended displays

macOS uses one system Dock layout, not one independent Dock per monitor. With Displays have separate Spaces enabled, macOS makes the Dock available on all displays, but controls where it appears and may return it to the primary display after a restart. The app does not manipulate the pointer, change the main display or alter system settings. For distinct active desktops, choose Auto-switch: Follow focused desktop or pin a specific display in Manage profiles. Dock Switcher will then track that display's active desktop even if another display has focus. If it disconnects, the app pauses automatic switching until it returns. The nonactivating editor opens on the display where you clicked it; Bind current Space uses that display. To show the Dock on another monitor, use macOS's ordinary Dock reveal behavior. Independent simultaneous Dock layouts per display are not supported.

## Architecture
- DockCore/Profiles.swift: typed profile state, atomic persistence, validation, migration, Dock tile parsing.
- DockCore/DockEngine.swift: injectable process runner; staging on a temporary plist; validate all apps and resulting order; modify only the apps section through a fresh defaults single-key transaction, leave other Dock preferences unchanged. Back up the previous layout, restart the Dock, verify the result and restore only when safe on failure.
- DockSwitcher/App.swift: SwiftUI menu-bar and AppKit-hosted nonactivating profile editor, a main-actor controller, background Dock operations, a single in-flight apply with latest-pending request, debounced Space notifications, and unified logging.
- DockCore/ProfileEditorPanel.swift: normal-level, nonactivating editor window configuration; no global presentation or menu-bar changes.
- Tests/DockCoreTests: dependency-free executable checks for migration, persistence, input validation, tile parsing, and integration with dockutil using only a disposable plist.

## Release package
Run `./release.sh` to build, verify and package the universal app for Intel and Apple Silicon Macs. The ZIP and drag-to-Applications disk image include a beginner-friendly Start Here guide and a separate Documentation folder with third-party license notices. Built for macOS 13+, tested on the development Mac; Intel and older macOS need real hardware validation before broad public compatibility claims.

## Engineering tradeoffs
A Dock restart can briefly flicker or unminimize windows. Dock's preferences schema is not a documented public contract; dockutil is retained to generate the staged tiles. Switching requests are serialized and coalesced, not simply dropped. Profile tiles are prepared asynchronously, cached in memory by exact ordered entries, and evicted with a bounded least-recently-used policy. Cold preparation may take seconds for a long profile; a warm cache avoids all per-app dockutil subprocesses. The controller reports elapsed time. Dock restarts are serialized. The app writes and verifies only persistent-apps, then immediately terminates the current user's Dock process (SIGKILL) so a graceful shutdown cannot save its old layout over the new settings. macOS relaunches the Dock; a 1.6-second settling interval and two read-backs ensure preference stability. This can briefly interrupt Dock animations or minimized windows. No other processes are terminated. A failed write/restart attempts verified recovery only while the actual Dock is in a known transaction state. Auto-switch may retry recoverable failures with bounded backoff; manual changes are not blindly overwritten. An unresolved transaction blocks further switching until the user restores or explicitly keeps the current Dock. A manual selection forces a refresh. Preference validation is not a guaranteed visual readiness signal. Rapid switching still needs visual testing. The local benchmarks distinguish preparation, verified preference application and visual rendering; see [BENCHMARKS.md](BENCHMARKS.md). A local integration test is not equivalent to a live UI test. The read-only Space adapter uses unsupported OS symbols (the same underlying identifier lookup used by Hammerspoon) and may need maintenance after OS updates. A failed lookup temporarily pauses auto-switch while leaving manual switching available. The saved On/Off choice survives app relaunch and macOS restart; a transient Space lookup failure is retried automatically without rewriting the preference.

## Results and development history

- Warm layout preparation: below 1 ms in three original local profiles; independently reproduced with synthetic profiles at 0.37–1.94 ms.
- Seven final application switches had a median verified apply duration of 1.862 seconds (preference-level, not screen-render latency).
- 133 automated checks passed (31 core, 98 regression and 4 installer-policy checks); five consecutive controlled live switches matched the intended layout in v2.0.6. Multi-display visual validation and independent hardware testing remain pending.

[Benchmark details and reproduction](BENCHMARKS.md) · [Changelog](CHANGELOG.md)

## Third-party credits
The app bundles unmodified dockutil 3.1.3 (Apache 2.0) and includes the Swift Argument Parser license/attribution. See Vendor/dockutil-3.1.3 and the app’s Contents/Resources/ThirdParty directory.

To benchmark preparation (not live Dock rendering), run DockCoreChecks with DOCK_SWITCHER_TEST_HELPER and optionally DOCK_SWITCHER_BENCHMARK_PROFILES pointing to a local profiles JSON file. The test runner never copies personal settings into a release.

Controlled live verification on the development Mac: five consecutive cached switches (School → Personal → Work → School → Personal) succeeded, with matching preference arrays in roughly 1.65–1.67 seconds per switch; the initial layout was restored. This measures preference verification, not screen-rendered latency.

## Recovery after a failed or interrupted switch

If verification fails, Dock Switcher keeps the prior apps-array backup and records the interrupted target. Open the menu bar and choose **Restore previous Dock** if the current layout still matches one of the known transaction states, or **Keep current Dock…** to archive the original backup and accept the current layout. The app refuses to overwrite an unrelated external Dock layout during automatic recovery. This protects against known conflicting changes but cannot eliminate the small race between a read and the macOS defaults write. A force quit or power loss can interrupt an operation; reopen the app and resolve the recovery prompt before switching again.
