import AXKit
import AppKit
import ApplicationServices
import Eyes
import Safety

// Accessibility coverage per app (docs/research/eyes-hands-safety.md §10.3), through the real walker. Prints counts
// and timings only, never a label or a value, so its output is safe to paste. Development only, never bundled.
//
//   swift run sosia-axprobe                 every regular app that is running
//   swift run sosia-axprobe Mail Safari     the named apps (running ones only)
//   swift run sosia-axprobe --enable-trees  also switch on thin Chromium and Electron trees, then put them back
//
// Needs Accessibility for the process that runs it. Password managers and the other excluded apps are never read.

let usage = "usage: sosia-axprobe [--enable-trees] [app name or bundle id …]"
let arguments = Array(CommandLine.arguments.dropFirst())
let enableTrees = arguments.contains("--enable-trees")
let names = arguments.filter { $0 != "--enable-trees" }
if names.contains("-h") || names.contains("--help") {
  print(usage)
  exit(0)
}
guard AXIsProcessTrusted() else {
  print("This process doesn't have Accessibility permission. Grant it to the app that runs this command.")
  exit(1)
}

let apps: [AppInfo] =
  names.isEmpty
  ? NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(Apps.info)
  : names.compactMap { name in
    let app = Apps.running(named: name)
    if app == nil { print("\(name): not running") }
    return app
  }

var snapshotter = Snapshotter(ax: AXService(), excluded: { Exclusions.defaults })
snapshotter.enablesTrees = enableTrees
print("app | ms cold | ms warm | seen | lines | actionable | labelled | coverage | note")
print("---|---|---|---|---|---|---|---|---")
for app in apps.sorted(by: { $0.name < $1.name }) {
  let name = app.bundleID ?? app.name
  do {
    let cold = try await snapshotter.snapshot(of: app)
    let warm = try await snapshotter.snapshot(of: app)
    let actionable = warm.nodes.filter { Pruning.actionable.contains($0.axRole) }
    let labelled = actionable.filter { $0.label != nil }
    let coverage = actionable.isEmpty ? 0 : Double(labelled.count) / Double(actionable.count)
    let note = [warm.partial ? "partial" : nil, warm.cut ? "cut" : nil, warm.isThin ? "thin" : nil]
      .compactMap { $0 }.joined(separator: " ")
    print(
      "\(name) | \(cold.elapsed.wholeMilliseconds) | \(warm.elapsed.wholeMilliseconds) | \(warm.seen) | \(warm.nodes.count) | "
        + "\(actionable.count) | \(labelled.count) | \(String(format: "%.0f%%", coverage * 100)) | \(note)")
  } catch {
    print("\(name) | – | – | – | – | – | – | – | \(error.words)")
  }
}

await snapshotter.restoreTrees()
