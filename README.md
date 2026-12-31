# Dock Switcher

**Native SwiftUI v2.0.14 (public beta)** is a self-contained universal macOS app: no Hammerspoon or Homebrew dependency installation required. Includes a graphical profile editor, automatic Space mapping, verified Dock updates, and a cached layout engine.

- [Download v2.0.14 (universal macOS DMG)](https://github.com/davidibie/dock-switcher/releases/tag/v2.0.14-beta)
- [Known issues and safe recovery](swift/KNOWN-ISSUES.md)
- [Native Swift project and setup](swift/README.md)
- [Performance and reliability benchmarks](swift/BENCHMARKS.md)
- [Changelog](swift/CHANGELOG.md)
- [Release-candidate verification](swift/RELEASE-VERIFICATION.md)

The beta targets macOS 13+ and includes both Apple Silicon and Intel architectures. 133 automated checks passed (31 core, 98 regression, 4 installer-policy). The public beta preserves an independent Original Dock snapshot, restores it on unassigned desktops, and prevents launching from the mounted installer. Real Intel, multi-display, rapid-swipe and login/reboot validation is incomplete. The installer is ad-hoc signed, not notarized. If macOS blocks the app or reports that it is damaged/malware, stop rather than bypass security. Build the reviewed source locally if preferred.

To install, open the DMG, drag the app to Applications, open the installed copy, and eject the image. Before enabling automatic switching, confirm your Original Dock. Existing beta users should inspect or restore their previous backup before saving the original. See the [tester guide](swift/TESTING.md).

The original Lua/Hammerspoon version below remains included for legacy users. Do not enable both applications' auto-switching at the same time.

---

# Legacy Dock Switcher (Lua)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="icon-dark.png">
  <img alt="Dock Switcher icon" src="icon.png" width="80">
</picture>

A macOS tool that swaps your Dock's apps between profiles (School, Work, Personal, whatever you set up), either from a menu bar dropdown or automatically when you switch virtual desktops (Spaces).

I got a new MacBook recently and set up separate desktops for school, work, and personal stuff. Every Dock switcher I found online only let you manually toggle between app sets. I wanted it to happen on its own the moment I switched desktops, so I built that. Then I realized I didn't want the Dock changing every time I swiped between desktops, so auto-switching is now a toggle (off by default) and the main way to use it is a menu bar picker.

For example: a "School" profile shows Notability, PowerPoint, and VS Code. Pick "Work" and the Dock shows Safari, ChatGPT, and Claude instead.

## Demo

![Dock Switcher Demo](dock-switcher-demo.gif)

The demo shows auto-switching turned on, with the Dock changing as I move between desktops.

## Features

- Menu bar dropdown to switch profiles with one click
- Optional auto-switch when you change Spaces (toggle in the menu, off by default)
- Add or remove apps and spacers from the menu, no code editing needed
- "Save Current Dock" captures whatever your Dock looks like right now into the active profile
- Profiles are saved in a `profiles.json` file, so changes stick around
- Uses dockutil to change the Dock instead of editing system files by hand

## How It Works

This runs on top of [Hammerspoon](https://www.hammerspoon.org/), a macOS scripting tool that lets Lua code hook into system-level stuff Apple doesn't normally expose.

Applying a profile works the same way no matter what triggers it:

1. The trigger is either a click on a profile in the menu bar, or (with auto-switch on) a Space change picked up by `hs.spaces.watcher`
2. For a Space change, `hs.spaces.focusedSpace()` gets the ID of the Space you landed on, and a lookup table (`spaceToProfile`) turns that into a profile name
3. The profile's list of apps and spacers is read from `profiles`, which is loaded from `profiles.json`
4. [`dockutil`](https://github.com/kcrawford/dockutil) clears the Dock and adds each item back in order
5. `killall Dock` restarts the Dock so it picks up the change

All Dock changes run through shell commands fired from Lua (`hs.execute()`). The only time the script touches the Dock's settings file directly is to read it when saving the current Dock.

## Setup

You'll need an Apple Silicon Mac and [Homebrew](https://brew.sh/). The script expects Homebrew in `/opt/homebrew`.

```
git clone https://github.com/davidibie/dock-switcher.git ~/Documents/Projects/dock-switcher
cd ~/Documents/Projects/dock-switcher
./install.sh
```

The script installs [Hammerspoon](https://www.hammerspoon.org/) and [dockutil](https://github.com/kcrawford/dockutil) with Homebrew, links `init.lua` to the spot Hammerspoon reads its config from (backing up any config you already had), and opens Hammerspoon. If Hammerspoon asks for Accessibility permission, allow it, then choose Reload Config from its menu bar icon.

The first run creates `profiles.json` with School, Work, and Personal profiles filled with apps that come with every Mac (Notes, Mail, Music, and so on), so it works right away. Swap in your own apps from the menu.

Prefer to do it by hand? The script just runs `brew install --cask hammerspoon`, `brew install dockutil`, and `ln -s <project folder>/init.lua ~/.hammerspoon/init.lua`.

The menu bar icon is `icon.png` in the project folder. To use your own, swap in a square PNG with a black shape on a transparent background, and macOS will recolor it for light and dark menu bars. If the file is missing, the menu just shows the word "Dock".

Optional: to hide Hammerspoon's own hammer icon and keep only the Dock Switcher menu, open Hammerspoon's Preferences and uncheck "Show menu icon". Check "Launch Hammerspoon at login" first, since the script only runs while Hammerspoon is running. Reload Config, Console, and Preferences are all in the Dock Switcher menu, so you don't need the hammer icon for anything.

## Using it

Click the menu bar icon and pick a profile to apply it. The rest of the menu is for editing:

- **Add App to Profile** opens a file picker so you can choose an app
- **Add Spacer to Profile** adds a gap to the end of that profile
- **Remove Item from Profile** removes an app or spacer
- **Save Current Dock** replaces the active profile with whatever your Dock looks like right now (it asks first)
- **Auto-switch with Spaces** turns automatic switching on or off

To put a spacer in the middle of a profile, add one, drag it where you want it in the real Dock, then use Save Current Dock.

Profiles live in `profiles.json`:

```json
{
  "School": {
    "name": "School",
    "apps": [
      "/System/Applications/Notes.app/",
      "small-spacer",
      "/System/Applications/Calendar.app/"
    ]
  }
}
```

After the first run, `profiles.json` is the source of truth. Changing `defaultProfiles` in `init.lua` won't do anything unless you delete `profiles.json`. It's your own data, so it's listed in `.gitignore` and stays on your machine.

To use auto-switch, map Space IDs to profile names in `init.lua`:

```lua
spaceToProfile = {
    [4] = "School",
    [1] = "Work"
}
```

To find your own Space IDs, temporarily add `print(hs.spaces.focusedSpace())` inside the watcher, open Hammerspoon's Console, and switch between your Spaces one at a time to see each ID get printed.

One gotcha: apps you "Add to Dock" from a browser (like a YouTube or Netflix shortcut through Safari/Chrome) usually live in `~/Applications`, not `/Applications`. If an app shows up as a question mark in the Dock, that's almost always why. In the file picker, press Cmd+Shift+G and type `~/Applications` to get there.

## Known limitations

The first three issues below trace back to the same root cause. Applying a profile ends with `killall Dock`, which forces the Dock process to fully quit and relaunch. That's what actually applies the change, but it comes with side effects.

**Switching too fast can leave a stale Dock.** If you switch more than once within about 2-3 seconds, the Dock sometimes shows the previous profile instead of the current one. I saw this with auto-switch while flipping between Spaces. Since auto-switch is off by default, it mostly won't come up unless you turn it on.

I spent a good amount of time tracking this down instead of assuming a cause. I added logging at every step: the watcher firing, the profile lookup, each dockutil call, the resulting plist contents, and the exit status of `killall Dock` itself. Every one of those came back correct, every time, in the right order. So the bug wasn't in my logic or in dockutil, it was purely visual.

I tried two fixes based on the most likely causes:
- A short delay (`hs.timer.doAfter`) before reading the current Space, in case there was a race condition between macOS updating its internal state and my code reading it
- A lock variable (`isApplyingProfile`) so a new profile switch can't start while a previous one is still running

Neither one fully fixed it, and `killall Dock` kept reporting success (`true`) even on switches that ended up stale. That points to the delay being inside macOS itself, in the time it takes to fully kill and relaunch the Dock process, which Hammerspoon, dockutil, and the shell can't see or control. This turns out to be a known issue among people who script Dock changes professionally (Mac sysadmins managing fleets of machines run into it too), not something specific to how I built this.

At a normal switching pace it's reliable every time.

**There's a brief flicker on every switch.** The Dock process quits and restarts each time, which causes a short visual flash.

**Minimized windows can unminimize themselves.** If a window is minimized and you switch profiles, it sometimes pops back up. Neither dockutil nor my code touches window state, so this looks like a side effect of the Dock briefly disappearing during `killall Dock`.

**Profiles only cover the apps section of the Dock.** Folders and stacks (like Downloads) aren't saved in profiles.

**Possible future improvement:** all three Dock restart issues would likely go away if the Dock could be refreshed without a full process restart. It's a widely recognized limitation even among people who script this at scale, so I treated it as a stretch goal rather than chasing it for this version.

## Why I built it this way

**Hammerspoon instead of a standalone Swift or Python app.** macOS doesn't have a public, documented way to check which Space is currently active. Hammerspoon already has this built in through `hs.spaces`, so I used that instead of trying to reverse-engineer it from scratch.

**dockutil for changing the Dock.** The Dock's settings file has a messy, undocumented structure, and editing it by hand risks breaking your Dock. dockutil is a well-established tool built for exactly this, so there was no reason to take on that risk myself.

**Profiles in a JSON file instead of in the code.** Changing which apps were in a profile meant editing Lua and reloading. Moving profiles into `profiles.json` means the menu can edit them directly and the changes persist.

**Reading the Dock's settings file to save the current Dock.** For saving, the script reads the Dock's settings file (read only) instead of parsing dockutil's `--list` output. The settings file clearly labels each item as an app or a spacer, while dockutil's documentation doesn't say how spacers show up in its list output.

**An install script instead of a packaged app.** Dock Switcher is a script running inside Hammerspoon, and it has to change the real Dock on the Mac it runs on, so a container wouldn't work. A native `.app` would mean rewriting it in Swift. A one-command installer gets someone running without either.

## Built with

- [Hammerspoon](https://www.hammerspoon.org/): macOS automation, menu bar, Space detection
- Lua: the scripting language Hammerspoon runs
- [dockutil](https://github.com/kcrawford/dockutil): Dock management
- Homebrew: package management
