import AudioToolbox
import Cocoa
import Foundation
import LuaSkin

/// === audiomonitor ===
///
/// Monitor audio and microphone usage on macOS
///
/// This module provides process-level monitoring of audio input (microphone) usage.

// MARK: - Custom Error Type

enum AudioMonitorError: Error, LocalizedError {
  case failedToGetProcessListSize(OSStatus)
  case failedToGetProcessList(OSStatus)
  case failedToGetDefaultInputDevice(OSStatus)
  case failedToCheckMicrophoneStatus(OSStatus)

  var errorDescription: String? {
    switch self {
    case .failedToGetProcessListSize(let status):
      return "Failed to get process list size (status: \(status))"
    case .failedToGetProcessList(let status):
      return "Failed to get process list (status: \(status))"
    case .failedToGetDefaultInputDevice(let status):
      return "Failed to get default input device (status: \(status))"
    case .failedToCheckMicrophoneStatus(let status):
      return "Failed to check microphone status (status: \(status))"
    }
  }
}

// MARK: - Library State

private enum LibraryState {
  static let userdataTag = "audiomonitor"
  static var refTable: Int32 = LUA_NOREF
}

// MARK: - AudioObjectPropertyAddress Extensions

extension AudioObjectPropertyAddress {
  fileprivate static let processObjectList = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyProcessObjectList,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  fileprivate static let defaultInputDevice = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultInputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  fileprivate static let deviceIsRunningSomewhere = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  fileprivate static func processIsRunningInput() -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyIsRunningInput,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
  }

  fileprivate static func processBundleID() -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyBundleID,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
  }
}

// MARK: - AudioObject Helper

private enum AudioObject {
  static let system = AudioObjectID(kAudioObjectSystemObject)

  /// Get property data size
  static func getPropertyDataSize(
    _ objectID: AudioObjectID,
    address: inout AudioObjectPropertyAddress
  ) throws -> UInt32 {
    var dataSize: UInt32 = 0
    let status = AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &dataSize)

    guard status == noErr else {
      throw AudioMonitorError.failedToGetProcessListSize(status)
    }

    return dataSize
  }

  /// Get property data
  static func getPropertyData<T>(
    _ objectID: AudioObjectID,
    address: inout AudioObjectPropertyAddress,
    value: inout T
  ) throws {
    var dataSize = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) { pointer in
      AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, pointer)
    }

    guard status == noErr else {
      throw AudioMonitorError.failedToGetProcessList(status)
    }
  }
}

// MARK: - LuaSkin Helper

extension LuaSkin {
  /// Safely get LuaSkin instance with proper typing
  fileprivate static func instance(from L: LuaState) -> LuaSkin? {
    guard let skinObj = LuaSkin.shared(with: L) else { return nil }
    return skinObj as? LuaSkin
  }

  /// Push error to Lua stack
  fileprivate func pushError(_ error: Error, to L: LuaState) {
    lua_pushnil(L)
    pushNSObject(error.localizedDescription)
  }
}

// MARK: - Core Functionality

/// Get list of processes currently using the microphone
private func getRunningInputAudioProcesses() throws -> [String] {
  var address = AudioObjectPropertyAddress.processObjectList
  let dataSize = try AudioObject.getPropertyDataSize(AudioObject.system, address: &address)

  let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
  var processIDs = [AudioObjectID](repeating: 0, count: count)

  let status = processIDs.withUnsafeMutableBufferPointer { buffer -> OSStatus in
    guard let baseAddress = buffer.baseAddress else {
      return OSStatus(kAudioHardwareUnspecifiedError)
    }
    var size = dataSize
    return AudioObjectGetPropertyData(
      AudioObject.system,
      &address,
      0,
      nil,
      &size,
      baseAddress
    )
  }

  guard status == noErr else {
    throw AudioMonitorError.failedToGetProcessList(status)
  }

  // Use compactMap for more Swift-like filtering and mapping
  return processIDs.compactMap { processID in
    getProcessBundleID(for: processID)
  }
}

/// Get bundle ID for a specific process
private func getProcessBundleID(for processID: AudioObjectID) -> String? {
  // Check if process is running input
  var isRunningAddress = AudioObjectPropertyAddress.processIsRunningInput()
  var isRunning: UInt32 = 0
  var dataSize = UInt32(MemoryLayout<UInt32>.size)

  var status = AudioObjectGetPropertyData(
    processID,
    &isRunningAddress,
    0,
    nil,
    &dataSize,
    &isRunning
  )

  guard status == noErr, isRunning != 0 else {
    return nil
  }

  // Get bundle ID
  var bundleIDAddress = AudioObjectPropertyAddress.processBundleID()
  var bundleIDRef: Unmanaged<CFString>?
  dataSize = UInt32(MemoryLayout<CFString>.size)

  status = withUnsafeMutablePointer(to: &bundleIDRef) { pointer in
    AudioObjectGetPropertyData(
      processID,
      &bundleIDAddress,
      0,
      nil,
      &dataSize,
      pointer
    )
  }

  guard status == noErr,
    let bundleIDRef = bundleIDRef
  else {
    return nil
  }

  let bundleID = bundleIDRef.takeRetainedValue() as String
  return bundleID.isEmpty ? nil : bundleID
}

/// Get the default input device ID
private func getDefaultInputDeviceID() throws -> AudioDeviceID {
  var deviceID = AudioDeviceID(kAudioObjectUnknown)
  var address = AudioObjectPropertyAddress.defaultInputDevice

  try AudioObject.getPropertyData(AudioObject.system, address: &address, value: &deviceID)

  return deviceID
}

/// Check if microphone is currently active
private func isMicrophoneActive() throws -> Bool {
  let deviceID = try getDefaultInputDeviceID()

  var address = AudioObjectPropertyAddress.deviceIsRunningSomewhere
  var isRunning: UInt32 = 0
  var size = UInt32(MemoryLayout<UInt32>.size)

  let status = AudioObjectGetPropertyData(
    deviceID,
    &address,
    0,
    nil,
    &size,
    &isRunning
  )

  guard status == noErr else {
    throw AudioMonitorError.failedToCheckMicrophoneStatus(status)
  }

  return isRunning != 0
}

// MARK: - Lua API Functions

/// audiomonitor.microphoneProcesses() -> table or nil, string
/// Function
/// Get a list of processes currently using the microphone
///
/// Parameters:
///  * None
///
/// Returns:
///  * A table containing bundle IDs of processes using the microphone, or nil and an error string
///
/// Notes:
///  * The returned table contains bundle identifiers (e.g., "com.apple.FaceTime")
///  * An empty table means no processes are currently using the microphone
@_cdecl("audiomonitor_microphoneprocesses")
func audiomonitor_microphoneprocesses(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L)
  else {
    return 0
  }

  do {
    let processes = try getRunningInputAudioProcesses()
    skin.pushNSObject(processes)
    return 1
  } catch {
    skin.pushError(error, to: L)
    return 2
  }
}

/// audiomonitor.isMicrophoneActive() -> boolean or nil, string
/// Function
/// Check if the microphone is currently active
///
/// Parameters:
///  * None
///
/// Returns:
///  * A boolean indicating whether the microphone is active, or nil and an error string
///
/// Notes:
///  * This checks if the default input device is running
///  * Returns true if any application is currently using the microphone
@_cdecl("audiomonitor_ismicrophoneactive")
func audiomonitor_ismicrophoneactive(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L)
  else {
    return 0
  }

  do {
    let isActive = try isMicrophoneActive()
    lua_pushboolean(L, isActive ? 1 : 0)
    return 1
  } catch {
    skin.pushError(error, to: L)
    return 2
  }
}

// MARK: - Lua Infrastructure

/// Entry point for require("audiomonitor.internal")
@_cdecl("luaopen_audiomonitor_internal")
public func luaopen_audiomonitor_internal(_ L: LuaState?) -> Int32 {
  guard let L = L,
    let skin = LuaSkin.instance(from: L)
  else {
    return 0
  }

  var audiomonitorLib: [luaL_Reg] = [
    luaL_Reg(name: strdup("microphoneProcesses"), func: audiomonitor_microphoneprocesses),
    luaL_Reg(name: strdup("isMicrophoneActive"), func: audiomonitor_ismicrophoneactive),
    luaL_Reg(name: nil, func: nil),
  ]

  LibraryState.refTable = audiomonitorLib.withUnsafeMutableBufferPointer { buffer in
    let nullPtr: UnsafePointer<luaL_Reg>? = nil
    return skin.registerLibrary(
      LibraryState.userdataTag, functions: buffer.baseAddress, metaFunctions: nullPtr)
  }

  // Register the watcher as a subtable
  _ = luaopen_audiomonitor_watcher_internal(L)
  lua_setfield(L, -2, "watcher")

  return 1
}
