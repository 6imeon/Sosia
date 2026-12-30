import AppKit
import Foundation
import WidgetFacts

/// Entry point. `--diagnose` prints the app's state as JSON and exits; `--diagnose-out <path>` writes it to a file
/// (use that when launching with `open --args`, which has no stdout). Debug builds also take `--wake`, which wakes at
/// launch for the overlay checks in `scripts/measure/overlay/`, and `--debug-story [--at ms] [--pause] [--quiet] [--dark]
/// [--widgets]`, which plays the Edge mockup's story on the overlay alone (docs/plan/07-edge-look.md), and
/// `--debug-settings [tab] [--colour name] [--dark | --light] [--welcome] [--widget kind]
/// [--setup [--fetching]] [--wrong-folder]`, which opens the settings window
/// with throwaway settings (plan 46). `--debug-permissions [--given n] [--offer]` shows the card of plan 79 with made-up answers,
/// asking macOS for nothing. `--debug-behind <file>` tries steps in apps behind the front one (plan 76). `--debug-tabs` tries
/// tabs in a browser of its own (plan 109).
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
      if arguments.contains("--debug-story") {
        // The overlay alone, playing the mockup's story: no microphone, no Claude, no tools.
        let story = StoryDelegate(
          at: value(after: "--at", in: arguments).flatMap(Double.init), pause: arguments.contains("--pause"),
          quiet: arguments.contains("--quiet"),
          sky: arguments.contains("--dark") ? .darkAqua : arguments.contains("--light") ? .aqua : nil)
        app.delegate = story
        app.run()
        return
      }
      if arguments.contains("--debug-settings") {
        let debug = SettingsDebugDelegate(arguments)
        app.delegate = debug
        app.run()
        return
      }
      if arguments.contains("--debug-permissions") {
        let debug = PermissionDebugDelegate(arguments)
        app.delegate = debug
        app.run()
        return
      }
      if arguments.contains("--scorecard") {
        let card = Scorecard(arguments)
        app.delegate = card
        app.run()
        return
      }
      if let out = value(after: "--debug-behind", in: arguments) {
        Task { @MainActor in
          await BehindProbe.run(to: out)
          NSApp.terminate(nil)
        }
        app.run()
        return
      }
      if let pid = value(after: "--debug-tabs", in: arguments).flatMap(pid_t.init),
        let out = value(after: "--out", in: arguments)
      {
        Task { @MainActor in
          if let script = value(after: "--script", in: arguments) {
            await TabProbe.script(script, pid: pid, to: out)
            NSApp.terminate(nil)
            return
          }
          if arguments.contains("--places") {
            await TabProbe.places(pid: pid, to: out)
            NSApp.terminate(nil)
            return
          }
          await TabProbe.run(pid: pid, to: out) { page in
            // The browser's own program, given its profile again, opens the page in the one that runs.
            guard let folder = value(after: "--profile", in: arguments),
              let pages = value(after: "--pages", in: arguments),
              let program = NSRunningApplication(processIdentifier: pid)?.executableURL
            else { return }
            _ = try? Process.run(program, arguments: ["--user-data-dir=" + folder, pages + "/" + page])
          }
          NSApp.terminate(nil)
        }
        app.run()
        return
      }
      if let out = value(after: "--debug-notices", in: arguments), let demo = value(after: "--chat-demo", in: arguments)
      {
        Task { @MainActor in
          await NoticeProbe.run(demo: demo, to: out)
          NSApp.terminate(nil)
        }
        app.run()
        return
      }
      if let out = value(after: "--debug-chat", in: arguments), let demo = value(after: "--chat-demo", in: arguments) {
        Task { @MainActor in
          await ChatProbe.run(demo: demo, to: out)
          NSApp.terminate(nil)
        }
        app.run()
        return
      }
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

#if DEBUG
  import Brain
  import Overlay

  /// Plays the Edge mockup's story on the overlay (debug builds only).
  final class StoryDelegate: NSObject, NSApplicationDelegate {
    private let overlay = Overlay()
    private let player: StoryPlayer

    init(at: Double?, pause: Bool, quiet: Bool, sky: NSAppearance.Name?) {
      // Night or day whatever the system says: the overlay and its glass follow the app's appearance.
      if let sky { NSApp.appearance = NSAppearance(named: sky) }
      player = StoryPlayer(overlay: overlay, at: at, pause: pause, quiet: quiet)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
      overlay.onStop = { NSApp.terminate(nil) }
      player.start()
      if CommandLine.arguments.contains("--widgets") { player.showWidgets() }
    }
  }

  /// The permissions card alone. The next one is given every two seconds unless `--given` says how many are.
  final class PermissionDebugDelegate: NSObject, NSApplicationDelegate {
    private let walk: PermissionWalk
    private let panel = PermissionPanel()

    init(_ arguments: [String]) {
      let (began, fixed) = (Date.now, SosiaApp.value(after: "--given", in: arguments).flatMap(Int.init))
      walk = PermissionWalk(
        check: { kind in
          if kind == .inputMonitoring { return .granted }
          let given = fixed ?? Int(Date.now.timeIntervalSince(began) / 2)
          return PermissionKind.allCases.firstIndex(of: kind).map { $0 < given } == true ? .granted : .notGranted
        }, ask: { _ in })
      if arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
      if arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
      walk.onShown = { [weak self] running in
        guard let self else { return }
        if running { panel.show(walk, colour: .blue) } else { NSApp.terminate(nil) }
      }
      if CommandLine.arguments.contains("--offer") { walk.offer() } else { walk.start() }
    }
  }

  /// Leaves the owner's login items alone.
  private struct NoLoginItem: LoginItem {
    var state: LoginItemState { .off }
    func set(_ on: Bool) throws {}
    func openSystemSettings() {}
  }

  /// The settings window alone, on settings, a key store and guides of its own, so nothing the owner has is read or
  /// changed (debug builds only).
  final class SettingsDebugDelegate: NSObject, NSApplicationDelegate {
    private let overlay = Overlay()
    private let arguments: [String]
    private var window: NSWindow?

    init(_ arguments: [String]) {
      self.arguments = arguments
      let sky: NSAppearance.Name? =
        arguments.contains("--dark") ? .darkAqua : arguments.contains("--light") ? .aqua : nil
      if let sky { NSApp.appearance = NSAppearance(named: sky) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
      let suite = "app.sosia.debug-settings"
      guard let defaults = UserDefaults(suiteName: suite) else { return NSApp.terminate(nil) }
      defaults.removePersistentDomain(forName: suite)
      let store = SettingsStore(defaults: defaults)
      store.settings.welcomed = !arguments.contains("--welcome")
      let guides = AppGuides(folder: FileManager.default.temporaryDirectory.appending(path: "sosia-debug-guides"))
      for app in ["Blender", "Figma", "DaVinci Resolve"] {
        _ = try? guides.save(key: "debug.\(app.filter(\.isLetter))", app: app, text: "A guide.", sources: [])
      }
      let catalog = ModelCatalog(defaults: nil)
      if let id = SosiaApp.value(after: "--connection", in: arguments) {
        store.settings.connection = ConnectionID(rawValue: id)
      }
      let first = Connections.with(store.settings.connection)
      let sample = ModelInfo(value: first.standard.model, label: "Sample 5.5", efforts: Effort.allCases)
      catalog.set([sample, ModelInfo(value: "sample-2", label: "Sample without effort")], on: first.id)
      catalog.set(
        PlanUsage(
          status: .allowed,
          windows: [
            UsageWindow(minutes: 300, used: 0.12, resetsAt: Date(timeIntervalSinceNow: 7_200)),
            UsageWindow(minutes: 10_080, used: 0.34, resetsAt: Date(timeIntervalSinceNow: 300_000)),
          ]), on: first.id)
      for plan in Connections.all where plan.payment == .plan {
        catalog.set(arguments.contains("--signed-out") ? .signedOut : .ready(plan: "go"), on: plan.id)
      }
      // Never the owner's own files.
      let scratch = FileManager.default.temporaryDirectory.appending(path: "sosia-debug-hooks-\(UUID().uuidString)")
      let hooks = CodingTool.allCases.map { tool in
        HookOffer(
          answer: nil, hook: CodingHook(tool: tool, folder: scratch, settings: scratch.appending(path: tool.rawValue)))
      }
      if arguments.contains("--hooks") { for hook in hooks { _ = try? hook.add() } }
      let model = SettingsModel(
        store: store, keys: { APIKeyStore(service: "\(suite).\($0.rawValue)") }, loginItem: NoLoginItem(),
        hookOffers: { hooks }, guides: guides, catalog: catalog, checkModel: { _, _ in .works(.after) },
        listModels: { _, _ in (1...40).map { ModelInfo(value: "maker/sample-\($0)", label: "Sample \($0)") } },
        speech: arguments.contains("--setup") ? Self.madeUpSpeech() : nil,
        isAtHome: !arguments.contains("--wrong-folder"))
      if arguments.contains("--fetching") { model.speech?.start() }
      // `--add Mistral` opens the form there, and `--added Mistral` adds a made-up model from it.
      for flag in ["--add", "--added"] {
        guard let choice = SosiaApp.value(after: flag, in: arguments) else { continue }
        model.openAddForm()
        model.addForm?.choice = choice
        model.addForm?.loadList()
        guard flag == "--added" else { continue }
        model.addForm?.model = "maker/sample-1"
        model.addForm?.checkAndAdd()
      }
      if let colour = SosiaApp.value(after: "--colour", in: arguments).flatMap(OrbColour.init) {
        model.orbColour = colour
      }
      // `--widget weather` opens what that kind sends.
      if let kind = SosiaApp.value(after: "--widget", in: arguments).flatMap(WidgetKind.init(rawValue:)) {
        model.place = .widgets
        model.switchWidget(kind, on: true)
      }
      if let tab = SosiaApp.value(after: "--debug-settings", in: arguments).flatMap(SettingsPlace.init) {
        model.place = tab
        // `--ring "Pace"` puts the ring of "show me" round a row, and `--ring-group` round a group (plan 95).
        let row = SosiaApp.value(after: "--ring", in: arguments).map(SettingSpot.row)
        if let spot = row ?? SosiaApp.value(after: "--ring-group", in: arguments).map(SettingSpot.group) {
          model.point(at: tab, spot)
        }
      }
      let window = SettingsWindow.window(SettingsView(model: model, art: overlay.orbArt))
      if let height = SosiaApp.value(after: "--height", in: arguments).flatMap(Double.init) {
        window.setContentSize(CGSize(width: window.frame.width, height: height))
      }
      self.window = window
      NSApp.activate()
      window.makeKeyAndOrderFront(nil)
      window.makeFirstResponder(nil)
      print("window \(window.windowNumber)")
      fflush(stdout)
    }

    /// Nothing is downloaded: it stops a third of the way.
    private static func madeUpSpeech() -> SpeechSetup {
      let piece = URL(string: "https://example.com/model").map { url in
        SpeechSetup.Piece(file: .init(url: url, bytes: 764_920_555, sha256: "made-up"), isVoice: false) { _ in }
      }
      return SpeechSetup(
        missing: { [piece].compactMap { $0 } },
        fetch: { _, _, progress in
          progress(251_000_000)
          try await Task.sleep(for: .seconds(600))
        }, parts: FileManager.default.temporaryDirectory.appending(path: "sosia-debug-parts"))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  }
#endif
