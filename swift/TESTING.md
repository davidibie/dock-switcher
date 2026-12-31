# Dock Switcher Swift — beta test guide

## v2.0.14 installation regression
Open the DMG and double-click the app before dragging it into Applications; expect an install-first prompt and quit, not a running controller. Drag into Applications, launch that copy, eject the DMG, verify profiles remain available.

## v2.0.14 original-layout regression
1. Start with a distinctive original Dock; do not assign Desktop 1.
2. Assign Desktop 2 a different profile, enable auto-switch, switch to Desktop 2, then return to Desktop 1. Expect the original layout to be restored automatically.
3. Switch several times, quit/reopen, then manually restore Original; verify the saved layout and automatic switching Off.
4. Upgrade an older beta with a rolling backup but no saved Original. Confirm no switch is allowed until the baseline is deliberately saved. Check Restore Previous Dock, save the desired original, then enable automatic switching.
5. Corrupt an isolated backup fixture: switching must fail safely. Do not modify a real user's saved backup for testing.

## v2.0.13 Mission Control candidate
1. With auto-switch enabled, open Mission Control; navigate between mapped desktops without exiting the overview. The Dock should not restart, and the menu can indicate a wait.
2. Close Mission Control and wait for the final desktop to settle; verify only its profile applies. Repeat by rapidly reversing an ordinary Space swipe while the profile is preparing.
3. Try while a cold profile is staging, and with pinned/external displays and Intel. If artifacts persist after refresh starts, disable auto-switch and report the reproduction; the OS check-to-restart race remains possible.
4. On macOS 27 the developer verified the system WindowManager overlay appears with the spaces strip and full overview and disappears on exit; no window content or titles were captured. Automated regression simulates transitions; the candidate still requires real physical visual validation.

## v2.0.12 login-item verification
- Automated mock coverage: off on fresh startup, explicit enable/disable, idempotence, pending approval/cancellation, external changes, failures/retry and unavailable status.
- Manual test on installed app: enable Launch at Login, confirm System Settings > General > Login Items; log out and back in; toggle off and repeat. Do not register a temporary or disk-image copy. Re-test fast swipes on real Macs; restoring v2.0.10 does not resolve its known Dock-restart animation race.


This version is a local beta for macOS 13 and later. It bundles dockutil and does not require Homebrew or Hammerspoon. It is not notarized. If your Mac blocks the app or displays an unexpected security warning, stop and let the developer know the exact message; do not change your Mac's security settings to accommodate the test. A developer can also build the reviewed source locally once it is available.

## Quick test (5–10 minutes)
1. Open the disk image and drag Dock Switcher Swift onto Applications (or unzip the ZIP and move the app there). Open Start Here.html for a plain-language guide. Launch the app from Applications and look for the small Dock icon in the menu bar.
2. Click Save Current Dock as Original in the menu. Confirm the current Dock is the intended default.
3. Click Work or School in the app, wait two to three seconds and verify that the Dock apps have changed. Click Restore Original Dock to restore your preferred layout.
4. Optional: use Mission Control to create or select two desktops. Open Manage Profiles, select a profile, use Assign desktop to map it to one of your desktops, then assign another profile to the other desktop.
5. Enable Auto-switch with Spaces and swipe between those two desktops. Wait two to three seconds after each switch; try three switches and look for the correct Dock each time.
6. With Manage Profiles open, swipe to a different desktop and return. Check the system menu bar remains visible and that the editor stays on the desktop where you opened it.
7. Choose Restore Original Dock to disable Auto-switch and restore your Dock. Quit the app from its menu. If you encounter a mismatch, use Original before quitting and report it.

A brief Dock flicker is expected because macOS relaunches its Dock process. Stop the test if the app behaves unexpectedly.

## Extra checks by device
- **First-time or nontechnical user:** Can you unzip, find the icon, capture and restore your Dock without a developer's help? Note where the instructions are confusing.
- **Intel Mac:** Verify the app opens on an Intel Mac with macOS 13 or later. Try manual switching and automatic switching. Report the macOS version and any compatibility/security warning.
- **Multiple monitors:** Test the desktop picker on both displays. Map different desktops on each, switch focus between displays and check that the global Dock matches the focused mapped Space. Try pinning the external display and switching its desktops while another display has focus. Unplug and reconnect the monitor, confirming automatic switching pauses and resumes. The physical Dock is shared and its location is controlled by macOS. Test one unassigned desktop as well; it should restore the saved original layout. Open the editor on one display and switch Spaces.
- **Earlier Apple Silicon Mac:** Test on M1, M2, M3 or similar and record switch durations reported in the menu (prefer five switches, two seconds apart).

## Send feedback
- Mac model or chip (Apple menu → About This Mac), macOS version, number of monitors.
- Can you open the app? Did it require additional installation? Any warning?
- Manual switch: pass/fail. Automatic switch: pass/fail/not tried. Restore original Dock: pass/fail. Menu-bar/editor: pass/fail/not tried.
- Typical reported switching time, number of switches tested, and one thing that could be improved.
- If comfortable, report a screenshot of the error only; avoid sharing personal app/profile information. No telemetry is collected by the app. Individual tester details should be kept private unless they consent to publication.


## Extended-display regression checklist (v2.0.8)

Record results separately for the built-in screen and each connected monitor.

1. Connect an external display in extended, not mirrored, mode. Record which display is primary and whether Displays have separate Spaces is enabled in System Settings.
2. Leave the laptop on a Work desktop and select a different profile's desktop on the external display. Open Manage Profiles from the external display: the editor should appear there, and Bind current Space should bind that external desktop, not the laptop desktop.
3. Select Auto-switch: Follow focused desktop; move focus between displays and verify the profile follows the focused mapped desktop.
4. Pin the external display instead. Keep the laptop on Work and switch between two mapped desktops on the external display. The expected global layout follows the external display even if the laptop keeps focus.
5. Observe the physical Dock location after each restart. If it returns to the primary display, try the ordinary macOS Dock reveal gesture at the external display's Dock edge. One shared system Dock is a platform constraint; two simultaneous independent Dock layouts are not expected. Record an unrecoverable missing Dock separately from an incorrect profile.
6. Disconnect and reconnect the external display while pinned. Confirm automatic switching pauses while absent and resumes on reconnection; manual selection should remain available.
7. Repeat with two external monitors if available. Also verify that the menu bar remains visible when returning to the editor's originating Space and that unmapped desktops do not unexpectedly apply another profile.

## Auto-switch restart regression (v2.0.9)

1. Enable Auto-switch with Spaces, quit Dock Switcher and reopen it. Confirm it remains On and switches mapped desktops.
2. Restart the Mac and reopen Dock Switcher if it does not launch automatically. Confirm the toggle remains On even if Spaces are temporarily unavailable at login; when the desktops are available, switching resumes.
3. Turn the toggle Off, quit, relaunch and repeat a restart. Confirm it stays Off and moving between desktops does not change the Dock automatically.
4. If pinned to an external display, disconnect/reconnect while On. Confirm it retains On, pauses, and resumes. User settings and desktop mappings must stay unchanged.

## Release validation matrix

| Environment | Priority | Status |
|---|---|---|
| Development Apple Silicon Mac, single display | Profile editing, switching, menu-bar regression | Visually confirmed for v2.0.7; automated checks pass for v2.0.8 |
| Development Mac with extended TV | Display-specific binding, pinned-display tracking, physical Dock visibility | Original issue reported; v2.0.8 regression checks pass; visual retest pending |
| Nontechnical first-time Apple Silicon user | Installation, permissions, capture/restore, ease of use | Pending |
| Intel Mac (macOS 13+) | Installation and actual hardware compatibility | Beta feedback: full-screen blink, wallpaper glitch, stalled switch; Sequoia 15.8.5; confirmed v2.0.10, retest required |
| Multi-monitor Mac | Extended-display checklist, disconnect/reconnect, two monitors | Pending |
| Older supported macOS | Launch, manual/automatic switching, graceful fallback | Pending |

No broad compatibility or independent-user claims should be made until the corresponding checks have been completed. Keep tester names, personal Dock layouts and screenshots containing private information out of public release documentation.

## 2.0.10 release-candidate regression gate

Run `./release.sh` with Xcode selected. It compiles a fresh universal app, runs the original 31 core checks and `Tests/Regression/run.sh` with the exact packaged dockutil helper, checks both CPU architectures and signatures, then generates/verifies the installers and SHA-256 checksums. The regression runner compiles the production Controller (excluding only the application entry point) with injected simulated Space and Dock services. All live defaults exports/writes and Dock restarts in those scenarios are simulated; genuine dockutil invocations are confined to temporary plist files.

Coverage: queued removal/edit/unbind, in-flight journal arrival, capture serialization/unsupported tile, same-Space retry, save errors, malformed store/import, verified and failed rollback, durable restart recovery, explicit keep/restore, conflicting external layout during staging/restart, multiple-instance profile revisions, fresh ordinary desktop binding, stale checkmark, manual refresh priority, transient Space pause, explicit Off, 150 rapid changes, uppercase/Unicode/symlink/malformed bundles, native apps with implicit executables and Safari template web apps, and empty/mixed layouts. Any failing check blocks packaging.

Manual release gate still required: install and open the exact DMG on Intel and Apple Silicon, confirm the Gatekeeper warning is only the expected unsigned/not-notarized developer warning, verify login/reboot toggle persistence, sleep/wake, extended-display focus and switching, panel/menu behavior, capture and ordinary switching, and simulated recovery on a disposable test profile. Do not claim public release or broad hardware compatibility based solely on automated checks.

## Intel beta follow-up (December 30, 2026)

Three reported visual/transition failures on an Intel i5 Mac: whole-screen blinking, desktop background glitching, and getting stuck between switches. MacBook Pro with 1.4 GHz quad-core Intel Core i5, Iris Plus Graphics 645, 8 GB memory and macOS Sequoia 15.8.5; tester confirms the v2.0.10 release. Security warning wording and manual versus automatic switching are still unconfirmed. Record manual vs automatic switching, time until visual completion, and status message. Compare the release candidate with the tested build; do not treat successful preference reads as a verified visual switch. These are open release blockers until reproduced and resolved or disproved on real hardware.

Separate usability item: the flexible spacer option is not intuitive, not a functional defect; review the option and preserve existing saved spacer entries and Original Dock restoration compatibility.
