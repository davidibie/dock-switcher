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
                "/Applications/Canvas.app/",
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
                "/Applications/YouTube.app/",
                "/Applications/Disney+.app/",
                "/Applications/Netflix.app/"
             }
    }
}

spaceToProfile = {
    [4] = "School",
    [1] = "Work",
    [3] = "Personal"
}

function applyToProfile(profileKey)
    local profile = profiles[profileKey] --[[ for wtv key you wanna put in, it will map it to the index
    corresponds to the profiles, so that would be School, Work, or Personal in this situation]]
    if profile == nil then
        return -- safely exit in case there is a fail
    end

    hs.execute("/opt/homebrew/bin/dockutil --remove all --no-restart") --[[tells dockutil not to reload 
    the dock yet after this change. Since we're removing the whole dock rn and going to add in like the
    same instant, then it's just better and easier on the cpu that it does it all in one go]]
    
    for i, appPath in ipairs(profile.apps) do
        hs.execute("/opt/homebrew/bin/dockutil --add '" .. appPath .. "' --no-restart")
    end

    hs.execute("killall Dock")
end

spaceWatcher = hs.spaces.watcher.new(function()
    local currentSpace = hs.spaces.focusedSpace()
    local profileKey = spaceToProfile[currentSpace]

    if profileKey == nil then return end
    applyToProfile(profileKey)
    --[[*OLD CODE*--hs.alert.show("You are now on Space: " .. currentSpace) --[[ .. in Luna is the same as + in
    Java only for concatenating though, + for arithmetic works the same.]]
end)

spaceWatcher:start()