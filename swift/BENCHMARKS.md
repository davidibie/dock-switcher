# Performance and reliability benchmarks

## v2.0.14 safety regression
Verified 133 automated checks. Original snapshot and fallback restore testing are simulated; no new end-to-end animation or latency claim. Installer guard tested separately from historical timing benchmarks.

## Scope and environment

These measurements report staged layout preparation and verified Dock preference updates, not the time required for the icons to finish visually rendering. The measurements were made on December 29, 2026 on one Apple M5 Mac with 16 GB RAM, macOS 27.0.1 (26A434), Release build of the native Swift 2.0.6 application where noted, and the bundled dockutil 3.1.3 helper. They are local engineering results, not estimates across all Mac models.

## 1. Removing per-switch preparation overhead

The initial native implementation generated the Dock tiles on a temporary plist each time the profile was selected. Each app/spacer required a dockutil subprocess. Version 2.0.4 introduced asynchronous prewarming and a thread-safe, bounded LRU cache keyed by the exact ordered, validated item paths. The engine uses an already prepared tile array for repeated profiles, while still validating that the installed apps exist. Different orders have separate cache keys; failures do not populate the cache.

### Baseline (uncached)

Three independent runs per layout using the original shell-based staging workflow. Wall-clock timing began before the first dockutil invocation and ended after reading the staged plist. The median per layout:

| Profile | Items | Median preparation time |
|---|---:|---:|
| Work | 3 | 579 ms |
| Personal | 17 | 2,579 ms |
| School | 20 | 3,043 ms |

### Paired cold/warm measurement (Swift cache)

One cold call and one immediately repeated, warm call per layout using the same Swift code and the bundled helper. The test used private local profile configurations; only the aggregate item counts and measurements are published.

| Items | Cold preparation | Warm preparation |
|---:|---:|---:|
| 3 | 865.5 ms | 0.122 ms |
| 17 | 3,897.7 ms | 0.397 ms |
| 20 | 4,562.6 ms | 0.483 ms |

All warm calls were confirmed cache hits. These are individual paired observations (not p95, medians or long-running throughput figures). The baseline and paired cold runs used different execution harnesses and were not run under identical system load; do not compare them as a controlled A/B experiment. The result supports the narrower claim that repeated layout preparation for this set of profiles fell below 1 ms with the cache. It does not mean the Dock itself switches in 1 ms.

## 2. Solving stale layout overwrites

The original Lua implementation and early Swift builds could display an old layout after rapid switches. The first attempt to shorten the restart wait produced eight recorded update failures during a rapid-switching session. A fresh single-key write alone did not reliably solve the problem: the Dock could save its previous layout on graceful termination and overwrite the newly written layout.

The final version serializes switch requests, keeps the most recent pending request, writes only the persistent-apps preference via a separate defaults process, verifies the write, restarts the current user's Dock immediately, waits for stabilization, and requires two matching preference reads. If verification fails, it retries once before restoring the prior layout. This avoids killing unrelated processes or rewriting unrelated preferences. The immediate Dock-only restart may still briefly flicker or disturb minimized windows; these are platform tradeoffs. Apple does not expose a public API for live, per-Space Dock replacement.

### Controlled live restart experiment

After prewarming all three profiles, the revised restart method was tested on the same desktop. Each row required the live persistent-apps array to equal the expected ordered layout after a 1.6-second settling interval. The test did not switch desktops or measure pixels; the starting layout was restored successfully at the end.

| Sequence | Destination | Verified elapsed time | Result |
|---:|---|---:|---|
| 1 | School | 1.65 s | Match |
| 2 | Personal | 1.67 s | Match |
| 3 | Work | 1.66 s | Match |
| 4 | School | 1.66 s | Match |
| 5 | Personal | 1.66 s | Match |

Five of five exact layout comparisons passed. This is a small, controlled local experiment, not a statistically powered reliability claim.

### Final application timing (v2.0.6)

Seven consecutive non-no-op profile applications during a real user-driven desktop-switch session were logged by the app after the controlled experiment. Each measurement covers the controller's apply operation through confirmed preference stability and local profile-state update; it excludes waiting for the user to begin a switch and does not guarantee when the UI finished drawing.

- Samples (seconds): 1.971789, 1.859961, 1.940209, 1.862245, 1.848662, 1.843476, 1.901390.
- Median: **1.862 s**. Range: **1.843–1.972 s**.
- Seven successful completions and no recorded errors within that measured interval (22:27:24–22:27:39 local).
- A no-op startup profile check (0.026 seconds) is excluded.

Raw observations: [Benchmarks/measurements.csv](Benchmarks/measurements.csv).

## 3. Reproduce the preparation benchmark

From the native Swift project root, run:

```sh
./Benchmarks/benchmark.sh
```

The script creates a temporary synthetic set of 3-, 17- and 20-item profiles using installed system apps and spacers, invokes the exact packaged dockutil helper and prints cold/warm timings. Synthetic profiles differ from the private profiles used for the published observations. It does not apply any layout, modify the live Dock or save private data. Timing will vary by installed apps, hardware and system load. As a reproducibility check, the synthetic fixture was run from a clean local Git worktree on the same Mac: 3 items 876.2 ms cold / 0.366 ms warm; 17 items 3,976.2 ms cold / 1.723 ms warm; 20 items 4,615.4 ms cold / 1.931 ms warm. All three were cache hits, and all 27 automated checks passed. The synthetic observations support millisecond-scale warm preparation, not a universal sub-millisecond guarantee.

To benchmark existing local profiles without modifying them, set the following environment variables:

```sh
DOCK_SWITCHER_TEST_HELPER="$PWD/Vendor/dockutil-3.1.3/dockutil" \
DOCK_SWITCHER_BENCHMARK_PROFILES="$HOME/Library/Application Support/Dock Switcher Swift/profiles.json" \
swift run DockCoreChecks
```

## 4. Reproduce live switching manually

1. In Manage profiles, capture the current Dock into a backup profile first. Do not enable auto-switching in both Lua and Swift versions at once.
2. Assign two or more profiles to actual desktops using the desktop picker.
3. Enable auto-switching and allow the background preparation cache to warm. Swipe between different mapped desktops, waiting 2–3 seconds between swipes.
4. Confirm that the visible Dock contains the expected apps and spacers for each profile. Compare the menu's reported elapsed time and check for any failure message.
5. Restore the starting profile if desired. To test rapid changes, repeat with shorter pauses, but do not mistake a queued intermediate profile for a completed profile.
6. Record device, macOS version, profile sizes, number of successful/failed switches, individual durations and any visual mismatch. On a Mac with no Homebrew or Hammerspoon, repeat using the downloaded universal package to test distribution.

No private profile file or local Dock backup is needed to publish the results. More machines, older macOS versions and Intel hardware need testing before claiming platform-wide performance or compatibility.

## 5. Regression testing

Version 2.0.6 passes **27 automated checks** covering JSON migration and atomic persistence, duplicate and missing app validation, ordered tiles/spacers, desktop ID discovery, stale bindings, helper selection, isolated dockutil integration, an isolated single-key defaults commit, and cache ordering, eviction, failure recovery and concurrent request coalescing.

Run them with the bundled helper:

```sh
DOCK_SWITCHER_TEST_HELPER="$PWD/Vendor/dockutil-3.1.3/dockutil" swift run DockCoreChecks
```

`release.sh` builds a universal zip, runs release-mode checks, verifies both Mach-O slices and checks bundle signatures/zip integrity. Not notarized; tested on this Apple Silicon Mac, not on Intel hardware.

### 2.0.7 editor regression check

The 2.0.7 source adds an offscreen AppKit panel test that verifies nonactivating style, key-window capability, no main-window ownership, no all-Space/move-to-active-Space behavior, invisibility while constructed, and unchanged foreground-app identity. All 28 automated checks passed on the same Mac. This is a configuration regression check, not a visual verification of the menu bar across Spaces; manually test by opening Manage profiles, swiping to another desktop with the same profile and returning, then checking the system menu bar and editing controls. The developer visually confirmed the regression was resolved on the test Mac after the update.

### 2.0.8 extended-display regression checks

The 2.0.8 build passes 30 automated checks. Added cases verify that a pinned external display resolves its own current Space (not the focused laptop Space), missing displays return no result, desktop identities retain display association, and editor centering uses the target screen's actual geometry. Native topology on the development Mac reported two connected displays, each with independent current desktop IDs. The global Dock remains controlled by macOS; physical multi-monitor Dock relocation is not a performance or compatibility guarantee. Visual testing on different multi-monitor arrangements is ongoing.

The reported extended-display failure involved selecting a TV desktop while the laptop remained on a different mapped desktop; the selected profile could be resolved against the laptop's active Space, and restarting the shared Dock could move its physical presentation away from the TV. The updated adapter resolves display-specific Space identifiers, supports pinning a display, and places the profile editor on the selected screen. These changes address selection and focus; they do not guarantee physical Dock placement, which macOS controls. The 30 passing checks are not evidence of independently tested external monitors. See [TESTING.md](TESTING.md) for the reproducible manual regression checklist and validation matrix.

### 2.0.9 preference persistence regression

Added a check for both saved On and Off choices across store reloads, temporary Space unavailability and recovery. No new switch-latency benchmark is claimed. A physical restart test remains pending.

### 2.0.10 robustness regression

The preceding timings are historical measurements of earlier versions, not new latency measurements for this release candidate. The regression harness exercises 150 simulated desktop changes with a bounded restart count and checks the final layout, plus fault-injection for conflicting writes, recovery, stale profile operations, and validation. Simulated restarts are not performance benchmarks for real visual Dock rendering. The new app adds bundle validation and extra safety reads; fresh end-to-end latency measurements on representative hardware remain required.

## 2.0.10 verification results

See [RELEASE-VERIFICATION.md](RELEASE-VERIFICATION.md) for the 79 passing checks, compatibility staging and candidate preparation observations.


## v2.0.13 transition-safety policy
The 650 ms Apple Silicon / 1 s Intel stability interval is a configured safety guard, not a new performance benchmark. It adds deliberate waiting before an automatic Dock write/restart. Earlier cache and verified preference timings remain historical; no new visual timing is claimed.
