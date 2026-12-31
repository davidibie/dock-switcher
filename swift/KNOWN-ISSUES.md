# Known issues — Dock Switcher Swift 2.0.12 beta

This is an experimental beta; the automated release gate is not proof of successful visual behavior across all Macs. No telemetry is collected. Please report issues with macOS version, chip/architecture, number of displays, whether automatic switching was on, and a minimal reproduction. Do not include personal Dock layouts, private screenshots, or identifying tester details.

| Issue | Observed behavior | Current status / workaround |
|---|---|---|
| Rapid swipes during Dock refresh | After changing desktop and swiping again as the Dock restarts, the screen may freeze between desktops or the wallpaper may glitch until another swipe. Reported on the development Mac on an older running build. | Open; not fixed by returning to 2.0.10 switching in 2.0.12. Disable Auto-switch with Spaces if it recurs; use manual profiles and allow each refresh to finish. |
| Intel visual glitches and stalls | A v2.0.10 beta on an Intel Core i5 Mac running macOS Sequoia 15.8.5 exhibited screen blinking, wallpaper glitches and switching stalls. | Open, needs physical retest. 2.0.11 tried adaptive restart/Space-settling policies; those changes were intentionally rolled back in 2.0.12. Both architectures compile, but Intel visual behavior is unverified. |
| Multiple displays | After a Dock restart, the physical Dock can return to the primary display or appear absent on another display. | macOS has one shared Dock. Display-specific tracking selects the layout, not a separate Dock per monitor. Use Follow display and normal Dock reveal; extended-display physical retest pending. |
| Menu-bar/editor focus | Earlier editor activation could hide the system menu bar on return to a Space. | Nonactivating panel fix was verified historically on the development Mac; retest on other macOS versions. |
| Auto-switch preference after restart | Earlier build could save Auto-switch Off following failed Space detection during startup. | v2.0.9 persistence fix retained, automated regression passed; real full reboot on multiple Macs still pending. |
| Launch at Login | Option depends on macOS ServiceManagement permission and actual installed app path. | 13 mocked checks cover enable, disable, approval and error handling. Real login/logout test pending. Install in Applications; if needed approve the app's login item in System Settings. |
| Flexible spacer | Some beta users found this option unclear. | Usability issue remains in the restored 2.0.10 editor; the v2.0.11 simplification is not part of v2.0.12. |
| Gatekeeper | The beta is ad-hoc signed, not notarized. Installation can be blocked. | If macOS warns that the file is damaged or malware, do not open it or disable protections. Consider building reviewed source locally. No claim of notarization. |

## Safe recovery

Turn Auto-switch off. With a previously captured Original profile, apply it manually and allow the Dock refresh to complete before swiping. If the menu reports an interrupted transaction, follow the explicit Restore previous Dock or Keep current Dock recovery controls. If macOS remains stuck, stop using automatic switching. Quit the app (when not busy) and restore your normal Dock via macOS. Report the exact issue. Do not disable macOS security controls.

## Verification scope

2.0.12: 31 core checks + 61 regression checks = **92 passed**; exact universal DMG and ZIP checked, signed binaries verified. Tests simulate Dock restarts, preference errors, Space transitions and login-item registration. Prior live timing measurements are historical preference-verification timings, not the latency of screen animation. See [Benchmarks](BENCHMARKS.md), [test guide](TESTING.md), [release verification](RELEASE-VERIFICATION.md) and [changelog](CHANGELOG.md).
