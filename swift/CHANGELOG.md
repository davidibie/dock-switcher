# Changelog

## 2.0.14 — Original Dock protection
- Tester reported returning to an unassigned desktop after an assigned desktop switch left the new shared Dock layout in place. Previously, the rolling backup could be replaced by a subsequent successful switch; the tester had to recover it manually.
- Preserve a separate immutable Original Dock snapshot before the first actual Dock modification. When auto-switch is on, unassigned ordinary desktops restore that baseline. Explicit menu actions save, restore the original, or restore the previous completed-switch backup; explicit restores disable auto-switch.
- Existing installations with a prior backup but no confirmed original pause switching until the user deliberately saves a baseline. Never infer their original from the current layout or silently overwrite the rolling backup. Preserve the backup separately when restoring it.
- Tester also reported the mounted installer could not be ejected. Detect a read-only installer/translocated copy before starting the controller; show a simple prompt to install into Applications and quit. The installed copy can run independently of the mounted image.
- 133 automated checks passed: 31 core, 98 regression, 4 installer-policy checks. The updated scenario and physical installation still need independent beta retest.
- Keep existing transaction conflict/recovery and Mission Control safety checks. No claim that macOS provides distinct physical Docks per desktop.

## 2.0.13 — Mission Control transition-safety candidate
- On macOS 27, read only Dock and WindowManager system overlay geometry; a spaces-strip or full overview pauses automatic refresh. Calibrated on the development Mac; older Dock-managed overlays use a conservative fallback. No screen capture or new permission.
- Wait 650 ms on Apple Silicon or 1 s on Intel for the final desktop, using a generation token to cancel stale prepared requests. Recheck the overview and actual selected desktop before commit and restart.
- If a transition begins after the preference write but before Dock restart, restore the original preference array without restarting. On recovery failures retain the journal. Explicit manual requests are not cancelled by unrelated profile edits; real Space/overlay changes still defer them.
- Added 25 synthetic overlay, cooldown, cancellation, rollback, recovery and resumption checks; 117 checks pass in total. Retains v2.0.12 native login option and preferred v2.0.10 restart policy when safe. Remaining sub-millisecond check-to-restart gap is not an atomic OS guarantee; validate rapid swipes on real Macs.

## 2.0.12 — Preferred switching + Launch at Login
- Restored v2.0.10 switching behavior at user request; v2.0.11 is preserved as an alternate rollback build.
- Added opt-in native macOS login item via SMAppService.mainApp; reflects system status, pending approval and errors; no registration on startup.
- Added 13 mocked checks. The known Dock restart/Space animation race remains a visual test requirement.


Versions prior to 2.0.14 describe development milestones. 2.0.14 is an experimental public prerelease, not a stable release.

## 2.0.11 — Intel switching stability experiment (superseded in v2.0.12)

- Wait for the user's replacement Dock process to appear and remain stable, with two matching preference reads. On Intel, use a longer minimum settling window and a bounded 12-second relaunch timeout; Apple Silicon retains a shorter settling policy. Detect delayed process startup and transient preference-read failures without repeatedly restarting.
- Avoid unnecessary restarts when selecting an already matching profile; the separate Refresh current Dock action remains available for deliberate repair. Target the exact current user's Dock process, and if it is already restarting, do not blindly signal again. Retain the proven forced restart because graceful exit may overwrite the committed preferences.
- Observe a stable ordinary Space before automatic switching (650 ms Intel / 350 ms Apple Silicon). Suspend automatic evaluation while a Dock operation is in flight; reobserve the final Space after completion. Rapid swipes no longer enqueue transient automatic targets during a relaunch.
- Keep recovery backups on an uncertain relaunch, and stop repeated automatic retries after a relaunch timeout. Existing external-conflict safeguards remain in place.
- Simplify Add spacer to normal and small spacers. Existing flexible spacer entries still load, stage, and restore; no profile is silently edited.
- Add regression checks for slow or missing replacement processes, transient preference reads, redundant manual selections, explicit refresh, rapid Space transitions, and preserved flexible spacer compatibility.
- Intel i5 / macOS Sequoia visual feedback prompted these changes. Actual screen/wallpaper blink and stalled-switch resolution remains pending physical retesting. A short Dock redraw can still occur when macOS restarts its Dock.

These were experimental mitigations, not a proven visual fix. The 2.0.12 beta deliberately returns to 2.0.10 switching semantics; the 2.0.11 implementation remains archived locally for comparison. None of its mitigations should be attributed to 2.0.12.

## 2.0.10 — Release candidate: transaction and edge-case hardening

- Resolve queued profiles by ID at execution, not stale snapshots. Deleted profiles and removed bindings cannot execute; edited profiles use current contents. Explicit manual refreshes survive automatic no-op coalescing, including requests arriving during a transaction.
- Serialize capture and switching across instances. Capture validates the original items before replacing a profile; unsupported/missing entries are rejected, and a profile edited/deleted during capture is not silently replaced.
- Detect external Dock layout conflicts before writing, before restart and during verification. Never blindly retry a conflicting write. Restore the previous apps array only if the current layout is a known transaction state, and verify recovery. A small read/write race remains inherent in the macOS defaults API.
- Keep a durable interrupted-transaction journal and original backup across relaunch. Further switches are blocked until recovery is verified or the user explicitly keeps the current Dock; in the latter case the original backup is archived. Recovery failure is visible, not suppressed.
- Retry recoverable automatic apply failures on the same desktop with bounded backoff (up to three attempts); stop after conflicts, recovery requirements, or explicit Off. Retain the persisted On/Off selection across temporary Space outages.
- Make profile saves transactional with atomic replacement, advisory file lock, and expected-byte revision check. Failed writes no longer report success, or silently overwrite edits from another instance. Reject malformed IDs, duplicate/empty names, and dangling references on save/load/import without rewriting the original.
- Verify the live desktop topology before accepting an assignment; reject deleted and fullscreen/transient Spaces, and do not fall back to a different display when the editor's known display cannot be resolved.
- Clear misleading active-profile checkmark after edits or failed switches; only mark the matching saved profile after successful application. The checkmark indicates last verified application, not live monitoring of manual Dock edits.
- Validate genuine macOS application bundle structure; support executable bundles (including conventional executables with missing metadata), Safari template web apps, and uppercase .APP extensions; reject ordinary files/empty directories and deduplicate symlinks to the same target while retaining valid spacers.
- Bound helper execution time, disable ordinary Quit during an operation, and build into a clean staging bundle before replacement. Version and build identifiers are now shared by packaging scripts.
- Add executable regression coverage for both audit passes, real bundled-helper staging, durable recovery and 150 simulated rapid desktop changes. See TESTING.md for the release gate and BENCHMARKS.md for measurement scope.

## 2.0.9 — Persistent auto-switch preference
- Fix an error path that saved Auto-switch with Spaces as Off when macOS Space identification was temporarily unavailable during login, wake, or display transitions.
- Keep the persisted On/Off selection separate from temporary runtime observation; pause and retry automatically, refresh the mapped Space on recovery, and clear queued automatic changes during a pause.
- Show a waiting status while macOS Spaces are unavailable. Explicit Off still cancels observation; manual switching remains available.
- Regression check covers both saved selections across fresh profile-store reads and simulated unavailable/recovered Space lookup. Physical restart verification is a separate beta test.

## 2.0.8 — Extended-display handling
- Private beta packaging: a native drag-to-Applications disk image and ZIP with a short Start Here guide, technical documentation kept separately, and checksum verification. No application code changes for this packaging revision.
- Reported regression: with an extended desktop, picking an external-display desktop in Manage Profiles could resolve the active Space on the laptop instead. The global Dock could then apply the laptop profile and disappear from the external display after restart.
- Use native display identifiers and names when assigning desktops; position the editor on the clicked display without activating the accessory app.
- Bind current Space to the editor's display. Add optional pinned-display auto-switching, with a safe pause if that monitor is disconnected.
- Document the distinction between a shared system Dock layout and macOS-controlled physical Dock placement. No pointer manipulation or system display setting changes.
- Verification: 30 automated checks passed, including display selection and panel geometry; visual retesting on extended and multi-monitor arrangements is still required.

## 2.0.7 — Profile editor window focus
- Replace the activating SwiftUI editor window with a normal-level nonactivating AppKit panel hosting the same SwiftUI editor. The menu-bar accessory app no longer explicitly activates itself, and selecting another desktop should leave the system menu bar owned by the current foreground app.
- Keep the editor on its originating Space during ordinary swipes; opening Manage Profiles from another desktop explicitly opens the editor there.
- Present app/import/export file pickers as sheets attached to the editor instead of activating the app.
- Add an offscreen panel configuration regression check. The editor retest across Spaces was visually confirmed on the development Mac.

## 2.0.6 — Reliability and performance release candidate
- Retained profile prewarming and a bounded ordered-layout cache.
- Replaced long-lived process preference writes with fresh, single-key defaults commits; verify before and after restart.
- Use an immediate Dock-only restart to avoid stale preferences being saved while the old Dock shuts down.
- Serialize and coalesce pending requests; retry once, then restore the prior apps layout if verification fails.
- Reconcile the actual Dock on startup and on desktop changes even if the stored active ID matches.
- Verified five consecutive controlled live layout switches and seven logged real application switches; see [benchmarks](BENCHMARKS.md).
- 27 automated checks, universal package, signed original dockutil helper and third-party attribution.

## 2.0.4–2.0.5 — Caching and restart investigation
- Asynchronous staged layout preparation, concurrent cache deduplication, bounded LRU eviction.
- Measured sub-millisecond preparation for warm cache hits. Added application-level switch timing.
- Initial shortened restart wait was unreliable during rapid switching; restored safeguards, added explicit manual refresh and explored preference commit/retry. Superseded by 2.0.6.

## 2.0.3 — Portable distribution
- Bundled unmodified dockutil 3.1.3 from upstream signed/notarized universal package.
- Universal Apple Silicon/Intel macOS executable and no external installation requirement for downloaded app.
- Reproducible release ZIP, checksums, signature/architecture validation and license notices.

## 2.0.1–2.0.2 — Native Space identity and desktop assignment
- Removed the Hammerspoon IPC requirement; read-only dynamically resolved Space identity and topology with safe fallback if unavailable.
- Imported existing legacy mappings; added desktop-number assignment, stale mapping warnings and polling fallback.

## 2.0.0 — Native Swift rewrite
- SwiftUI menu-bar app and profile editor replacing Lua as the main implementation.
- Codable profiles, atomic local JSON, app/spacer validation, reorder, capture, import/export.
- Isolated Dock tile staging with dependency injection, backup, error handling and serialized switching.
