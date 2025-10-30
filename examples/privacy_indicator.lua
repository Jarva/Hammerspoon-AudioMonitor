-- Privacy Indicator Example
--
-- Creates a menubar indicator that shows the current microphone status
-- and updates in real-time when the status changes.

local audiomonitor = require("audiomonitor")

-- Create menubar indicator
local menubar = hs.menubar.new()

-- Update indicator
local function updateIndicator(isActive)
    if isActive then
        menubar:setTitle("🟢")
        menubar:setTooltip("Microphone Active")
    else
        menubar:setTitle("🔴")
        menubar:setTooltip("Microphone Inactive")
    end
end

-- Set up watcher
audiomonitor.watcher.setCallback(updateIndicator)
audiomonitor.watcher.start()

-- Initialize
updateIndicator(audiomonitor.isMicrophoneActive())
