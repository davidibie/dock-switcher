# v2.0.15 stable release gate

Do not mark v2.0.15 stable until the gates below are complete and documented. An unsigned or ad-hoc signed build remains a clearly labeled beta. Do not retag v2.0.14 or replace its download asset.

- [ ] Confirm the source commit and set version/build number for the candidate.
- [ ] Run the CI workflow; record pass/fail and investigate any hosted Space/session limitations openly.
- [ ] Run the complete local release checks; record counts and environment. Build the universal app, verify both Mach-O architectures, codesign and package checksums.
- [ ] On physical Apple Silicon and Intel Macs, test first install, profile creation/editing, manual switching, unassigned-desktop recovery, login/logout/reboot with each toggle state, and old beta upgrade/recovery.
- [ ] Test macOS 13 and 14 on supported hardware if claiming compatibility, plus current supported versions; record exact versions.
- [ ] Retest rapid reversals, Mission Control, fullscreen, multiple displays and disconnect/reconnect; confirm no stuck or wrong layout and document unavoidable flicker or limitations.
- [ ] Launch from Applications, eject installer while app runs, and preserve original layout; verify on another Mac.
- [ ] Obtain Developer ID signing and notarization for smooth public distribution; verify stapling, Gatekeeper and artifact integrity on a clean machine. If unavailable, keep prerelease status.
- [ ] Review native screenshots/demo, changelog, known issues, licenses, and tester feedback.
- [ ] Publish a new tag and verified universal asset; do not delete or rewrite historical releases.

## Release-notes template

```markdown
# Dock Switcher Swift 2.0.15

## What's new
- [Verified change]
- [Verified change]

## Fixed
- [Issue link, actual fix and verification]

## Compatibility and installation
- Supported macOS versions: [verified versions]
- Universal Intel / Apple Silicon: [verification]
- Install: download the DMG, drag to Applications, launch the installed copy, eject.
- Signing/notarization: [verified status]
- Existing users: confirm original Dock before auto-switching.

## Verification
- CI: [run link and status]
- Local checks: [count and environment]
- Physical testing: [hardware, macOS versions, scenarios]
- SHA-256: [exact published asset checksum]

## Known limitations
- [Remaining limitations and recovery steps]
```

The checklist records work to do; it is not evidence of completion.
