import AppKit
import Overlay
import Safety
import Speaker
import SwiftUI
import WidgetFacts

/// The settings window, made on first use and kept.
final class SettingsWindow {
  private let store: SettingsStore
  private let shortcut: () -> KeyCombo?
  private let muteFailed: () -> Bool
  private let quietFailed: () -> Set<UInt32>
  private let changed: () -> Void
  private let transcript: (Bool) -> Void
  private let recordings: (Bool) -> Void
  private let colour: (OrbColour) -> Void
  private let cardSize: (CardSize) -> Void
  private let voice: (VoiceChoice) -> Void
  private let approvals: (Approvals) -> Void
  private let hookOffers: () -> [HookOffer]
  private let calling: (Calling) -> Void
  private let conversationChanged: () -> Void
  private let codingChanged: () -> Void
  private let guides: AppGuides?
  private let notebook: () -> NotebookSetting?
  private let diary: () -> JobDiary?
  private let routines: () -> RoutineBook?
  private let orders: () -> OrderBook?
  private let showConnectors: (String?) -> Void
  private let ownVoice: OwnVoice?
  private let catalog: ModelCatalog
  private let art: OrbArt
  private let hidden: ([HiddenApp]) -> Void
  /// Mutes the listener while a voice sample plays (plan 46).
  private let hush: (Bool) -> Void
  private let doors: (Doors) -> Void
  /// False while Sosia itself speaks.
  private let maySample: () -> Bool
  private let allowAll: () -> Void
  private let speech: SpeechSetup?
  private var closing: (any NSObjectProtocol)?
  private var window: NSWindow?
  private var model: SettingsModel?

  init(
    store: SettingsStore, shortcut: @escaping () -> KeyCombo?, muteFailed: @escaping () -> Bool,
    quietFailed: @escaping () -> Set<UInt32> = { [] },
    changed: @escaping () -> Void, transcript: @escaping (Bool) -> Void,
    recordings: @escaping (Bool) -> Void, colour: @escaping (OrbColour) -> Void,
    cardSize: @escaping (CardSize) -> Void,
    voice: @escaping (VoiceChoice) -> Void, approvals: @escaping (Approvals) -> Void,
    hidden: @escaping ([HiddenApp]) -> Void, doors: @escaping (Doors) -> Void = { _ in },
    calling: @escaping (Calling) -> Void = { _ in },
    conversationChanged: @escaping () -> Void = {}, codingChanged: @escaping () -> Void = {},
    hookOffers: @escaping () -> [HookOffer] = { [] },
    guides: AppGuides? = nil, notebook: @escaping () -> NotebookSetting? = { nil },
    diary: @escaping () -> JobDiary? = { nil }, routines: @escaping () -> RoutineBook? = { nil },
    orders: @escaping () -> OrderBook? = { nil }, showConnectors: @escaping (String?) -> Void = { _ in },
    ownVoice: OwnVoice? = nil,
    catalog: ModelCatalog, art: OrbArt,
    hush: @escaping (Bool) -> Void,
    maySample: @escaping () -> Bool, allowAll: @escaping () -> Void = {},
    speech: SpeechSetup? = nil
  ) {
    self.speech = speech
    self.allowAll = allowAll
    self.art = art
    self.hush = hush
    self.maySample = maySample
    self.store = store
    self.catalog = catalog
    self.calling = calling
    self.conversationChanged = conversationChanged
    self.codingChanged = codingChanged
    self.hookOffers = hookOffers
    self.guides = guides
    self.notebook = notebook
    self.diary = diary
    self.routines = routines
    self.orders = orders
    self.showConnectors = showConnectors
    self.ownVoice = ownVoice
    self.shortcut = shortcut
    self.muteFailed = muteFailed
    self.quietFailed = quietFailed
    self.changed = changed
    self.transcript = transcript
    self.recordings = recordings
    self.colour = colour
    self.cardSize = cardSize
    self.voice = voice
    self.approvals = approvals
    self.hidden = hidden
    self.doors = doors
  }

  /// Reads the settings again if the window has been made, so a switch changed elsewhere shows it.
  func refresh() {
    model?.refresh()
  }

  /// Sosia is quitting: what an install or a sign-in started goes with it.
  func willQuit() { model?.cancelPlanWork() }

  /// Sosia wakes, sleeps, speaks or is stopped: a sample playing, or a reading, gives way at once (SPEC §11).
  func stopSample() {
    model?.sample.stop()
    ownVoice?.cancel()
  }

  /// Opens at a kind of widget, with what it sends and the place for its key.
  func show(_ kind: WidgetKind) {
    show()
    model?.place = .widgets
    if model?.askingWidget != kind { model?.switchWidget(kind, on: true) }
  }

  /// Opens at a tab, with a ring round what was asked about (plan 95).
  func show(_ place: SettingsPlace, ring spot: SettingSpot?) {
    show()
    model?.point(at: place, spot)
  }

  /// Opens at the permissions, now that they are all given (plan 79).
  func showPermissions() {
    show()
    model?.place = .mac
  }

  func show() {
    if self.window != nil { model?.hideWelcome() }
    let window = self.window ?? make()
    self.window = window
    model?.refresh()
    window.comeForward()
  }

  private func make() -> NSWindow {
    let model = SettingsModel(
      store: store, shortcut: shortcut, muteFailed: muteFailed, quietFailed: quietFailed, changed: changed,
      transcript: transcript, recordings: recordings,
      colour: colour, cardSize: cardSize, voice: voice, approvals: approvals, hidden: hidden, doors: doors,
      calling: calling,
      conversationChanged: conversationChanged, codingChanged: codingChanged,
      hookOffers: hookOffers,
      guides: guides, notebook: notebook, diary: diary, routines: routines, orders: orders,
      showConnectors: showConnectors, ownVoice: ownVoice, catalog: catalog,
      loadList: { [catalog] id, force in
        Task { await catalog.refresh(id, key: { APIKeyStore.store(for: id).read() }, force: force) }
      }, checkPlans: { [catalog] in Task { await catalog.checkPlans() } },
      sample: VoiceSample(hush: hush, mayPlay: maySample), allowAll: allowAll,
      speech: speech)
    model.askMac = { kind in
      switch kind {
      case .location: Task { await Whereabouts.shared.ask() }
      // Refused, the widget says where to change it when it is asked for.
      case .day: Task { try? await Diary.ask() }
      default: break
      }
    }
    self.model = model
    let window = Self.window(SettingsView(model: model, art: art))
    closing = NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: .main
    ) { [weak model] _ in
      // Safe: the observer was added with `queue: .main`, so this block runs on the main thread.
      MainActor.assumeIsolated { model?.close() }
    }
    return window
  }

  /// A window with no title bar of its own: the preview's colour runs to the top, under the window's buttons.
  static func window(_ view: SettingsView) -> NSWindow {
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.title = "Sosia Settings"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.contentMinSize = SettingsView.least
    window.setContentSize(
      WindowSize.fitting(NSScreen.main?.visibleFrame.size, least: SettingsView.least, ideal: SettingsView.ideal))
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}
