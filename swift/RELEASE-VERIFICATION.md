# v2.0.12 verification

Based on archived v2.0.10. This is an experimental prerelease; not a stable build. Native login control is opt-in; system state is read from ServiceManagement. Login registration, logout/login and visual behavior require real installed-Mac testing; automated login tests use a mock and do not modify actual login items.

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

Historical stable-release gate: do not claim stable compatibility until hardware/visual feedback is assessed. An explicitly labeled experimental prerelease may be used to collect it. Version 2.0.9 is archived for rollback, and existing user profiles are preserved.

## Build results
- 31 core checks + 61 regression checks = 92 passed; zero failures.
- Both app and bundled helper are universal x86_64/arm64. Strict signature, DMG read-only mount, ZIP integrity and SHA-256 verified.
- Engine, profiles, editor and switching controller match archived 2.0.10 byte-for-byte aside from the ServiceManagement import and new menu option.
- Actual login/restart visual testing is pending; the live login item has not been changed.
