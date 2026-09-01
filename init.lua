hs.alert.show("Hello from Hammerspoon")

spaceWatcher = hs.spaces.watcher.new(function()
    local currentSpace = hs.spaces.focusedSpace()
    hs.alert.show("You are now on Space: " .. currentSpace)
end)

spaceWatcher:start()