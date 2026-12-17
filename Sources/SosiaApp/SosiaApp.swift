import AppKit
import Foundation

/// Entry point. `--diagnose` prints the app's state as JSON and exits; `--diagnose-out <path>` writes it to a file
/// (use that when launching with `open --args`, which has no stdout). Debug builds also take `--wake`, which wakes at
/// launch for the overlay checks in `scripts/measure/overlay/`.
public enum SosiaApp {
  public static func main() {
    let app = NSApplication.shared
    let arguments = CommandLine.arguments
    if arguments.contains("--diagnose") {
      diagnose(outPath: value(after: "--diagnose-out", in: arguments))
      return
    }
    app.setActivationPolicy(.accessory)
    #if DEBUG
      let delegate = AppDelegate(wakeOnLaunch: arguments.contains("--wake"))
    #else
      let delegate = AppDelegate()
    #endif
    app.delegate = delegate
    app.run()
  }

  static func value(after flag: String, in arguments: [String]) -> String? {
    guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
  }

  private static func diagnose(outPath: String?) {
    do {
      let data = try DiagnoseReport.current(settings: SettingsStore().settings).json()
      if let outPath {
        try data.write(to: URL(filePath: outPath))
      } else {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
      }
    } catch {
      FileHandle.standardError.write(Data("diagnose failed: \(error)\n".utf8))
      exit(1)
    }
  }
}
