// Restart kanata when a keyboard from macos-dev-names-include appears after kanata started.
// kanata 1.12.0 registers only the listed keyboards that are connected at startup and
// re-captures those on reconnect by itself, so only a first-time arrival needs a restart.
// Event-driven: IOKit wakes this process when a keyboard appears, and a kqueue exit watch
// tells it when kanata restarts. Nothing polls while the keyboard set is unchanged.
//
// Usage: kanata-hotplug <gallium.kbd>
// KANATA_HOTPLUG_DRY_RUN=1 logs the restart instead of running it.

import Foundation
import IOKit

let service = "system/com.example.kanata"
// Wait for a multi-interface keyboard to finish enumerating before restarting once.
let settleDelay = 1.5

guard CommandLine.arguments.count == 2 else {
  FileHandle.standardError.write("usage: kanata-hotplug <gallium.kbd>\n".data(using: .utf8)!)
  exit(2)
}
let configPath = CommandLine.arguments[1]
let dryRun = ProcessInfo.processInfo.environment["KANATA_HOTPLUG_DRY_RUN"] != nil

// Keyboard names present when the current kanata process started.
var registered = Set<String>()
var kanataExitSource: DispatchSourceProcess?
var pendingRestart: DispatchWorkItem?

func log(_ message: String) {
  let formatter = DateFormatter()
  formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
  print("\(formatter.string(from: Date())) \(message)")
  fflush(stdout)
}

/// Quoted names inside the macos-dev-names-include block; reread so config edits apply.
func listedNames() -> Set<String> {
  guard let text = try? String(contentsOfFile: configPath, encoding: .utf8) else { return [] }
  var names = Set<String>()
  var inside = false
  for rawLine in text.split(separator: "\n") {
    let line = rawLine.trimmingCharacters(in: .whitespaces)
    if !inside {
      inside = line.hasPrefix("macos-dev-names-include")
      continue
    }
    if line.hasPrefix(")") { break }
    let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
    if line.hasPrefix("\""), parts.count >= 3 { names.insert(String(parts[1])) }
  }
  return names
}

/// Matching dictionary for keyboards: Generic Desktop page, Keyboard usage.
func keyboardMatching() -> CFMutableDictionary {
  let matching = IOServiceMatching("IOHIDEventService") as NSMutableDictionary
  matching["PrimaryUsagePage"] = 1
  matching["PrimaryUsage"] = 6
  return matching
}

/// Product names from an IOKit iterator; releases every object it visits.
func productNames(_ iterator: io_iterator_t) -> Set<String> {
  var names = Set<String>()
  while case let entry = IOIteratorNext(iterator), entry != 0 {
    let product = IORegistryEntryCreateCFProperty(entry, "Product" as CFString, kCFAllocatorDefault, 0)
    if let name = product?.takeRetainedValue() as? String { names.insert(name) }
    IOObjectRelease(entry)
  }
  return names
}

func presentNames() -> Set<String> {
  var iterator: io_iterator_t = 0
  guard IOServiceGetMatchingServices(kIOMainPortDefault, keyboardMatching(), &iterator) == KERN_SUCCESS else {
    return []
  }
  defer { IOObjectRelease(iterator) }
  return productNames(iterator)
}

@discardableResult
func launchctl(_ arguments: [String]) -> String {
  let process = Process()
  let pipe = Pipe()
  process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
  process.arguments = arguments
  process.standardOutput = pipe
  process.standardError = FileHandle.nullDevice
  guard (try? process.run()) != nil else { return "" }
  let output = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return String(decoding: output, as: UTF8.self)
}

func kanataPid() -> pid_t? {
  for line in launchctl(["print", service]).split(separator: "\n") {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.hasPrefix("pid = ") { return pid_t(trimmed.dropFirst(6)) }
  }
  return nil
}

/// Record what the current kanata process registered and get notified when it exits.
func watchKanata() {
  kanataExitSource?.cancel()
  kanataExitSource = nil
  guard let pid = kanataPid() else {
    // kanata is between launchd respawns; check again shortly.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { watchKanata() }
    return
  }
  registered = presentNames()
  log("kanata pid \(pid); registered: \(registered.intersection(listedNames()).sorted().joined(separator: ", "))")
  let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
  source.setEventHandler {
    log("kanata pid \(pid) exited")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { watchKanata() }
  }
  source.resume()
  kanataExitSource = source
}

func keyboardsAppeared(_ names: Set<String>) {
  let new = names.intersection(listedNames()).subtracting(registered)
  guard !new.isEmpty, pendingRestart == nil else { return }
  let work = DispatchWorkItem {
    pendingRestart = nil
    let arrived = presentNames().intersection(listedNames()).subtracting(registered)
    guard !arrived.isEmpty else { return }
    log("new keyboard: \(arrived.sorted().joined(separator: ", ")); restarting kanata")
    // Mark them registered now so the remaining interfaces of the same keyboard are ignored.
    registered.formUnion(arrived)
    if !dryRun { launchctl(["kickstart", "-k", service]) }
  }
  pendingRestart = work
  DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: work)
}

guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
  log("IONotificationPortCreate failed")
  exit(1)
}
IONotificationPortSetDispatchQueue(port, DispatchQueue.main)

var arrivalIterator: io_iterator_t = 0
let onArrival: IOServiceMatchingCallback = { _, iterator in keyboardsAppeared(productNames(iterator)) }
let status = IOServiceAddMatchingNotification(
  port, kIOFirstMatchNotification, keyboardMatching(), onArrival, nil, &arrivalIterator)
guard status == KERN_SUCCESS else {
  log("IOServiceAddMatchingNotification failed: \(status)")
  exit(1)
}
// Draining the iterator arms the notification; the keyboards already present are not new.
_ = productNames(arrivalIterator)

log("watching \(listedNames().count) listed keyboard names\(dryRun ? " (dry run)" : "")")
watchKanata()
dispatchMain()
