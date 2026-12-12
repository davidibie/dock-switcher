


--[[
output, status = hs.execute("whoami") it returns 4 values output (the actual text command
printed aka what you would see if you typed it out in Terminal yourself), status (true or false, 
depending on if the command succeeded or failed), then the other two are type (how it exited),
and rc (exit code, just standard Unix convention) -> output, status, type, rc = hc.execute("command")
output= string.gsub(output, "\n", "")
hs.alert.show(output) common gotcha, command-line tool output almost always has a trailing newline 
you need to manually trim if you're going to display or process it elsewhere.

dockOutput, status = hs.execute("/opt/homebrew/bin/dockutil --list")
print("Status: " ..tostring(status))
print("Output: " ..tostring(dockOutput))
]]

-- find the project folder. init.lua is symlinked into ~/.hammerspoon, so follow the link to the real folder
projectDir = hs.configdir
local realInit = hs.fs.pathToAbsolute(hs.configdir .. "/init.lua")
if realInit then
    projectDir = realInit:match("(.+)/init%.lua$") or hs.configdir
end
print("Project folder: " .. projectDir)

-- where the profiles get saved, so apps can be added/removed from the menu instead of in code
profilesFile = projectDir .. "/profiles.json"

-- starting profiles: only used the very first time, to create profiles.json.
-- they only use apps that come with every Mac, so it works out of the box.
-- after that, profiles.json is the source of truth (edit it from the menu bar)
defaultProfiles = {
    School = { name = "School",
             apps = {
                "/System/Applications/Notes.app/",
                "/System/Applications/Calendar.app/",
                "/System/Applications/Reminders.app/"
             }
    },
    Work = { name = "Work",
             apps = {
                "/System/Applications/Mail.app/",
                "/System/Applications/Messages.app/",
                "/System/Applications/FaceTime.app/"
             }
    },
    Personal = { name = "Personal",
             apps = {
                "/System/Applications/Music.app/",
                "/System/Applications/Photos.app/",
                "/System/Applications/Maps.app/"
             }
    }
}

function loadProfiles()
    if hs.fs.attributes(profilesFile) then
        local loaded = hs.json.read(profilesFile)
        if loaded then
            return loaded
        end
        print("profiles.json exists but couldn't be read, using defaults (file left untouched)")
        return defaultProfiles
    end

    -- first run: no file yet, so create it from the defaults
    hs.json.write(defaultProfiles, profilesFile, true, true)
    return defaultProfiles
end

function saveProfiles()
    local ok = hs.json.write(profiles, profilesFile, true, true)
    if not ok then
        hs.alert.show("Couldn't save profiles.json")
    end
end

-- true only the very first time, before profiles.json exists
isFirstRun = not hs.fs.attributes(profilesFile)

profiles = loadProfiles()

if isFirstRun then
    hs.alert.show("Welcome to Dock Switcher! Click the menu bar icon to pick a profile or edit profiles. \n\t\t\t\tAuto-switching is off by default, turn it on from the menu bar.", 5)
end

-- a spacer in a profile is stored as one of these words instead of an app path.
-- left side = what dockutil calls it, right side = what the Dock's settings file calls it
spacerTypes = {
    ["spacer"] = "spacer-tile",
    ["small-spacer"] = "small-spacer-tile",
    ["flex-spacer"] = "flex-spacer-tile"
}

spaceToProfile = {
    [4] = "School",
    [1] = "Work",
    [3] = "Personal"
}

isApplyingProfile = false

-- which profile is on the Dock right now (remembered even after a reload)
currentProfileKey = hs.settings.get("currentProfileKey")
if currentProfileKey and not profiles[currentProfileKey] then
    currentProfileKey = nil
end

function applyToProfile(profileKey)
    local profile = profiles[profileKey] --[[ for wtv key you wanna put in, it will map it to the index
    corresponds to the profiles, so that would be School, Work, or Personal in this situation]]
    if profile == nil then
        return -- safely exit in case there is a fail
    end

    if isApplyingProfile then
        print("Already applying a profile, skipping")
        return
    end

    isApplyingProfile = true
    currentProfileKey = profileKey -- remember which profile is on the Dock right now
    hs.settings.set("currentProfileKey", profileKey)

    hs.execute("/opt/homebrew/bin/dockutil --remove all --no-restart") --[[tells dockutil not to reload 
    the dock yet after this change. Since we're removing the whole dock rn and going to add in like the
    same instant, then it's just better and easier on the cpu that it does it all in one go]]
    
    for i, entry in ipairs(profile.apps) do
        if spacerTypes[entry] then
            hs.execute("/opt/homebrew/bin/dockutil --add '' --type " .. entry .. " --section apps --no-restart")
        else
            hs.execute("/opt/homebrew/bin/dockutil --add '" .. entry .. "' --no-restart")
        end
    end

    hs.timer.doAfter(0.5, function()
        local killOutput, killStatus = hs.execute("killall Dock")
        print("Killall status: " .. tostring(killStatus) .. " | Output: " .. tostring(killOutput))
        isApplyingProfile = false
    end)
end

-- turns "/Applications/Notability.app/" into "Notability" for menu labels
function appName(path)
    return path:match("([^/]+)%.app/?$") or path
end

-- menu label for any item in a profile: apps show their name, spacers show like [spacer]
function itemName(entry)
    if spacerTypes[entry] then
        return "[" .. entry .. "]"
    end
    return appName(entry)
end

-- keeps every app path in the same format (ending in a slash)
function withTrailingSlash(path)
    if not path:find("/$") then
        return path .. "/"
    end
    return path
end

-- turns "file:///Applications/Visual%20Studio%20Code.app/" into "/Applications/Visual Studio Code.app/"
function urlToPath(url)
    local path = url:gsub("^file://", "")
    path = path:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
    return path
end

-- if the profile being edited is the one on the Dock right now, redo the Dock so the change shows up
function refreshIfCurrent(profileKey)
    if currentProfileKey == profileKey then
        applyToProfile(profileKey)
    end
end

function addAppToProfile(profileKey)
    local profile = profiles[profileKey]
    local result = hs.dialog.chooseFileOrFolder("Choose an app to add to " .. profile.name, "/Applications", true, false, false, { "app" })
    if not result then
        return
    end

    local _, appPath = next(result)
    if not appPath then
        return
    end

    appPath = withTrailingSlash(appPath)

    for i, existing in ipairs(profile.apps) do
        if existing == appPath then
            hs.alert.show(appName(appPath) .. " is already in " .. profile.name)
            return
        end
    end

    table.insert(profile.apps, appPath)
    saveProfiles()
    hs.alert.show("Added " .. appName(appPath) .. " to " .. profile.name)
    refreshIfCurrent(profileKey)
end

-- adds a spacer at the end of the profile (drag it where you want in the Dock, then save the Dock)
function addSpacerToProfile(profileKey)
    local profile = profiles[profileKey]
    table.insert(profile.apps, "small-spacer")
    saveProfiles()
    hs.alert.show("Added a spacer to " .. profile.name)
    refreshIfCurrent(profileKey)
end

-- removes one item (an app or a spacer) from a profile
function removeFromProfile(profileKey, index)
    local profile = profiles[profileKey]
    local removed = table.remove(profile.apps, index)
    saveProfiles()
    hs.alert.show("Removed " .. itemName(removed) .. " from " .. profile.name)
    refreshIfCurrent(profileKey)
end

-- reads the Dock's settings file (read only) and returns its apps and spacers in order
function readDockItems()
    local dockPlist = hs.plist.read(os.getenv("HOME") .. "/Library/Preferences/com.apple.dock.plist")
    if not dockPlist then
        return nil
    end

    local list = {}
    for i, item in ipairs(dockPlist["persistent-apps"] or {}) do
        local tileType = item["tile-type"]
        if tileType == "file-tile" then
            local fileData = item["tile-data"] and item["tile-data"]["file-data"]
            local url = fileData and fileData["_CFURLString"]
            if url then
                table.insert(list, withTrailingSlash(urlToPath(url)))
            end
        else
            for marker, plistName in pairs(spacerTypes) do
                if plistName == tileType then
                    table.insert(list, marker)
                end
            end
        end
    end
    return list
end

-- saves whatever the Dock looks like right now into the profile that's currently applied
function saveDockToCurrentProfile()
    if not currentProfileKey then
        return
    end

    local profile = profiles[currentProfileKey]
    local newList = readDockItems()
    if not newList then
        hs.alert.show("Couldn't read the Dock settings")
        return
    end

    local answer = hs.dialog.blockAlert(
        "Save Dock to " .. profile.name .. "?",
        "This replaces what's saved in " .. profile.name .. " with the " .. #newList .. " items in your Dock right now.",
        "Save", "Cancel"
    )
    if answer ~= "Save" then
        return
    end

    profile.apps = newList
    saveProfiles()
    hs.alert.show("Saved Dock to " .. profile.name)
end

-- menu bar dropdown: pick a profile manually, edit profiles, with a toggle for auto-switching
profileOrder = { "School", "Work", "Personal" }
autoSwitchEnabled = false

function toggleAutoSwitch()
    autoSwitchEnabled = not autoSwitchEnabled
    if autoSwitchEnabled then
        spaceWatcher:start()
    else
        spaceWatcher:stop()
    end
end

dockMenu = hs.menubar.new()

local icon = hs.image.imageFromPath(projectDir .. "/icon.png")
if icon then
    dockMenu:setIcon(icon:setSize({ w = 22, h = 22 }), true)
else
    print("Icon not found, using text title instead")
    dockMenu:setTitle("Dock")
end

dockMenu:setMenu(function()
    local items = {}

    -- click a profile to apply it
    for i, key in ipairs(profileOrder) do
        table.insert(items, {
            title = profiles[key].name,
            fn = function() applyToProfile(key) end
        })
    end

    table.insert(items, { title = "-" })

    -- editing: submenus for adding apps, adding spacers, and removing items
    local addItems = {}
    local spacerItems = {}
    local removeItems = {}
    for i, key in ipairs(profileOrder) do
        table.insert(addItems, {
            title = profiles[key].name,
            fn = function() addAppToProfile(key) end
        })
        table.insert(spacerItems, {
            title = profiles[key].name,
            fn = function() addSpacerToProfile(key) end
        })

        local entryItems = {}
        for j, entry in ipairs(profiles[key].apps) do
            table.insert(entryItems, {
                title = itemName(entry),
                fn = function() removeFromProfile(key, j) end
            })
        end
        table.insert(removeItems, { title = profiles[key].name, menu = entryItems })
    end
    table.insert(items, { title = "Add App to Profile", menu = addItems })
    table.insert(items, { title = "Add Spacer to Profile", menu = spacerItems })
    table.insert(items, { title = "Remove Item from Profile", menu = removeItems })

    -- save the Dock as it looks right now into the profile that's currently applied
    table.insert(items, { title = "-" })
    if currentProfileKey then
        table.insert(items, {
            title = "Save Current Dock to " .. profiles[currentProfileKey].name,
            fn = saveDockToCurrentProfile
        })
    else
        table.insert(items, { title = "Save Current Dock (apply a profile first)", disabled = true })
    end

    table.insert(items, { title = "-" })
    table.insert(items, {
        title = "Auto-switch with Spaces",
        checked = autoSwitchEnabled,
        fn = toggleAutoSwitch
    })
    table.insert(items, { title = "-" })
    table.insert(items, { title = "Reload Config", fn = function() hs.reload() end })
    table.insert(items, { title = "Console", fn = function() hs.openConsole() end })
    table.insert(items, { title = "Hammerspoon Preferences", fn = function() hs.openPreferences() end })
    return items
end)

spaceWatcher = hs.spaces.watcher.new(function()
    hs.timer.doAfter(0.3, function()
        if isApplyingProfile then
            print("Already applying a profile, skipping this switch")
            return
        end

        local currentSpace = hs.spaces.focusedSpace()
        local profileKey = spaceToProfile[currentSpace]

        if profileKey == nil then
            print("No profile mapped to this space")
            return
        end

        print("Applying profile: " .. profileKey)
        applyToProfile(profileKey)
        print("Finished applying profile")
        --[[*OLD CODE*--hs.alert.show("You are now on Space: " .. currentSpace) --[[ .. in Luna is the same as + in
        Java only for concatenating though, + for arithmetic works the same.]]
    end)
end)

-- auto-switching is now off by default, turn it on from the menu bar instead
-- spaceWatcher:start()
