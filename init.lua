hs.alert.show("Hello from Hammerspoon")

spaceWatcher = hs.spaces.watcher.new(function()
    local currentSpace = hs.spaces.focusedSpace()
    hs.alert.show("You are now on Space: " .. currentSpace) --[[ .. in Luna is the same as + in
    Java only for concatenating though, + for arithmetic works the same.]]
end)

spaceWatcher:start()

output, status = hs.execute("whoami") --[[ it returns 4 values output (the actual text command
printed aka what you would see if you typed it out in Terminal yourself), status (true or false, 
depending on if the command succeeded or failed), then the other two are type (how it exited),
and rc (exit code, just standard Unix convention) -> output, status, type, rc = hc.execute("command")]]
output= string.gsub(output, "\n", "")
hs.alert.show(output) --[[common gotcha, command-line tool output almost always has a trailing newline 
you need to manually trim if you're going to display or process it elsewhere.]]

dockOutput, status = hs.execute("/opt/homebrew/bin/dockutil --list")
print("Status: " ..tostring(status))
print("Output: " ..tostring(dockOutput))
