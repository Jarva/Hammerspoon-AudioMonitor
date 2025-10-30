import AudioToolbox
import Cocoa
import Foundation
import LuaSkin

/// === audiomonitor.watcher ===
///
/// Watch for changes in microphone usage status

// MARK: - Custom Error Type

enum WatcherError: Error, LocalizedError {
  case failedToGetDefaultInputDevice(OSStatus)
  case failedToAddPropertyListener(OSStatus)
  case failedToAddDeviceChangeListener(OSStatus)
  case callbackNotSet

  var errorDescription: String? {
    switch self {
    case .failedToGetDefaultInputDevice(let status):
      return "Failed to get default input device (status: \(status))"
    case .failedToAddPropertyListener(let status):
      return "Failed to add property listener (status: \(status))"
    case .failedToAddDeviceChangeListener(let status):
      return "Failed to add device change listener (status: \(status))"
    case .callbackNotSet:
      return "You must call audiomonitor.watcher.setCallback() before start()"
    }
  }
}

// MARK: - Property Address Constants

extension AudioObjectPropertyAddress {
  fileprivate static let microphoneIsRunning = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  fileprivate static let defaultInputDevice = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultInputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )
}

// MARK: - Watcher Implementation

private final class AudioMonitorWatcher {
  var callback: Int32 = LUA_NOREF
  var isRunning = false
  var microphoneDeviceID = AudioDeviceID(kAudioObjectUnknown)
  var propertyListenerBlock: AudioObjectPropertyListenerBlock?
  var deviceChangeBlock: AudioObjectPropertyListenerBlock?
  var gcCanary: LSGCCanary?
  var lastKnownState: Bool?

  func stopListening() {
    removePropertyListener()
    removeDeviceChangeListener()
    isRunning = false
    lastKnownState = nil
  }

  private func removePropertyListener() {
    guard let block = propertyListenerBlock else { return }

    var address = AudioObjectPropertyAddress.microphoneIsRunning
    AudioObjectRemovePropertyListenerBlock(
      microphoneDeviceID,
      &address,
      DispatchQueue.global(qos: .default),
      block
    )
    propertyListenerBlock = nil
  }

  private func removeDeviceChangeListener() {
    guard let block = deviceChangeBlock else { return }

    var address = AudioObjectPropertyAddress.defaultInputDevice
    AudioObjectRemovePropertyListenerBlock(
      AudioObjectID(kAudioObjectSystemObject),
      &address,
      DispatchQueue.global(qos: .default),
      block
    )
    deviceChangeBlock = nil
  }
}

// MARK: - Singleton State

private enum WatcherState {
  static let refTableKey = "audiomonitor.watcher"
  static var refTable: Int32 = LUA_NOREF
  static var watcher: AudioMonitorWatcher?
}

// MARK: - LuaSkin Helper

extension LuaSkin {
  /// Safely get LuaSkin instance with proper typing
  fileprivate static func instance(from L: LuaState) -> LuaSkin? {
    guard let skinObj = LuaSkin.shared(with: L) else { return nil }
    return skinObj as? LuaSkin
  }
}

// MARK: - Helper Functions

private func getDefaultInputDeviceID() throws -> AudioDeviceID {
  var deviceID = AudioDeviceID(kAudioObjectUnknown)
  var size = UInt32(MemoryLayout<AudioDeviceID>.size)
  var address = AudioObjectPropertyAddress.defaultInputDevice

  let status = AudioObjectGetPropertyData(
    AudioObjectID(kAudioObjectSystemObject),
    &address,
    0,
    nil,
    &size,
    &deviceID
  )

  guard status == noErr else {
    throw WatcherError.failedToGetDefaultInputDevice(status)
  }

  return deviceID
}

private func isMicrophoneActive(_ deviceID: AudioDeviceID) -> Bool {
  var isRunning: UInt32 = 0
  var size = UInt32(MemoryLayout<UInt32>.size)
  var address = AudioObjectPropertyAddress.microphoneIsRunning

  let status = AudioObjectGetPropertyData(
    deviceID,
    &address,
    0,
    nil,
    &size,
    &isRunning
  )

  return status == noErr && isRunning != 0
}

// MARK: - Callback Helpers

private func triggerCallback(isActive: Bool, skin: LuaSkin) {
  guard let watcher = WatcherState.watcher,
    watcher.callback != LUA_NOREF
  else {
    return
  }

  // Only trigger if state has changed
  if watcher.lastKnownState == isActive {
    return
  }

  watcher.lastKnownState = isActive

  skin.pushLuaRef(WatcherState.refTable, ref: watcher.callback)
  lua_pushboolean(skin.l, isActive ? 1 : 0)
  skin.protectedCallAndError("audiomonitor.watcher callback", nargs: 1, nresults: 0)
}

private func createPropertyListenerBlock() -> AudioObjectPropertyListenerBlock {
  return { _, _ in
    DispatchQueue.main.async {
      guard let skinObj = LuaSkin.shared(with: nil),
        let skin = skinObj as? LuaSkin,
        let watcher = WatcherState.watcher,
        let canary = watcher.gcCanary,
        skin.check(canary)
      else {
        return
      }

      let isActive = isMicrophoneActive(watcher.microphoneDeviceID)
      triggerCallback(isActive: isActive, skin: skin)
    }
  }
}

private func createDeviceChangeBlock() -> AudioObjectPropertyListenerBlock {
  return { _, _ in
    DispatchQueue.main.async {
      guard let skinObj = LuaSkin.shared(with: nil),
        let skin = skinObj as? LuaSkin,
        let watcher = WatcherState.watcher,
        let canary = watcher.gcCanary,
        skin.check(canary)
      else {
        return
      }

      // Remove old listener
      if let propertyBlock = watcher.propertyListenerBlock {
        var addr = AudioObjectPropertyAddress.microphoneIsRunning
        AudioObjectRemovePropertyListenerBlock(
          watcher.microphoneDeviceID,
          &addr,
          DispatchQueue.global(qos: .default),
          propertyBlock
        )
      }

      // Get new device and add listener
      if let newDeviceID = try? getDefaultInputDeviceID() {
        watcher.microphoneDeviceID = newDeviceID

        if let propertyBlock = watcher.propertyListenerBlock {
          var addr = AudioObjectPropertyAddress.microphoneIsRunning
          AudioObjectAddPropertyListenerBlock(
            watcher.microphoneDeviceID,
            &addr,
            DispatchQueue.global(qos: .default),
            propertyBlock
          )

          let isActive = isMicrophoneActive(watcher.microphoneDeviceID)
          triggerCallback(isActive: isActive, skin: skin)
        }
      }
    }
  }
}

// MARK: - Lua API Functions

/// audiomonitor.watcher.setCallback(fn)
/// Function
/// Sets the callback function for the audio monitor watcher
///
/// Parameters:
///  * fn - A callback function, or nil to remove a previously set callback
///
/// Returns:
///  * None
@_cdecl("audiomonitorwatcher_setCallback")
func audiomonitorwatcher_setCallback(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L)
  else {
    return 0
  }

  // Initialize watcher if needed
  if WatcherState.watcher == nil {
    let watcher = AudioMonitorWatcher()
    watcher.gcCanary = skin.createGCCanary()
    WatcherState.watcher = watcher
  }

  guard let watcher = WatcherState.watcher else { return 0 }

  // Clear previous callback
  watcher.callback = skin.luaUnref(WatcherState.refTable, ref: watcher.callback)

  // Set new callback or stop if nil
  let luaType = lua_type(L, 1)
  switch luaType {
  case LUA_TFUNCTION:
    lua_pushvalue(L, 1)
    watcher.callback = skin.luaRef(WatcherState.refTable)

  case LUA_TNIL:
    _ = audiomonitorwatcher_stop(L)

  default:
    break
  }

  return 0
}

/// audiomonitor.watcher.start()
/// Function
/// Starts the audio monitor watcher
///
/// Parameters:
///  * None
///
/// Returns:
///  * None
@_cdecl("audiomonitorwatcher_start")
func audiomonitorwatcher_start(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L),
    let watcher = WatcherState.watcher,
    watcher.callback != LUA_NOREF
  else {
    LuaSkin.instance(from: L!)?.logError(WatcherError.callbackNotSet.localizedDescription)
    return 0
  }

  guard !watcher.isRunning else { return 0 }

  // Reset state tracking
  watcher.lastKnownState = nil

  // Get default input device
  do {
    watcher.microphoneDeviceID = try getDefaultInputDeviceID()
  } catch {
    skin.logError("audiomonitor.watcher.start() - \(error.localizedDescription)")
    return 0
  }

  // Create and add property listener
  watcher.propertyListenerBlock = createPropertyListenerBlock()

  if let block = watcher.propertyListenerBlock {
    var address = AudioObjectPropertyAddress.microphoneIsRunning
    let status = AudioObjectAddPropertyListenerBlock(
      watcher.microphoneDeviceID,
      &address,
      DispatchQueue.global(qos: .default),
      block
    )

    if status != noErr {
      skin.logError(
        "audiomonitor.watcher.start() - Failed to add property listener (status: \(status))"
      )
      watcher.propertyListenerBlock = nil
      return 0
    }
  }

  // Create and add device change listener
  watcher.deviceChangeBlock = createDeviceChangeBlock()

  if let block = watcher.deviceChangeBlock {
    var address = AudioObjectPropertyAddress.defaultInputDevice
    let status = AudioObjectAddPropertyListenerBlock(
      AudioObjectID(kAudioObjectSystemObject),
      &address,
      DispatchQueue.global(qos: .default),
      block
    )

    if status != noErr {
      skin.logError(
        "audiomonitor.watcher.start() - Failed to add device change listener (status: \(status))"
      )
    }
  }

  watcher.isRunning = true

  // Trigger initial callback
  let isActive = isMicrophoneActive(watcher.microphoneDeviceID)
  triggerCallback(isActive: isActive, skin: skin)

  return 0
}

/// audiomonitor.watcher.stop()
/// Function
/// Stops the audio monitor watcher
///
/// Parameters:
///  * None
///
/// Returns:
///  * None
@_cdecl("audiomonitorwatcher_stop")
func audiomonitorwatcher_stop(_ L: LuaState?) -> Int32 {
  guard let watcher = WatcherState.watcher,
    watcher.isRunning
  else {
    return 0
  }

  watcher.stopListening()
  return 0
}

/// audiomonitor.watcher.isRunning() -> boolean
/// Function
/// Gets the status of the audio monitor watcher
///
/// Parameters:
///  * None
///
/// Returns:
///  * A boolean, true if the watcher is running, false if not
@_cdecl("audiomonitorwatcher_isRunning")
func audiomonitorwatcher_isRunning(_ L: LuaState?) -> Int32 {
  guard let L = L else { return 0 }

  let isRunning = WatcherState.watcher?.isRunning ?? false
  lua_pushboolean(L, isRunning ? 1 : 0)
  return 1
}

/// Garbage collection handler
@_cdecl("audiomonitorwatcher_gc")
func audiomonitorwatcher_gc(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L),
    let watcher = WatcherState.watcher
  else {
    return 0
  }

  _ = audiomonitorwatcher_stop(L)
  watcher.callback = skin.luaUnref(WatcherState.refTable, ref: watcher.callback)

  if var canary = watcher.gcCanary {
    skin.destroy(&canary)
  }

  WatcherState.watcher = nil
  return 0
}

// MARK: - Library Initialisation

/// Entry point for require("audiomonitor.watcher.internal")
@_cdecl("luaopen_audiomonitor_watcher_internal")
public func luaopen_audiomonitor_watcher_internal(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L)
  else {
    return 0
  }

  var watcherLib: [luaL_Reg] = [
    luaL_Reg(name: strdup("setCallback"), func: audiomonitorwatcher_setCallback),
    luaL_Reg(name: strdup("start"), func: audiomonitorwatcher_start),
    luaL_Reg(name: strdup("stop"), func: audiomonitorwatcher_stop),
    luaL_Reg(name: strdup("isRunning"), func: audiomonitorwatcher_isRunning),
    luaL_Reg(name: nil, func: nil),
  ]

  var metaLib: [luaL_Reg] = [
    luaL_Reg(name: strdup("__gc"), func: audiomonitorwatcher_gc),
    luaL_Reg(name: nil, func: nil),
  ]

  WatcherState.refTable = watcherLib.withUnsafeMutableBufferPointer { funcBuffer in
    metaLib.withUnsafeMutableBufferPointer { metaBuffer in
      skin.registerLibrary(
        WatcherState.refTableKey,
        functions: funcBuffer.baseAddress,
        metaFunctions: metaBuffer.baseAddress
      )
    }
  }

  return 1
}
