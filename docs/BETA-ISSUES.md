# Genuine beta issue drafts

These are maintainer verification tasks, not claims of new defects or successful tests. Submit them through the bug-report form if desired. Keep hardware details anonymous and use a sample profile. No tester names or private screenshots.

## 1. Validate extended-display Dock behavior

**Version:** v2.0.14-beta; historical report from earlier beta.  
**macOS / hardware:** Physical Mac with two displays, versions to record.  
**Steps:** Bind profiles to Spaces on an extended display, select Follow display, switch Spaces, move pointer to reveal Dock, disconnect and reconnect display.  
**Expected:** Correct shared layout and graceful pause on disconnect; no simultaneous per-display Dock claim.  
**Actual:** Earlier tester observed Dock returning to primary display/appearing absent on external display. Physical retest pending.

## 2. Retest Intel visual glitches and switching stalls

**Version:** v2.0.14-beta; reported in v2.0.10.  
**macOS / hardware:** Intel Core i5, macOS Sequoia 15.8.5 historically.  
**Steps:** Alternate profiles and Spaces at normal and rapid rates, including Mission Control.  
**Expected:** Correct layout, no persistent screen freeze or corrupted preview.  
**Actual:** Earlier report described blinking, wallpaper glitches and stalls. Latest physical Intel retest pending.

## 3. Verify older supported macOS versions

**Version:** v2.0.14-beta.  
**macOS / hardware:** macOS 13/14 and compatible physical Macs; record exact version.  
**Steps:** Install, create and switch profiles, restart app, test automatic Space detection and Original Dock recovery.  
**Expected:** Manual switching works; unsupported Space lookup pauses automatic switching cleanly.  
**Actual:** Deployment target is macOS 13; independent physical compatibility validation is incomplete.

## 4. Verify launch-at-login and auto-switch preference persistence

**Version:** v2.0.14-beta.  
**macOS / hardware:** Physical Intel and Apple Silicon, exact versions to record.  
**Steps:** Toggle Launch at Login on and off, log out/in, reboot, test saved Auto-switch With Spaces state and permission-denied behavior.  
**Expected:** User's selection persists; no unintended login registration or switching.  
**Actual:** Mock regression coverage exists; physical login/logout and reboot validation pending.

## 5. Confirm installed app permits ejecting its DMG

**Version:** v2.0.14-beta; earlier reported in private beta.  
**macOS / hardware:** Clean physical Mac, exact versions to record.  
**Steps:** Mount DMG; try running the mounted copy; drag to Applications, launch installed copy, eject the DMG while app remains running.  
**Expected:** Mounted copy prompts to install; installed copy runs independently; disk image ejects.  
**Actual:** Earlier tester reported volume busy while launching from DMG. Installer-policy checks pass in v2.0.14; independent physical confirmation pending.
