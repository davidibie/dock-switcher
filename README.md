# Dock Switcher

A macOS tool that automatically swaps your Dock's apps based on which virtual desktop (Space) you're on, so your Dock only shows what's relevant to what you're doing.

I got a new MacBook recently and set up separate desktops for school, work, and personal stuff. Every Dock switcher I found online only let you manually toggle between app sets. I wanted it to just happen on its own the moment I switched desktops, so I built this.

For example: a "School" Space shows Notability, Canvas, and VS Code. Switch to "Work" and the Dock instantly shows Safari, ChatGPT, and Claude instead. No clicking, no menu, it just reacts to which desktop you're on.

## Demo

![Dock Switcher Demo](dock-switcher-demo.gif)

## Features

- Dock automatically updates when you switch Spaces, no manual input needed
- Profiles are just named groups of apps (School, Work, Personal, whatever you want)
- Uses dockutil to update the Dock safely instead of touching system files directly
- Adding or editing a profile is just editing a Lua table

## How It Works

This runs on top of [Hammerspoon](https://www.hammerspoon.org/), a macOS scripting tool that lets Lua code hook into system-level stuff Apple doesn't normally expose.

What happens on every Space switch:

1. A watcher (`hs.spaces.watcher`) picks up that a Space change happened
2. `hs.spaces.focusedSpace()` gets the ID of the Space you just landed on
3. That ID gets looked up in a table (`spaceToProfile`) to find which profile it belongs to
4. The matching profile's app list gets pulled from a `profiles` table
5. [`dockutil`](https://github.com/kcrawford/dockutil) clears the current Dock and adds the new apps
6. `killall Dock` forces the Dock to restart and pick up the change

All of this runs through shell commands fired from Lua (`hs.execute()`) — nothing touches the Dock's actual preferences file by hand.

## Setup

You'll need macOS, [Hammerspoon](https://www.hammerspoon.org/), [Homebrew](https://brew.sh/), and [dockutil](https://github.com/kcrawford/dockutil).

1. Install Hammerspoon, let it through Accessibility permissions when it asks.
2. Install dockutil:
   ```
   brew install dockutil
   ```
3. Clone this repo somewhere you like:
   ```
   git clone https://github.com/davidibie/dock-switcher.git ~/Documents/Projects/dock-switcher
   ```
4. Symlink `init.lua` to where Hammerspoon actually looks for it:
   ```
   ln -s ~/Documents/Projects/dock-switcher/init.lua ~/.hammerspoon/init.lua
   ```
5. Edit the `profiles` and `spaceToProfile` tables in `init.lua` for your own setup (see below).
6. Reload Hammerspoon's config from the menu bar icon.

## Configuring your own profiles

Each profile is just a name and a list of app paths:

```lua
profiles = {
    School = {
        name = "School",
        apps = {
            "/Applications/Notability.app/",
            "/Applications/Canvas.app/",
            "/Applications/Visual Studio Code.app/"
        }
    }
}
```

Then map Space IDs to those profile names:

```lua
spaceToProfile = {
    [4] = "School",
    [1] = "Work"
}
```

To find your own Space IDs: temporarily add `print(hs.spaces.focusedSpace())` inside the watcher, open Hammerspoon's Console, and switch between your Spaces one at a time to see each ID get printed.

One gotcha: make sure the app path is actually correct. Apps you "Add to Dock" from a browser (like a YouTube or Netflix shortcut through Safari/Chrome) usually live in `~/Applications`, not `/Applications`. If an app shows up as a question mark in the Dock, that's almost always why — run `find ~/Applications -iname "*appname*"` to find the real path.

## Known limitations

All three of the issues below trace back to the same root cause: applying a profile ends with `killall Dock`, which forces the Dock process to fully quit and relaunch. That's what actually applies the change, but it comes with some side effects.

**Switching Spaces too fast can leave a stale Dock.** If you switch more than once within about 2-3 seconds, the Dock sometimes shows the previous profile instead of the current one.

I spent a good amount of time actually tracking this down instead of assuming a cause. I added logging at every step — the watcher firing, the profile lookup, each dockutil call, the resulting plist contents, and the exit status of `killall Dock` itself. Every single one of those came back correct, every time, in the right order, with no exceptions. So the bug wasn't in my logic or in dockutil, it was purely visual.

I tried two fixes based on the most likely causes:
- A short delay (`hs.timer.doAfter`) before reading the current Space, in case there was a race condition between macOS updating its internal state and my code reading it
- A lock variable (`isApplyingProfile`) so a new profile switch can't start while a previous one is still running

Neither one fully fixed it, and `killall Dock` kept reporting success (`true`) even on switches that ended up stale. That points to the actual delay being inside macOS itself — the time it takes to fully kill and relaunch the Dock process — which isn't something Hammerspoon, dockutil, or a shell command can see or control. Looking into it, this turns out to be a known issue among people who script Dock changes professionally (Mac sysadmins managing whole fleets of machines run into the same thing), not something specific to how I built this.

At a normal switching pace it's reliable every time. It only shows up if you're rapidly flipping between desktops.

**There's a brief flicker on every switch.** The Dock process actually quits and restarts each time, which causes a short visual flash. That's just what happens any time you force the Dock to restart.

**Minimized windows can unminimize themselves.** If a window is minimized and you switch Spaces, it sometimes pops back up when you return. This isn't dockutil or my code touching window state directly (neither one does) — it's a downstream effect of the Dock briefly disappearing during `killall Dock`, which appears to interfere with how macOS tracks minimized-window state during that window.

**Possible future improvement:** all three of these would likely go away if the Dock could be refreshed without a full process restart. I looked into whether there's a known way to do this and found it's a widely-recognized limitation even among people who script Dock changes professionally at scale, not something with an easy fix. Digging into a lower-level workaround is a reasonable stretch goal for later, but not something I chased down for this version given the time cost versus payoff.

## Why I built it this way

**Hammerspoon instead of a standalone Swift/Python app** — macOS doesn't have a public, documented way to check which Space is currently active. Hammerspoon already has this built in through `hs.spaces`, so I used that instead of trying to reverse-engineer it myself from scratch.

**dockutil instead of editing the Dock's plist file directly** — the Dock's settings file has a messy, undocumented structure, and editing it by hand risks breaking your Dock. dockutil is a well-established tool built exactly for this, so there was no real reason to take on that risk myself.

## Built with

- [Hammerspoon](https://www.hammerspoon.org/) — macOS automation + Space detection
- Lua — the scripting language Hammerspoon runs
- [dockutil](https://github.com/kcrawford/dockutil) — Dock management
- Homebrew — package management
