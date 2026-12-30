import AppKit
import Overlay
import SwiftUI

/// Made on first use and kept.
final class ShowWindow {
  let model: ShowModel
  private let colour: () -> OrbColour
  private var window: NSWindow?

  init(model: ShowModel, colour: @escaping () -> OrbColour) { (self.model, self.colour) = (model, colour) }

  func show(_ id: String? = nil) {
    model.open(id)
    let window = self.window ?? Self.make(ShowScriptView(model: model, colour: colour))
    self.window = window
    window.comeForward()
  }

  /// For the turn's note: said aloud, "this one" and "here" are what is open.
  var line: String? { window?.isVisible == true ? model.looked : nil }

  /// Out of the way of what is presented.
  func hide() { window?.orderOut(nil) }

  static func make(_ view: ShowScriptView) -> NSWindow {
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.title = "Presentations"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.contentMinSize = ShowScriptView.least
    window.setContentSize(
      WindowSize.fitting(NSScreen.main?.visibleFrame.size, least: ShowScriptView.least, ideal: ShowScriptView.ideal))
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}

/// The script and what the room sees at each line of it, or the questions they may ask.
struct ShowScriptView: View {
  static let least = CGSize(width: 980, height: 620)
  static let ideal = CGSize(width: 1_280, height: 800)

  @Bindable var model: ShowModel
  let colour: () -> OrbColour
  @Environment(\.colorScheme) private var scheme
  private let asking = State(initialValue: false)

  var body: some View {
    let look = WindowLook(colour(), dark: scheme == .dark, isPlain: true)
    VStack(spacing: 0) {
      if let entry = model.entry {
        bar(entry, look)
        look.line.frame(height: 1)
        if model.page == .questions, !entry.show.isRecorded {
          ShowQuestionsView(model: model, look: look)
        } else {
          ShowStageView(model: model, show: entry.show, look: look)
        }
        look.line.frame(height: 1)
        ShowAskBar(model: model, look: look)
      } else {
        empty(look)
      }
    }
    // A picture's own size says nothing about the window's.
    .frame(
      minWidth: Self.least.width, idealWidth: Self.ideal.width, maxWidth: .infinity, minHeight: Self.least.height,
      idealHeight: Self.ideal.height, maxHeight: .infinity
    )
    .foregroundStyle(look.ink).background(look.window).ignoresSafeArea()
    .confirmationDialog("Delete this presentation?", isPresented: asking.projectedValue) {
      Button("Delete", role: .destructive) { model.delete() }
    } message: {
      Text("It goes to the Bin.")
    }
  }

  private func empty(_ look: WindowLook) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Nothing to present yet").font(.system(size: 26, weight: .bold))
      Text("Say what it is about, who it is for, and where the documents are.").foregroundStyle(look.ink2)
      Text("“Make a demo of our app for the board, from the documents in this folder.”").padding(.top, 10)
      Text("“Present this deck.”")
    }
    .font(.system(size: 15)).padding(60).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  /// What it is, and what can be done with it. The window's own buttons are at its left.
  private func bar(_ entry: ShowBook.Entry, _ look: WindowLook) -> some View {
    let show = entry.show
    return HStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          Text(show.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
          menu(entry, look)
        }
        Text([show.audience.map { "For \($0)" }, Self.limits(show)].compactMap { $0 }.joined(separator: "  ·  "))
          .font(.system(size: 12)).foregroundStyle(look.ink2).lineLimit(1)
          .help(
            "Nothing else can be shown or touched while it is on. " + show.stage.words.formatted(.list(type: .and)))
      }
      .layoutPriority(-1)
      if !show.isRecorded {
        HStack(spacing: 20) {
          tab("Script", .script, look)
          tab("Questions", .questions, look, open: model.openQuestions)
        }
        .padding(.leading, 16)
      }
      Spacer(minLength: 10)
      ShowChoice(
        look: look, choices: [(false, "Live"), (true, "Recording")], chosen: show.isRecorded, label: "Who it is for"
      ) { isRecorded in model.change { $0.recorded = isRecorded ? true : nil } }
      .help("A recording asks nobody anything, and ends with its last words")
      Text(Show.time(show.seconds)).font(.system(size: 13)).monospacedDigit().foregroundStyle(look.ink2).fixedSize()
      if !show.stage.places.isEmpty {
        Button("Check the steps") { model.start(.check) }.buttonStyle(ShowKey(look: look))
          .help("Does every step once, without a word, and takes the pictures")
      }
      Button("Rehearse") { model.start(.rehearsal) }.buttonStyle(ShowKey(look: look))
      if entry.isApproved {
        Button("Present") { model.start(.show) }.buttonStyle(ShowKey(look: look, isMain: true))
      } else {
        Button("Approve") { model.approve() }.buttonStyle(ShowKey(look: look, isMain: true))
      }
    }
    .padding(.leading, 84).padding(.trailing, 16).frame(height: 58)
  }

  static func limits(_ show: Show) -> String {
    // Several are told by their names; the addresses are in the help.
    let places = show.stage.places.count > 1 ? show.stage.places.map(\.label) : show.stage.words
    return "Shows only " + ((show.deck == nil ? [] : ["its slides"]) + places).formatted(.list(type: .and))
  }

  private func tab(_ words: String, _ page: ShowModel.Page, _ look: WindowLook, open: Int = 0) -> some View {
    let isOn = model.page == page
    return Button {
      model.page = page
    } label: {
      HStack(spacing: 5) {
        Text(words).foregroundStyle(isOn ? look.ink : look.ink2)
        if open > 0 { Text("\(open) open").foregroundStyle(look.warning) }
      }
      .font(.system(size: 13, weight: .semibold)).fixedSize().frame(height: 58)
      .overlay(alignment: .bottom) { if isOn { look.fill.frame(height: 2) } }.contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
  }

  private func menu(_ entry: ShowBook.Entry, _ look: WindowLook) -> some View {
    Menu {
      ForEach(model.all, id: \.id) { one in Button(one.show.title) { model.open(one.id) } }
      Divider()
      Button("Show in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([model.book.folder(entry.id).appending(path: "show.json")])
      }
      Button("Delete…") { asking.wrappedValue = true }
    } label: {
      Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(look.ink2)
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Other presentations, and more")
  }
}

/// A key of this window.
struct ShowKey: ButtonStyle {
  let look: WindowLook
  var isMain = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
      .foregroundStyle(isMain ? look.onFill : look.ink).padding(.horizontal, 13).frame(height: 30)
      .background(isMain ? look.fill : look.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .opacity(configuration.isPressed ? 0.7 : 1).contentShape(Rectangle())
  }
}

/// Words that do something, in the orb's colour.
struct ShowWord: ButtonStyle {
  let look: WindowLook

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 12.5, weight: .semibold)).foregroundStyle(look.accent).fixedSize()
      .opacity(configuration.isPressed ? 0.6 : 1).contentShape(Rectangle())
  }
}

/// One of a few, side by side.
struct ShowChoice<Value: Hashable>: View {
  let look: WindowLook
  let choices: [(Value, String)]
  let chosen: Value
  let label: String
  /// Shown in the orb's colour when it is the one.
  var strong: Value?
  let choose: (Value) -> Void

  var body: some View {
    HStack(spacing: 0) {
      ForEach(choices, id: \.0) { value, words in
        let isOn = value == chosen
        let isStrong = isOn && value == strong
        Button {
          choose(value)
        } label: {
          Text(words).font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(isStrong ? look.onFill : isOn ? look.ink : look.ink2)
            .padding(.horizontal, 11).frame(height: 24)
            .background(
              isStrong ? look.fill : isOn ? look.chosen : .clear,
              in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
      }
    }
    .padding(2).background(look.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous)).fixedSize()
    .accessibilityElement(children: .contain).accessibilityLabel(label)
  }
}

/// What Sosia changed, and the box to tell it what to change next.
struct ShowAskBar: View {
  @Bindable var model: ShowModel
  let look: WindowLook
  private let words = State(initialValue: "")

  init(model: ShowModel, look: WindowLook) { (self.model, self.look) = (model, look) }

  var body: some View {
    HStack(spacing: 10) {
      if let changes = model.changes, !model.isWriting {
        Text(model.message ?? changes).font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize()
          .foregroundStyle(model.troubles.isEmpty ? look.ink : look.warning)
        Button("Keep all") { model.keepAll() }.buttonStyle(ShowKey(look: look))
        Button("Undo all") { model.undoAll() }.buttonStyle(ShowKey(look: look))
      } else if let message = model.message, !model.isWriting {
        Text(message).font(.system(size: 13, weight: .semibold)).lineLimit(2)
          .foregroundStyle(model.troubles.isEmpty ? look.ink : look.warning)
      }
      if model.isWriting {
        ProgressView().controlSize(.small)
        Text(
          model.mending.map {
            "\(model.name()) is putting \($0 == 1 ? "a step" : "\($0) steps") right, then checks again…"
          }
            ?? "\(model.name()) is writing…"
        ).font(.system(size: 13)).foregroundStyle(look.ink2)
          .frame(maxWidth: .infinity, alignment: .leading).frame(height: 36)
      } else {
        TextField(
          "",
          text: words.projectedValue,
          prompt: Text(
            "Tell \(model.name()) what to change: “Spend longer on the second part, and keep the third to one line”"
          ).foregroundStyle(look.ink2)
        )
        .textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 13).frame(height: 36)
        .background(look.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityLabel("Tell \(model.name()) what to change").onSubmit { send() }
        Button("Change it") { send() }.buttonStyle(ShowKey(look: look))
          .disabled(words.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
      }
    }
    .padding(.horizontal, 18).padding(.vertical, 12)
  }

  private func send() {
    model.write(words.wrappedValue)
    if model.isWriting { words.wrappedValue = "" }
  }
}
