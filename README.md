# Dock Switcher

[![Swift macOS CI](https://github.com/davidibie/dock-switcher/actions/workflows/ci.yml/badge.svg)](https://github.com/davidibie/dock-switcher/actions/workflows/ci.yml)

> **Status: Active public beta (v2.0.14).** Physical Intel, older macOS, extended-display, rapid-swipe, reboot/login, upgrade/recovery, and installer-ejection retests remain open.

A native SwiftUI menu-bar utility for macOS that switches your pinned Dock apps between custom profiles, manually or automatically as you change Spaces. Separate work, study, and personal environments without rebuilding your Dock each time.

[Download public beta v2.0.14 (universal DMG)](https://github.com/davidibie/dock-switcher/releases/tag/v2.0.14-beta) · [Report an issue](https://github.com/davidibie/dock-switcher/issues/new/choose)

## Demo

[**Watch the full 59-second demonstration (MP4)**](docs/Dock-Switcher-Full-Demo.mp4)

The native profile editor lets you manage pinned apps, select layouts, and assign a profile to a desktop.

<p align="center">
  <img src="docs/profile-editor.png" alt="Dock Switcher native profile editor showing School, Work and Personal profiles and a desktop assignment" width="780" />
</p>

## Install

Requires macOS 13 or newer. The universal app includes Intel and Apple Silicon binaries and a bundled dockutil helper; no Homebrew or Hammerspoon installation is required.

1. Download `Dock-Switcher-Swift-2.0.14-universal.dmg` from the release above.
2. Open the disk image, drag **Dock Switcher Swift.app** into Applications, then quit any copy running from the image.
3. Open the installed copy from Applications and eject the disk image.
4. Open the menu-bar icon. Confirm **Save Current Dock as Original…** before switching. If upgrading, inspect **Restore Previous Dock…** first and confirm the intended baseline.
5. Select or create a profile, edit pinned apps in **Manage profiles**, and bind a desktop. Enable **Auto-switch with Spaces** only if desired.

### First launch

The beta is ad-hoc signed, not notarized. Download only from the official release, compare its SHA-256 checksum with the release notes, and verify the installed app's signature before attempting launch:

```bash
shasum -a 256 ~/Downloads/Dock-Switcher-Swift-2.0.14-universal.dmg
codesign --verify --deep --strict "/Applications/Dock Switcher Swift.app"
```

If macOS only reports an unidentified developer or that Apple cannot verify the app, read [Apple's current guidance](https://support.apple.com/en-us/102445). On macOS versions that offer it, a user who trusts and has verified the download can opt in via Privacy & Security. Do not bypass warnings that explicitly say the app is damaged, will damage the computer, or contains malware. Stop and report the exact warning instead. Do not remove quarantine attributes or disable Gatekeeper. An alternative is to review and [build the source locally](swift/README.md).

See [installation and testing](swift/TESTING.md).

## Features

- Switch profiles from a native menu-bar menu; create, rename, delete, reorder, and capture apps or spacers in a graphical editor.
- Optional automatic switching with desktop assignments, display tracking, and preserved preferences.
- Independent Original Dock backup and explicit previous-layout recovery; unassigned desktops restore the baseline when auto-switch is on.
- Validated, queued Dock updates; warm layout caching; transition guards for Mission Control and rapid switching.
- Optional Launch at Login; locally stored JSON profiles and import/export. No telemetry.

## How it works

SwiftUI supplies the menu-bar interface, AppKit hosts a nonactivating profile editor, and DockCore validates profile state, stages Dock changes with dockutil on a disposable plist, then updates the apps section of the live Dock preferences. Updates are serialized and verified, with recovery from interrupted writes. Space changes use NSWorkspace notifications and a read-only compatibility adapter for unsupported SkyLight symbols; failed lookups pause automatic switching rather than erase settings.

[Architecture and source build](swift/README.md) · [Benchmarks](swift/BENCHMARKS.md) · [Changelog](swift/CHANGELOG.md) · [Release verification](swift/RELEASE-VERIFICATION.md)

The v2.0.14 release passed 133 local automated checks (31 core, 98 regression, 4 installer-policy). Historical warm preparation was under 1 ms; seven switches had a median verified preference update of 1.862 s, not measured screen-render latency.

## Known limitations

- macOS uses one shared Dock layout. A separate simultaneous Dock per display is not supported; macOS controls where the Dock appears.
- Restarting the Dock can briefly flicker, reveal minimized windows, or interrupt animations. Rapid gestures and Mission Control need physical retesting.
- Intel and older macOS, extended displays, login/reboot, and independent installer-ejection and recovery tests remain pending. The compatibility adapter relies on undocumented OS symbols.
- Only the pinned-apps portion is switched; other Dock preferences and folders are not profile-managed.
- The public beta is not notarized or an App Store release.

[Known issues and safe recovery](swift/KNOWN-ISSUES.md)

## Roadmap

- Complete independent real-Mac regression and upgrade/recovery testing.
- Improve reliability and clarity of first launch and auto-switch transitions.
- Sign and notarize a stable public installer.

## License

Original Dock Switcher code and documentation: [MIT](LICENSE). Bundled dockutil and Swift Argument Parser retain their respective [third-party licenses and attribution](swift/Vendor/dockutil-3.1.3/ATTRIBUTION.txt).

The historical Lua/Hammerspoon version is documented in [legacy/README.md](legacy/README.md).
