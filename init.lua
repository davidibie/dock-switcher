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
profiles = {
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

spaceToProfile = {
    [4] = "School",
    [1] = "Work",
    [3] = "Personal"
}

isApplyingProfile = false

function applyToProfile(profileKey)
    local profile = profiles[profileKey] --[[ for wtv key you wanna put in, it will map it to the index
    corresponds to the profiles, so that would be School, Work, or Personal in this situation]]
    if profile == nil then
        return -- safely exit in case there is a fail
    end

    isApplyingProfile = true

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

spaceWatcher:start()