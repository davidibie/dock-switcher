#!/bin/bash
# Dock Switcher installer.
# Installs Hammerspoon and dockutil with Homebrew, then links this project's
# init.lua to the spot where Hammerspoon looks for its config.

set -e   # stop right away if any command fails

# the folder this script is in, so it works wherever you cloned the repo
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG_DIR="$HOME/.hammerspoon"
CONFIG_FILE="$CONFIG_DIR/init.lua"

echo "Setting up Dock Switcher..."

# 1. Make sure Homebrew is available
if ! command -v brew >/dev/null 2>&1; then
    if [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    else
        echo "Homebrew isn't installed. Get it from https://brew.sh, then run this script again."
        exit 1
    fi
fi

# 2. Hammerspoon is a full app, so it's installed as a cask
if [ -d "/Applications/Hammerspoon.app" ] || brew list --cask hammerspoon >/dev/null 2>&1; then
    echo "Hammerspoon is already installed."
else
    echo "Installing Hammerspoon..."
    brew install --cask hammerspoon
fi

# 3. dockutil is a command-line tool, so it's a normal install
if brew list dockutil >/dev/null 2>&1; then
    echo "dockutil is already installed."
else
    echo "Installing dockutil..."
    brew install dockutil
fi

if [ ! -x /opt/homebrew/bin/dockutil ]; then
    echo "Warning: dockutil isn't at /opt/homebrew/bin/dockutil. init.lua expects it there (Apple Silicon Macs)."
fi

# 4. Link init.lua into Hammerspoon's config folder
mkdir -p "$CONFIG_DIR"

if [ -L "$CONFIG_FILE" ] && [ "$(readlink "$CONFIG_FILE")" = "$PROJECT_DIR/init.lua" ]; then
    echo "init.lua is already linked."
else
    # keep any config that's already there instead of overwriting it
    if [ -e "$CONFIG_FILE" ] || [ -L "$CONFIG_FILE" ]; then
        BACKUP="$CONFIG_FILE.backup-$(date +%Y%m%d%H%M%S)"
        mv "$CONFIG_FILE" "$BACKUP"
        echo "Backed up your existing Hammerspoon config to $BACKUP"
    fi
    ln -s "$PROJECT_DIR/init.lua" "$CONFIG_FILE"
    echo "Linked $PROJECT_DIR/init.lua to $CONFIG_FILE"
fi

# 5. Open Hammerspoon
open -a Hammerspoon

echo ""
echo "Done. A few things left:"
echo "  1. If Hammerspoon asks for Accessibility access, allow it."
echo "  2. If Hammerspoon was already running, click its menu bar icon and choose Reload Config."
echo "  3. Look for the Dock Switcher icon in your menu bar."
