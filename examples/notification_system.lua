-- Notification System Example
--
-- Displays macOS native notifications when microphone status changes,
-- including a list of applications currently using the microphone.

local audiomonitor = require("audiomonitor")

-- Format process list for display
local function formatProcessList(processes)
    if not processes or #processes == 0 then
        return "No applications detected"
    end
    
    local appNames = {}
    for _, bundleID in ipairs(processes) do
        -- Extract app name from bundle ID (e.g., com.apple.FaceTime -> FaceTime)
        local appName = bundleID:match("%.([^%.]+)$") or bundleID
        table.insert(appNames, appName)
    end
    
    return table.concat(appNames, "\n")
end

-- Send notification
local function sendNotification(isActive)
    if isActive then
        local processes = audiomonitor.microphoneProcesses()
        local processInfo = formatProcessList(processes)
        
        hs.notify.show(
            "Microphone Active",
            "Applications using microphone:",
            processInfo
        )
    else
        hs.notify.show(
            "Microphone Inactive",
            "",
            "No applications are using the microphone"
        )
    end
end

-- Set up watcher
audiomonitor.watcher.setCallback(sendNotification)
audiomonitor.watcher.start()
