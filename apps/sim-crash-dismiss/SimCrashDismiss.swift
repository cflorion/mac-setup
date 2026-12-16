// SimCrashDismiss: closes the "X quit unexpectedly" dialogs of iOS Simulator
// processes, and only those. CI jobs on mac-old create, boot and delete
// simulator devices all day; their PosterBoard, SpringBoard, MobileCal… crash
// on boot or shutdown and each crash opens a modal dialog on the Mac. macOS has
// no setting for simulator processes only (DialogType none hides every app's
// dialog), so this agent reads the crash reports to learn which process names
// crashed inside a simulator, then presses "Ignorer"/"Ignore" on dialogs that
// name them. A dialog for a name whose newest report comes from a real Mac
// process is left alone. Needs Accessibility (System Settings > Privacy).
//
//   SimCrashDismiss          run forever (LaunchAgent)
//   SimCrashDismiss --dump   print the dialogs it can see, then exit
import AppKit
import ApplicationServices

let home = FileManager.default.homeDirectoryForCurrentUser.path
let reportDirs = ["\(home)/Library/Logs/DiagnosticReports", "/Library/Logs/DiagnosticReports"]
let stateDir = "\(home)/.local/state/sim-crash-dismiss"
let logPath = "\(home)/Library/Logs/sim-crash-dismiss.log"
// Processes that show the crash dialog.
let dialogOwners: Set<String> = ["com.apple.UserNotificationCenter", "com.apple.CrashReporterSupportHelper", "com.apple.ProblemReporter"]
let dismissTitles: Set<String> = ["Ignorer", "Ignore"]
let window: TimeInterval = 48 * 3600 // reports older than this no longer count

func log(_ s: String) {
  let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
  let line = "\(f.string(from: Date())) \(s)\n"
  if let h = FileHandle(forWritingAtPath: logPath) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
  else { try? line.write(toFile: logPath, atomically: true, encoding: .utf8) }
}

// MARK: crash reports

struct Report { let name: String; let date: Date; let simulator: Bool }
var cache: [String: Report?] = [:] // path -> parsed report (nil: not a crash report)

func parse(_ path: String, _ date: Date) -> Report? {
  guard let data = FileManager.default.contents(atPath: path),
        let nl = data.firstIndex(of: 0x0A),
        let header = try? JSONSerialization.jsonObject(with: data[..<nl]) as? [String: Any],
        let body = try? JSONSerialization.jsonObject(with: data[(nl + 1)...]) as? [String: Any]
  else { return nil }
  guard let name = (header["app_name"] as? String) ?? (body["procName"] as? String) else { return nil }
  let coalition = body["coalitionName"] as? String ?? ""
  let sim = coalition.contains("CoreSimulator.SimDevice") || (body["parentProc"] as? String) == "launchd_sim"
  return Report(name: name, date: date, simulator: sim)
}

/// Names whose newest recent crash report comes from a simulator process.
func simulatorNames() -> Set<String> {
  var newest: [String: Report] = [:]
  let cutoff = Date().addingTimeInterval(-window)
  for dir in reportDirs {
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
    for f in files where f.hasSuffix(".ips") {
      let path = "\(dir)/\(f)"
      guard let mtime = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
            mtime > cutoff else { continue }
      if cache[path] == nil { cache[path] = .some(parse(path, mtime)) }
      guard let r = cache[path] ?? nil else { continue }
      if let old = newest[r.name], old.date > r.date { continue }
      newest[r.name] = r
    }
  }
  // SIM_CRASH_DISMISS_EXTRA="Name1 Name2" adds names, to test with a Mac app.
  let extra = (ProcessInfo.processInfo.environment["SIM_CRASH_DISMISS_EXTRA"] ?? "").split(separator: " ").map(String.init)
  return Set(newest.values.filter(\.simulator).map(\.name)).union(extra)
}

// MARK: accessibility

func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
  var v: CFTypeRef?
  return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}
func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func string(_ e: AXUIElement, _ a: String) -> String? { attr(e, a) as? String }

/// All texts and buttons of one dialog window.
func walk(_ e: AXUIElement, _ texts: inout [String], _ buttons: inout [(String, AXUIElement)], depth: Int = 0) {
  guard depth < 12 else { return }
  let role = string(e, kAXRoleAttribute) ?? ""
  if role == kAXButtonRole, let t = string(e, kAXTitleAttribute) ?? string(e, kAXDescriptionAttribute) { buttons.append((t, e)) }
  for a in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
    if let s = string(e, a), !s.isEmpty { texts.append(s) }
  }
  for c in children(e) { walk(c, &texts, &buttons, depth: depth + 1) }
}

func dialogWindows() -> [(String, AXUIElement)] {
  var out: [(String, AXUIElement)] = []
  for app in NSWorkspace.shared.runningApplications {
    guard let id = app.bundleIdentifier, dialogOwners.contains(id) else { continue }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    var wins = attr(ax, kAXWindowsAttribute) as? [AXUIElement] ?? []
    if wins.isEmpty { wins = children(ax).filter { string($0, kAXRoleAttribute) == kAXWindowRole } }
    for w in wins { out.append((id, w)) }
  }
  return out
}

/// "PosterBoard a quitté de manière imprévue." / "PosterBoard quit unexpectedly."
func crashedName(in texts: [String], among names: Set<String>) -> String? {
  for t in texts where t.contains("imprévue") || t.contains("unexpectedly") {
    for n in names where t.hasPrefix(n + " ") { return n }
  }
  return nil
}

// MARK: main

if CommandLine.arguments.contains("--dump") {
  print("trusted:", AXIsProcessTrusted())
  print("simulator names:", simulatorNames().sorted())
  for (owner, w) in dialogWindows() {
    var texts: [String] = [], buttons: [(String, AXUIElement)] = []
    walk(w, &texts, &buttons)
    print("[\(owner)] texts=\(texts) buttons=\(buttons.map(\.0))")
  }
  exit(0)
}

try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
let untrusted = "\(stateDir)/untrusted"
let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
if !AXIsProcessTrustedWithOptions(opts) { log("waiting for Accessibility") }

var names: Set<String> = []
var lastRefresh = Date.distantPast
while true {
  if AXIsProcessTrusted() {
    try? FileManager.default.removeItem(atPath: untrusted)
    if Date().timeIntervalSince(lastRefresh) > 30 { names = simulatorNames(); lastRefresh = Date() }
    if !names.isEmpty {
      for (_, w) in dialogWindows() {
        var texts: [String] = [], buttons: [(String, AXUIElement)] = []
        walk(w, &texts, &buttons)
        guard let n = crashedName(in: texts, among: names) else { continue }
        if let b = buttons.first(where: { dismissTitles.contains($0.0) }) {
          AXUIElementPerformAction(b.1, kAXPressAction as CFString)
          log("dismissed: \(n) (simulator)")
          lastRefresh = .distantPast
        }
      }
    }
  } else {
    FileManager.default.createFile(atPath: untrusted, contents: nil)
  }
  Thread.sleep(forTimeInterval: 3)
}
