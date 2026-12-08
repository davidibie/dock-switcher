hs.alert.show("Hello from Hammerspoon")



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

-- where the profiles get saved, so apps can be added/removed from the menu instead of in code
profilesFile = "/Users/david/Documents/Projects/dock-switcher/profiles.json"

-- starting profiles: only used the very first time, to create profiles.json.
-- after that, profiles.json is the source of truth (edit it from the menu bar)
defaultProfiles = {
    School = { name = "School",
             apps = {
                "/Applications/Notability.app/",
                "/Applications/Microsoft PowerPoint.app/",
                "/Applications/Visual Studio Code.app/"
             }
    },
    Work = { name = "Work",
             apps = {
                "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/",
                "/Applications/ChatGPT.app/",
                "/Applications/Claude.app/"
             }
    },
    Personal = { name = "Personal",
             apps = {
                "/Users/david/Applications/YouTube.app/",
                "/Users/david/Applications/Disney+.app/",
                "/Users/david/Applications/Netflix.app/"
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

profiles = loadProfiles()

spaceToProfile = {
    [4] = "School",
    [1] = "Work",
    [3] = "Personal"
}

isApplyingProfile = false
currentProfileKey = nil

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

    hs.execute("/opt/homebrew/bin/dockutil --remove all --no-restart") --[[tells dockutil not to reload 
    the dock yet after this change. Since we're removing the whole dock rn and going to add in like the
    same instant, then it's just better and easier on the cpu that it does it all in one go]]
    
    for i, appPath in ipairs(profile.apps) do
        hs.execute("/opt/homebrew/bin/dockutil --add '" .. appPath .. "' --no-restart")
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

    -- keep the same trailing-slash format as the other paths
    if not appPath:find("/$") then
        appPath = appPath .. "/"
    end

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

function removeAppFromProfile(profileKey, index)
    local profile = profiles[profileKey]
    local removed = table.remove(profile.apps, index)
    saveProfiles()
    hs.alert.show("Removed " .. appName(removed) .. " from " .. profile.name)
    refreshIfCurrent(profileKey)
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

local icon = hs.image.imageFromPath("/Users/david/Documents/Projects/dock-switcher/icon.png")
if icon then
    dockMenu:setIcon(icon:setSize({ w = 18, h = 18 }), false)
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

    -- editing: one submenu for adding, one for removing
    local addItems = {}
    local removeItems = {}
    for i, key in ipairs(profileOrder) do
        table.insert(addItems, {
            title = profiles[key].name,
            fn = function() addAppToProfile(key) end
        })

        local appItems = {}
        for j, appPath in ipairs(profiles[key].apps) do
            table.insert(appItems, {
                title = appName(appPath),
                fn = function() removeAppFromProfile(key, j) end
            })
        end
        table.insert(removeItems, { title = profiles[key].name, menu = appItems })
    end
    table.insert(items, { title = "Add App to Profile", menu = addItems })
    table.insert(items, { title = "Remove App from Profile", menu = removeItems })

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