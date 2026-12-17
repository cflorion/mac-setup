// builtin-display: turns the Mac's built-in screen off and on while an
// external screen is plugged in. Off really removes the screen from macOS
// (no window can go there), unlike brightness at zero.
//
//   builtin-display off | on | toggle | status | watch
//
// Uses the private CGSConfigureDisplayEnabled (CoreGraphics/SkyLight), the call
// display managers use; it is looked up at run time so a macOS that drops it
// gives a clear error instead of a crash. The change is made for the session
// only: logging out or restarting brings the screen back.
//
// Safety: `off` refuses when no other screen is active, and `watch` (run by the
// LaunchAgent io.github.cflorion.builtin-display) turns the built-in screen
// back on as soon as no external screen is left.
import CoreGraphics
import Foundation

typealias ConfigureEnabled = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError

let stateDir = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent(".local/state/builtin-display")
// Present while we keep the built-in screen off; holds its display id, because
// a disabled screen may leave the online list.
let offFile = stateDir.appendingPathComponent("off")

func log(_ message: String) {
  FileHandle.standardError.write(("builtin-display: " + message + "\n").data(using: .utf8)!)
}

func configureEnabled() -> ConfigureEnabled? {
  let libs = [
    "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
  ]
  for lib in libs {
    guard let handle = dlopen(lib, RTLD_NOW) else { continue }
    for name in ["CGSConfigureDisplayEnabled", "SLSConfigureDisplayEnabled"] {
      if let sym = dlsym(handle, name) { return unsafeBitCast(sym, to: ConfigureEnabled.self) }
    }
  }
  return nil
}

func displays(_ list: (UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?) -> CGError) -> [CGDirectDisplayID] {
  var ids = [CGDirectDisplayID](repeating: 0, count: 16)
  var count: UInt32 = 0
  guard list(16, &ids, &count) == .success else { return [] }
  return Array(ids.prefix(Int(count)))
}

func online() -> [CGDirectDisplayID] { displays(CGGetOnlineDisplayList) }
func active() -> [CGDirectDisplayID] { displays(CGGetActiveDisplayList) }

func savedBuiltin() -> CGDirectDisplayID? {
  guard let text = try? String(contentsOf: offFile, encoding: .utf8) else { return nil }
  return CGDirectDisplayID(text.trimmingCharacters(in: .whitespacesAndNewlines))
}

func builtin() -> CGDirectDisplayID? {
  (online() + active()).first { CGDisplayIsBuiltin($0) != 0 } ?? savedBuiltin()
}

// A sleeping screen leaves the active list but stays online and asleep; a
// disabled one is neither active nor asleep.
func isUp(_ id: CGDirectDisplayID) -> Bool { CGDisplayIsActive(id) != 0 || CGDisplayIsAsleep(id) != 0 }
func builtinIsOn() -> Bool { online().contains { CGDisplayIsBuiltin($0) != 0 && isUp($0) } }
func externals() -> [CGDirectDisplayID] { online().filter { CGDisplayIsBuiltin($0) == 0 && isUp($0) } }

func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool) -> Bool {
  guard let configure = configureEnabled() else {
    log("this macOS has no CGSConfigureDisplayEnabled")
    return false
  }
  var config: CGDisplayConfigRef?
  guard CGBeginDisplayConfiguration(&config) == .success else { return false }
  let err = configure(config, id, enabled)
  guard err == .success else {
    CGCancelDisplayConfiguration(config)
    log("CGSConfigureDisplayEnabled failed (\(err.rawValue))")
    return false
  }
  return CGCompleteDisplayConfiguration(config, .forSession) == .success
}

func turnOff() -> Int32 {
  guard builtinIsOn(), let id = builtin() else {
    print("L'écran intégré est déjà éteint.")
    return 0
  }
  guard !externals().isEmpty else {
    print("Aucun écran externe : l'écran intégré reste allumé.")
    return 1
  }
  try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
  try? "\(id)\n".write(to: offFile, atomically: true, encoding: .utf8)
  guard setEnabled(id, false) else {
    try? FileManager.default.removeItem(at: offFile)
    return 1
  }
  print("Écran intégré éteint.")
  return 0
}

func turnOn() -> Int32 {
  defer { try? FileManager.default.removeItem(at: offFile) }
  if builtinIsOn() {
    print("L'écran intégré est déjà allumé.")
    return 0
  }
  guard let id = builtin() else {
    log("built-in screen not found")
    return 1
  }
  guard setEnabled(id, true) else { return 1 }
  print("Écran intégré rallumé.")
  return 0
}

// Watchdog: brings the built-in screen back when the last external screen goes.
// A missing screen must be seen twice in a row (2 s apart) so a screen that
// blinks while reconfiguring does not count.
func watch() -> Never {
  var misses = 0
  func check() {
    let off = FileManager.default.fileExists(atPath: offFile.path)
    if off && builtinIsOn() {
      try? FileManager.default.removeItem(at: offFile)  // back on by other means
      misses = 0
      return
    }
    guard off, externals().isEmpty else { misses = 0; return }
    misses += 1
    if misses >= 2 {
      log("no external screen left, turning the built-in screen back on")
      _ = turnOn()
      misses = 0
    }
  }
  CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
    if flags.contains(.beginConfigurationFlag) { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NotificationCenter.default.post(name: .init("check"), object: nil) }
  }, nil)
  NotificationCenter.default.addObserver(forName: .init("check"), object: nil, queue: .main) { _ in check() }
  Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in check() }
  check()
  RunLoop.main.run()
  exit(0)
}

let command = CommandLine.arguments.dropFirst().first ?? "toggle"
switch command {
case "off": exit(turnOff())
case "on": exit(turnOn())
case "toggle": exit(builtinIsOn() ? turnOff() : turnOn())
case "status":
  print(builtinIsOn() ? "on" : "off")
  exit(0)
case "watch": watch()
default:
  print("usage: builtin-display off | on | toggle | status | watch")
  exit(2)
}
