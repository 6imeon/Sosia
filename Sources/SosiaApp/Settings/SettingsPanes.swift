import CoreGraphics
import Overlay
import Safety
import Speaker
import SwiftUI

/// The settings of the tab on show (plan 46).
struct SettingsPane: View {
  @Bindable var model: SettingsModel
  let art: OrbArt
  let look: WindowLook

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      switch model.place {
      case .voice: VoicePane(model: model, look: look)
      case .look: LookPane(model: model, art: art, look: look)
      case .approvals: ApprovalsPane(model: model, look: look)
      case .working: WorkingPane(model: model, look: look)
      case .claude: ClaudePane(model: model, look: look)
      case .guides: GuidesPane(model: model, look: look)
      case .mac: MacPane(model: model, look: look)
      }
    }
  }
}

private struct VoicePane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(look, note: "A new voice starts when Sosia next opens.") {
      ForEach(VoiceChoice.allCases, id: \.self) { VoiceRow(model: model, voice: $0, look: look) }
    }
    SettingsGroup(
      look,
      note:
        "With this on, Sosia answers only what has its name in it, a stop, or the answer to its question, and wakes "
        + "from sleep when it hears its name. The microphone stays on while it sleeps, so the "
        + "orange dot stays in the menu bar. What is heard without the name is dropped on this Mac and never kept. "
        + "You can also say “only answer when I say your name”."
    ) {
      SettingsRow(
        "Name", look, detail: model.nameProblem ?? "You can also say “I'll call you …”.",
        isProblem: model.nameProblem != nil
      ) {
        TextField("Name", text: $model.nameField).modifier(SettingsFieldStyle(look: look, width: 170))
      }
      SettingsSwitch("Answer only to its name", look, isOn: $model.byName)
      if model.nameUnheard {
        SettingsRow(
          "The microphone isn't allowed", look, detail: "So Sosia can't hear its name.", isProblem: true
        ) {
          Button("Show") { model.place = .mac }
        }
      }
    }
    SettingsGroup(
      look, note: "Replies change at the next wake. Say “stop talking” or “talk to me again” to switch at once."
    ) {
      SettingsRow("Replies", look, detail: "On screen, Sosia shows its answers and doesn't speak.") {
        SettingsPicker(
          "Replies", selection: $model.replies, segmented: true, choices: ReplyMode.allCases.map { ($0, $0.name) })
      }
      SettingsSwitch(
        "Show what is said", look, detail: "In a box under the island. You can also ask for it.",
        isOn: Binding(get: { model.transcript }, set: { model.setTranscript($0) }))
    }
  }
}

/// One voice: a click chooses it, and its play button plays it without choosing it.
private struct VoiceRow: View {
  let model: SettingsModel
  let voice: VoiceChoice
  let look: WindowLook

  var body: some View {
    let chosen = model.voice == voice
    let playing = model.sample.playing == voice
    HStack(spacing: 14) {
      Button {
        model.voice = voice
      } label: {
        HStack(spacing: 14) {
          Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 18))
            .symbolRenderingMode(.palette)
            .foregroundStyle(chosen ? look.onFill : look.ink2.opacity(0.6), look.fill)
          VStack(alignment: .leading, spacing: 2) {
            Text(voice.title).font(.system(size: 13, weight: .medium))
            Text(voice.detail).font(.system(size: 12)).foregroundStyle(look.ink2)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(chosen ? .isSelected : [])
      Button {
        model.sample.toggle(voice, name: model.savedName)
      } label: {
        Image(systemName: playing ? "stop.fill" : "play.fill")
          .font(.system(size: 11))
          .foregroundStyle(playing ? look.onFill : look.ink)
          .frame(width: 30, height: 30)
          .background(Circle().fill(playing ? look.fill : look.chosen))
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .help(playing ? "Stop" : "Hear \(voice.title)")
      .accessibilityLabel(playing ? "Stop \(voice.title)" : "Hear \(voice.title)")
    }
    .padding(.horizontal, 15)
    .padding(.vertical, 9)
  }
}

private struct LookPane: View {
  @Bindable var model: SettingsModel
  let art: OrbArt
  let look: WindowLook

  var body: some View {
    SettingsGroup(look, note: "The orb, the light round the screen and Sosia's pointer all take this colour.") {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
        ForEach(OrbColour.allCases, id: \.self) { colour in
          ColourButton(colour: colour, chosen: model.orbColour == colour, art: art, look: look) {
            model.orbColour = colour
          }
        }
      }
      .padding(12)
    }
  }
}

private struct ColourButton: View {
  let colour: OrbColour
  let chosen: Bool
  let art: OrbArt
  let look: WindowLook
  let choose: () -> Void
  // `@State` spelt out: in the macOS 27 SDK it is a macro whose plugin ships only with Xcode, and Sosia must
  // build with the Command Line Tools alone.
  private var _hovering = State(initialValue: false)
  private var hovering: Bool {
    get { _hovering.wrappedValue }
    nonmutating set { _hovering.wrappedValue = newValue }
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    Button(action: choose) {
      VStack(spacing: 9) {
        StillOrb(art, colour: colour, size: 60)
        Text(colour.name).font(.system(size: 13, weight: chosen ? .semibold : .medium))
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 14)
      .background(shape.fill(chosen ? look.chosen : hovering ? look.hover : .clear))
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityLabel(colour.name)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

private struct ApprovalsPane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look,
      note: "Ask when risky goes ahead when you asked for that kind of step in what you just said. It can't tell a "
        + "new recipient, a group chat or an attachment."
    ) {
      ForEach(ApprovalKind.allCases, id: \.self) { kind in
        SettingsRow(kind.title, look) {
          SettingsPicker(
            kind.title, selection: $model.approvals[kind], choices: kind.levels.map { ($0, $0.title) })
        }
        .background(model.shownKind == kind ? look.hover : .clear)
        .contentShape(Rectangle())
        .onTapGesture { model.shownKind = kind }
      }
    }
    VStack(alignment: .leading, spacing: 9) {
      SettingsHeading("These always ask")
      Wrap {
        ForEach(Approvals.alwaysAsk, id: \.self) { step in
          Text(step)
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(look.hover))
        }
      }
      SettingsNote("You approve with Return or a click, never by voice.", look)
    }
  }
}

private struct WorkingPane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look,
      note: "Both apply from the next wake. While Sosia works, say “go faster” or “slow down”, “use this screen only” "
        + "or “use both screens”, and it lasts until Sosia sleeps."
    ) {
      SettingsRow("Pace", look, detail: "How fast Sosia moves and types") {
        SettingsPicker("Pace", selection: $model.pace, segmented: true, choices: Pace.allCases.map { ($0, $0.name) })
      }
      SettingsRow("Screens it may use", look) {
        SettingsPicker(
          "Screens it may use",
          selection: Binding(
            get: { model.screenFence?.id ?? 0 },
            set: { id in model.screenFence = model.screenChoices.first { $0.id == id } }),
          choices: [(CGDirectDisplayID(0), "All screens")] + model.screenChoices.map { ($0.id, "\($0.name) only") })
      }
    }
    SettingsGroup(
      look,
      note: "Never keeps the microphone on until you press the shortcut or Stop, and uses more power. What you say "
        + "stays on this Mac. Background tasks keep going while Sosia sleeps."
    ) {
      SettingsRow("Sleep when quiet", look) {
        SettingsPicker(
          "Sleep when quiet", selection: $model.quietSleep, choices: QuietSleep.allCases.map { ($0, $0.name) })
      }
    }
    SettingsGroup(
      look,
      note: "Wake Sosia within this time and it carries on where you left off. What it was doing itself stops when it "
        + "sleeps; say “carry on” to pick it up. Off starts a new conversation at every wake."
    ) {
      SettingsRow("Remember after sleep", look) {
        SettingsPicker(
          "Remember after sleep", selection: $model.remember,
          choices: RememberAfterSleep.allCases.map { ($0, $0.name) })
      }
    }
  }
}

private struct ClaudePane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(look, note: "Changes apply from the next wake.") {
      SettingsRow("Connection", look) {
        SettingsPicker(
          "Connection", selection: $model.brain,
          choices: [(.claudeCode, "Claude Code, on your Max plan"), (.claudeAPI, "Claude API, with a key")])
      }
      SettingsRow("Model", look, detail: model.modelsNote) {
        SettingsPicker("Model", selection: $model.model, choices: model.models.map { ($0.id, $0.label) })
      }
      if model.efforts.isEmpty {
        SettingsRow("Effort", look, detail: "This model has no effort setting.") {}
      } else {
        SettingsRow("Effort", look, detail: "Higher thinks for longer before it answers") {
          SettingsPicker(
            "Effort", selection: $model.effort, segmented: true, choices: model.efforts.map { ($0, $0.capitalized) })
        }
      }
    }
    SettingsGroup(look, title: "Claude API") {
      if model.hasKey {
        SettingsRow("API key", look, detail: "Saved in your Keychain") {
          Button("Remove", role: .destructive) { model.removeKey() }
        }
      } else {
        SettingsRow("API key", look, detail: "Kept in your Keychain") {
          HStack(spacing: 8) {
            SecureField("API key", text: $model.keyField)
              .modifier(SettingsFieldStyle(look: look, width: 180))
              .onSubmit { model.saveKey() }
            Button("Save") { model.saveKey() }.disabled(model.keyField.isEmpty)
          }
        }
      }
      SettingsSwitch(
        "Fast mode", look,
        detail: model.fastNote ?? "Quicker replies at twice the price, on models that have it",
        isOn: $model.fast)
    }
    if let state = model.hookState {
      SettingsGroup(
        look, title: "Claude Code",
        note: "Sosia's hook only passes Claude Code's notices to Sosia, on this Mac. It never touches your login."
      ) {
        SettingsRow("Notices", look, detail: Self.words(state)) {
          HStack(spacing: 8) {
            if state != .added { Button("Add") { model.addHook() } }
            if state != .absent { Button("Remove", role: .destructive) { model.removeHook() } }
          }
        }
      }
    }
  }

  private static func words(_ state: ClaudeHook.State) -> String {
    switch state {
    case .added: "Sosia's hook tells background tasks when Claude Code waits or is done."
    case .partial: "Sosia's hook is only partly in Claude Code's settings."
    case .absent: "Without Sosia's hook, background tasks watch Claude Code on screen."
    }
  }
}

private struct GuidesPane: View {
  let model: SettingsModel
  let look: WindowLook

  var body: some View {
    let note =
      "Written from web pages, and read as information only: a guide can't change what Sosia asks first. Deleted, "
      + "it is written again when next needed."
    if model.guideList.isEmpty {
      SettingsGroup(look, note: note) {
        SettingsRow("None yet", look, detail: "Ask Sosia for help with an app it doesn't know well.") {}
      }
    } else {
      SettingsGroup(look, note: note) {
        ForEach(model.guideList, id: \.key) { guide in
          SettingsRow(guide.app, look, detail: GuideWords.date(guide.saved)) {
            HStack(spacing: 8) {
              Button("Show in Finder") { model.showGuide(guide.key) }
              Button("Delete", role: .destructive) { model.deleteGuide(guide.key) }
            }
          }
        }
      }
    }
  }
}

private struct MacPane: View {
  let model: SettingsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look, title: "Permissions",
      note: "Screen Recording and Input Monitoring show a change after Sosia restarts."
    ) {
      ForEach(model.permissions, id: \.kind) { row in
        SettingsRow(row.kind.title, look, detail: row.kind.reason) { state(row.kind, row.state) }
      }
    }
    SettingsGroup(look, title: "Shortcuts") {
      ForEach(model.shortcutRows, id: \.action) { row in
        SettingsRow(row.action, look, detail: row.problem, isProblem: true) {
          if row.problem == nil { KeyCaps(caps: row.caps, look: look) }
        }
      }
    }
    SettingsGroup(look) {
      SettingsSwitch(
        "Start when you log in", look,
        isOn: Binding(get: { model.startAtLogin }, set: { model.setStartAtLogin($0) }))
      if model.loginState == .needsApproval {
        SettingsRow("Allow Sosia in Login Items to finish", look) {
          Button("Open") { model.openLoginItems() }
        }
      }
    }
  }

  @ViewBuilder private func state(_ kind: PermissionKind, _ state: PermissionState) -> some View {
    switch state {
    case .granted:
      Label {
        Text("Allowed").foregroundStyle(look.ink2)
      } icon: {
        Image(systemName: "checkmark").foregroundStyle(look.done)
      }
      .font(.system(size: 12.5))
    case .notDetermined:
      // System Settings doesn't list Sosia until it has asked.
      Text("Asked when first needed").font(.system(size: 12.5)).foregroundStyle(look.ink2)
    case .denied, .notGranted:
      HStack(spacing: 10) {
        Text("Not allowed").font(.system(size: 12.5, weight: .medium)).foregroundStyle(look.warning)
        Button("Open") {
          Task {
            await Permissions.allow(kind)
            model.refresh()
          }
        }
      }
    }
  }
}
