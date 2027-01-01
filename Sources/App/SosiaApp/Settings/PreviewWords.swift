import Foundation
import Safety
import Speaker
import WidgetFacts

/// What the preview says about the settings (plan 46): one line, and a quieter one under it. VoiceOver reads these in
/// place of the picture.
struct PreviewWords: Equatable {
  var title: String
  var detail: String

  init(_ title: String, _ detail: String = "") { (self.title, self.detail) = (title, detail) }

  init(_ model: SettingsModel) {
    switch model.place {
    case .voice: self = Self.voice(model)
    case .look:
      self.init("This is how Sosia looks on your screen.", "The light round the edge shows it is awake.")
    case .widgets:
      self = Self.widget(
        model.shownWidget,
        isOn: model.shownWidget == .news ? !model.news.inUse.isEmpty : model.widgets.isOn(model.shownWidget))
    case .approvals: self = Self.approval(model.shownKind, model.approvals[model.shownKind])
    case .working: self = Self.working(model.pace, quiet: model.quietSleep, remember: model.remember)
    case .model: self = Self.brain(model)
    case .guides: self = Self.guides(model.guideList.count)
    case .mac: self = Self.mac(model)
    }
  }

  private static func voice(_ model: SettingsModel) -> PreviewWords {
    let said = "“\(VoiceSample.words(name: model.savedName))”"
    let sample = model.sample
    switch sample.problem {
    case .stoodIn(let choice):
      let tense = sample.playing == nil ? "was" : "is"
      return PreviewWords(said, "\(choice.title) isn't ready on this Mac, so that \(tense) Apple's voice.")
    case .failed(let choice): return PreviewWords(said, "\(choice.title) couldn't be played.")
    case .busy: return PreviewWords(said, "Sosia is speaking. Press play when it has finished.")
    case nil: break
    }
    if let playing = sample.playing { return PreviewWords(said, playing.title) }
    return PreviewWords(
      said,
      model.replies == .spoken
        ? "\(model.voice.title). Press play to hear it." : "Shown on the island, not spoken.")
  }

  static func widget(_ kind: WidgetKind, isOn: Bool) -> PreviewWords {
    let title = "\(kind.title): \(isOn ? "on" : "off")"
    guard let sent = kind.disclosure?.sent else {
      return PreviewWords(
        title, isOn ? kind.told.map { "\($0)." } ?? "Nothing extra leaves this Mac." : "Sosia answers in words instead."
      )
    }
    guard isOn else { return PreviewWords(title, "Nothing is sent until you turn it on.") }
    return PreviewWords(title, "Sent: \(sent.prefix(1).lowercased() + sent.dropFirst()).")
  }

  static func approval(_ kind: ApprovalKind, _ level: ApprovalLevel) -> PreviewWords {
    switch level {
    case .alwaysAsk: PreviewWords("It waits for you, every time.", "Return or a click goes ahead. Your voice can't.")
    case .whenRisky:
      PreviewWords(
        "You said “\(ApprovalExample(kind).said)”, so it goes ahead.",
        kind == .otherAI
          ? "A button that says Allow still waits, and so does anything on the list."
          : "If you hadn't asked for it, it would wait.")
    case .justDoIt:
      PreviewWords("It goes ahead without asking.", "The steps listed under “These always ask” still wait.")
    }
  }

  static func working(_ pace: Pace, quiet: QuietSleep, remember: RememberAfterSleep) -> PreviewWords {
    let title =
      switch pace {
      case .steady: "Steady. Easy to follow."
      case .quick: "Quick. The pointer takes half the time."
      case .fastest: "Fastest. The pointer jumps from place to place."
      }
    let sleeps =
      quiet == .never
      ? "Stays awake until you stop it"
      : "Sleeps \(quiet.name.prefix(1).lowercased() + quiet.name.dropFirst()) of quiet"
    let remembers =
      remember == .off
      ? "starts fresh at each wake" : "remembers for \(remember.name.replacing(" ", with: "\u{a0}")) after it sleeps"
    return PreviewWords(title, "\(sleeps), and \(remembers).")
  }

  private static func brain(_ model: SettingsModel) -> PreviewWords {
    let title: String
    if model.efforts.isEmpty {
      title = "This model has no effort setting."
    } else {
      switch model.effort {
      case "low": title = "Low effort. The quickest to answer."
      case "medium": title = "Medium effort. It thinks a little longer."
      case "high": title = "High effort. Expect a pause before it speaks."
      default: title = "\(model.effort.capitalized) effort. Expect a long pause before it speaks."
      }
    }
    let row = model.rows.first { $0.id == model.connection }
    guard row?.isReady != false else { return PreviewWords("No model yet.", row?.detail ?? "") }
    // A plan's row says how it is reached; a key's name does.
    let reached = model.chosen.payment == .plan ? row?.detail ?? model.chosen.name : model.chosen.name
    let fast = model.chosen.hasFastMode && model.fast && model.fastNote == nil
    return PreviewWords(title, "\(reached)\(fast ? ", in fast mode" : "")")
  }

  static func guides(_ count: Int) -> PreviewWords {
    guard count > 0 else {
      return PreviewWords("No guides yet.", "When Sosia researches an app, it keeps what it learnt here.")
    }
    let formatter = NumberFormatter()
    formatter.numberStyle = .spellOut
    formatter.locale = Locale(identifier: "en_GB")
    let number = formatter.string(from: count as NSNumber) ?? "\(count)"
    return PreviewWords(
      "Sosia has learnt \(number) app\(count == 1 ? "" : "s").",
      "It reads its guide when you ask for help with the app.")
  }

  private static func mac(_ model: SettingsModel) -> PreviewWords {
    let stop = "Press Esc twice to stop it at once."
    if model.welcome {
      return PreviewWords(
        "Welcome. \(model.wakeHint)",
        "\(stop) First, get it ready and press Start to allow what it needs. Sosia is in beta, so expect some bugs.")
    }
    let missing = model.missingPermissions.map(\.title)
    guard !missing.isEmpty else { return PreviewWords(model.wakeHint, stop) }
    let names = missing.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
    return PreviewWords(model.wakeHint, "\(names) \(missing.count == 1 ? "isn't" : "aren't") allowed.")
  }
}

/// A step of each kind, and the words that would ask for it, for the preview.
struct ApprovalExample: Equatable {
  let step: String
  let button: String
  /// What the owner says to ask for it: it holds one of the kind's request words.
  let said: String

  init(_ kind: ApprovalKind) {
    (step, button, said) =
      switch kind {
      case .messages: ("Send “Lunch on Friday?” to Sam", "Send", "send it to Sam")
      case .posting: ("Submit the form in Safari", "Submit", "submit it")
      case .deleting: ("Move 3 files to the Bin", "Delete", "delete those files")
      case .agreeing: ("Accept the calendar invitation", "Accept", "accept it")
      case .closing: ("Quit Photoshop", "Quit", "quit Photoshop")
      case .terminal: ("Run “git pull” in Terminal", "Run", "run git pull")
      case .otherAI: ("Let Claude Code edit 2 files", "Yes", "allow it")
      }
  }
}
