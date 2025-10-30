# audiomonitor

**Monitor microphone usage with Hammerspoon**

A standalone Hammerspoon extension that provides real-time monitoring of microphone activity and lists which applications are currently using the microphone.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

## Features

- Check if microphone is currently active
- List all applications using the microphone (by bundle ID)
- Real-time monitoring with callback notifications
- Automatic tracking of input device changes

## Requirements

- macOS 13.0 or later
- [Hammerspoon](https://www.hammerspoon.org/) installed

## Quick Start

### Installation

```bash
# Download and extract
unzip audiomonitor.zip

# Install to Hammerspoon
mv audiomonitor ~/.hammerspoon/
```

### Usage

```lua
local audiomonitor = require("audiomonitor")

-- Check microphone status (one-time)
print(audiomonitor.isMicrophoneActive())

-- Watch for changes (continuous)
audiomonitor.watcher.setCallback(function(isActive)
    hs.alert.show(isActive and "Mic ON" or "Mic OFF")
end)
audiomonitor.watcher.start()
```

## Examples

See the [`examples/`](examples/) directory for complete working examples:
- **[privacy_indicator.lua](examples/privacy_indicator.lua)** - Menubar indicator showing microphone status
- **[notification_system.lua](examples/notification_system.lua)** - Native notifications with app details when mic status changes

## API Reference

### Core Functions

#### `audiomonitor.isMicrophoneActive()`
Check if the microphone is currently active.

**Returns:**
- `true` if microphone is active
- `false` if microphone is inactive
- `nil, error` on error

**Example:**
```lua
local isActive = audiomonitor.isMicrophoneActive()
if isActive then
    print("Microphone is active")
end
```

#### `audiomonitor.microphoneProcesses()`
Get a list of bundle IDs for applications currently using the microphone.

**Returns:**
- `table` array of bundle ID strings
- `nil, error` on error

**Example:**
```lua
local processes = audiomonitor.microphoneProcesses()
if processes then
    for _, bundleID in ipairs(processes) do
        print("App using mic:", bundleID)
    end
end
```

### Watcher Functions

The watcher uses a singleton pattern - only one callback can be active at a time.

#### `audiomonitor.watcher.setCallback(fn)`
Set the callback function that will be called when microphone status changes.

**Parameters:**
- `fn` (function) - Callback function that receives a boolean parameter
  - `true` when microphone becomes active
  - `false` when microphone becomes inactive

**Example:**
```lua
audiomonitor.watcher.setCallback(function(isActive)
    if isActive then
        print("Microphone is now active")
        local processes = audiomonitor.microphoneProcesses()
        if processes then
            for _, bundleID in ipairs(processes) do
                print("  - " .. bundleID)
            end
        end
    else
        print("Microphone is now inactive")
    end
end)
```

#### `audiomonitor.watcher.start()`
Start monitoring microphone status changes.

**Returns:** `nil`

**Example:**
```lua
audiomonitor.watcher.start()
```

#### `audiomonitor.watcher.stop()`
Stop monitoring microphone status changes.

**Returns:** `nil`

**Example:**
```lua
audiomonitor.watcher.stop()
```

#### `audiomonitor.watcher.isRunning()`
Check if the watcher is currently running.

**Returns:**
- `true` if watcher is running
- `false` if watcher is stopped

**Example:**
```lua
if audiomonitor.watcher.isRunning() then
    print("Watcher is active")
end
```

## Building from Source

### Prerequisites

- macOS 13.0+
- Xcode Command Line Tools
- Hammerspoon installed at `/Applications/Hammerspoon.app`
- [just](https://github.com/casey/just) command runner

### Build Commands

This project uses **Swift Package Manager** with a `justfile` for convenient build automation:

```bash
# Build universal binary (arm64 + x86_64)
just build

# Install to Hammerspoon
just install

# Create distribution package
just package

# Clean build artifacts
just clean

# Show all available commands
just --list
```

### Development Workflow

1. Make changes to source files in `Sources/AudioMonitor/`
2. Run `just install` to build and install
3. Reload Hammerspoon
4. Test your changes

## Contributing

### Development Setup

1. Clone the repository
2. Install prerequisites (Xcode Command Line Tools, Hammerspoon, just)
3. Make your changes in `Sources/AudioMonitor/`
4. Test with `just install` and reload Hammerspoon
5. Submit PR with description of changes

## Credits

Built for the [Hammerspoon](https://www.hammerspoon.org/) automation platform.

Inspired by Hammerspoon's built-in `hs.audiodevice` module.

## Links

- [Hammerspoon Documentation](https://www.hammerspoon.org/docs/)
- [Hammerspoon GitHub](https://github.com/Hammerspoon/hammerspoon)
