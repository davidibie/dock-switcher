# v2.0.14 public beta verification

31 core + 98 regression + 4 installer-policy checks = **133 passing automated checks**. The production DockCore and Controller are tested using simulated preference changes/restarts, injected Space and overlay states, and the bundled dockutil on isolated temporary plists. Four installer-policy checks execute against the exact production policy. The exact release DMG mounted read-only; the policy rejected launching from it, and the app and bundled helper passed strict signature and dual-architecture verification. SHA-256: `742012dd1c186ae2a3864737173795891cb472cc33abb4adad768f4d7e8665a0`. No tester identity or personal Dock data is included. The scenario of returning to an unassigned desktop, immutable original, explicit restoration, older installation pause, backup preservation and corrupt-baseline refusal all passed. Actual Mac return-to-original, installer alert, and disk-image eject behavior still need an independent human beta retest.

# v2.0.13 Mission Control candidate

System overlay metadata observed on the development Mac: ordinary desktop had Dock background window only; opening Mission Control exposed a WindowManager spaces strip before its full-screen overview; both cleared after exit. No window titles/content recorded. Automated synthetic checks exercise overlay detection, debounce, mid-staging cancellation, post-write restoration without restart, and final target resumption. Release gate: **31 core + 86 regression = 117 checks passed, zero failures**. Twenty-five new checks exercise the calibrated heuristics, transaction cancellation, and explicit recovery behavior. Both app and helper are universal and signature-verified; exact DMG and ZIP checks passed. Physical rapid-swipe visual regression and legacy Intel/older macOS validation remain pending.

## Prior v2.0.12 evidence
# v2.0.12 verification

Based on archived v2.0.10. Native login control is opt-in; system state is read from ServiceManagement. Login registration, logout/login and visual behavior require real installed-Mac testing; automated login tests use a mock and do not modify actual login items.

## Historical v2.0.10 verification
# Dock Switcher Swift v2.0.10 release-candidate verification

**Date:** December 30, 2026. **Build:** 11. **Status:** automated release gate passed; private beta candidate, not a public release.

## Verified release gate

- Original core checks: 31 passed, 0 failed.
- New regression checks: 48 passed, 0 failed.
- Total: **79 checks, 0 failures**.
- 150 simulated rapid desktop transitions reached the intended final layout with at most two simulated Dock restarts.
- All three existing development-machine profiles passed strict validation and real helper staging on isolated temporary plists; no live Dock or saved profile settings were modified by the checks.
- Regression tested application recovery across a recreated Controller, refusal to overwrite unrelated external layout changes, explicit restore/keep and retention of the backup through failures.
- Tested genuine macOS bundle validation, including case-insensitive extensions, Unicode names, symlinks, malformed bundles, Safari template web apps and conventional implicit executables.
- Exact DMG mounted read-only. Verified app and helper ad-hoc/embedded signatures, both arm64 and x86_64 architectures, app deployment target macOS 13.0 on both, version/build, included setup instructions and changelog, Applications symlink, no private profile/recovery files. ZIP integrity and SHA-256 verification passed.

## Changes and risks

See CHANGELOG.md for the 16 original defect classes and additional hardening. The regression harness uses the production Controller, with fake Dock preference reads/writes/restarts and injected Spaces. Actual helper subprocesses operate only on disposable plist fixtures. This is not a real display/animation benchmark, physical reboot test, or Intel hardware test. The read/write gap in macOS defaults has no atomic compare-and-swap; the engine detects observed conflicts and refuses unsafe recovery rather than claiming guaranteed exclusion of all external races.

## Profile preparation observation (not installation or visual switching)

Using the exact packaged helper and current development-machine profiles, one cold/warm pair per profile was measured on the same machine. No app names or private profiles are included. The warm measurement now includes stronger bundle validation; do not compare against earlier timings as a controlled A/B benchmark.

| Items | Cold preparation (ms) | Warm preparation (ms) |
|---:|---:|---:|
| 20 | 3035.7 | 3.471 |
| 17 | 2586.1 | 3.798 |
| 17 | 2608.4 | 3.850 |

All warm measurements were cache hits. The numbers reflect preparation, not end-to-end switch latency.

## Remaining physical beta checks

Test the exact v2.0.10 installer and visual behavior on Apple Silicon, Intel, older compatible macOS, multiple displays and sleep/wake/reboot. Confirm the persistent auto-switch toggle, menu/editor focus, switching across mapped/unmapped/fullscreen desktops and recovery UI. The app is not notarized; install only copies from trusted original distribution, never disable Gatekeeper or bypass a malware/damaged warning.

The previous v2.0.10 candidate was held pending hardware/visual feedback. The newer v2.0.14 is an experimental prerelease, not a stable compatibility claim. Version 2.0.9 is archived for rollback, and existing user profiles are preserved.

## Build results
- 31 core checks + 61 regression checks = 92 passed; zero failures.
- Both app and bundled helper are universal x86_64/arm64. Strict signature, DMG read-only mount, ZIP integrity and SHA-256 verified.
- Engine, profiles, editor and switching controller match archived 2.0.10 byte-for-byte aside from the ServiceManagement import and new menu option.
- Actual login/restart visual testing is pending; the live login item has not been changed.
