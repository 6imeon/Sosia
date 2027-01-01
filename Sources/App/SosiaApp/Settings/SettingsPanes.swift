import Brain
import CoreGraphics
import Overlay
import Safety
import Speaker
import SwiftUI
import UniformTypeIdentifiers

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
      case .widgets: WidgetsPane(model: model, look: look)
      case .approvals: ApprovalsPane(model: model, look: look)
      case .working: WorkingPane(model: model, look: look)
      case .model: ModelPane(model: model, look: look)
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
    SettingsGroup(look, note: "A new voice speaks from Sosia’s next reply. You can also say “change your voice”.") {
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
    if let voice = model.ownVoice { OwnVoiceGroup(voice: voice, look: look, sample: model.sample) }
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
          ChoiceMark(chosen: chosen, look: look)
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
      .disabled(model.ownVoice?.isReading == true)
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
    SettingsGroup(
      look, title: "Without clicking",
      note:
        "Quicker than working an app's windows, and all off until you turn them on. Shortcuts and scripts ask every "
        + "time, whatever Approvals says, as Sosia can't see all that is in them; a script is shown to you whole. A new "
        + "reminder or event you asked for is added at once. A day's events, the names of files found, and what a "
        + "Shortcut or a script gives back go to your model."
    ) {
      SettingsSwitch("Reminders and calendar", look, isOn: $model.doors.planner)
      SettingsSwitch("Find files", look, isOn: $model.doors.files)
      SettingsSwitch("Scripts Sosia writes", look, isOn: $model.doors.scripts)
      SettingsSwitch(
        "Your Shortcuts", look, detail: model.doors.useShortcuts ? "Only the ones you add here" : nil,
        isOn: $model.doors.useShortcuts)
      if model.doors.useShortcuts {
        ForEach(model.doors.shortcuts) { item in
          SettingsRow(item.name, look) { Button("Remove") { model.disallow(item) } }
        }
        if !model.otherShortcuts.isEmpty {
          SettingsRow(model.doors.shortcuts.isEmpty ? "None added" : "Another Shortcut", look) {
            Menu("Add…") {
              ForEach(model.otherShortcuts) { item in Button(item.name) { model.allow(item) } }
            }
            .fixedSize()
          }
        }
      }
    }
    SettingsGroup(look) {
      SettingsRow("Connectors", look, detail: ConnectorsModel.summary(model.doors.connectors)) {
        Button("Open…") { model.showConnectors(nil) }
      }
    }
    SettingsGroup(
      look, title: "Apps Sosia never looks at",
      note:
        "Sosia doesn't read them, leaves them out of every picture of the screen and does nothing in them, from now "
        + "on. Password managers are always left out."
    ) {
      ForEach(model.hiddenApps) { app in
        SettingsRow(app.name, look) { Button("Remove") { model.showAgain(app) } }
      }
      SettingsRow(model.hiddenApps.isEmpty ? "None added" : "Another app", look) {
        Button("Add…") { chooseApps() }
      }
    }
  }

  private func chooseApps() {
    let panel = NSOpenPanel()
    panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.prompt = "Never look at"
    guard panel.runModal() == .OK else { return }
    model.hideApps(at: panel.urls)
  }
}

/// Every way to reach a model, one row each (plan 47). The one in use opens to its model, effort and usage.
private struct ModelPane: View {
  @Bindable var model: SettingsModel
  let look: WindowLook

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(model.rows) { row in
        ConnectionCard(model: model, row: row, look: look)
      }
      if let form = model.addForm {
        AddModelCard(form: form, look: look) { model.closeAddForm() }
      } else {
        Button("Add another model") { model.openAddForm() }.padding(.vertical, 2)
      }
      SettingsNote("Changes apply from the next wake.", look)
    }
    if !model.hookRows.isEmpty {
      SettingsGroup(
        look, title: "When Sosia works in a coding app",
        note:
          "Sosia's hook only passes the app's notices to Sosia, on this Mac. In Codex it also checks each message for "
          + "ones Sosia typed; yours go nowhere. It never touches your login."
      ) {
        ForEach(model.hookRows) { row in
          SettingsRow("\(row.tool.name) notices", look, detail: row.status) {
            HStack(spacing: 8) {
              if row.state != .added { Button("Add") { model.addHook(row.tool) } }
              if row.state != .absent { Button("Remove", role: .destructive) { model.removeHook(row.tool) } }
            }
          }
        }
        SettingsSwitch(
          "Tell me when Claude Code needs me", look,
          detail: model.canHearWaits
            ? "A card, when one of your own sessions has waited 20 seconds and isn't in front."
            : "Add Claude Code's notices first.",
          isOn: Binding(get: { model.agentWaits && model.canHearWaits }, set: { model.setAgentWaits($0) })
        ).disabled(!model.canHearWaits)
        SettingsRow(
          "Projects folder", look,
          detail: "\(ProjectFolder.shown(model.projects)). New projects go here, and Sosia finds yours here by name."
        ) {
          Button("Choose…") { chooseProjects() }
        }
        SettingsRow(
          "Jobs at once", look,
          detail: "How many projects your coding agents may work on at the same time. Each job uses its agent's plan."
        ) {
          SettingsPicker(
            "Jobs at once", selection: Binding(get: { model.jobsAtOnce }, set: { model.setJobsAtOnce($0) }),
            choices: JobsAtOnce.choices.map { ($0, "\($0)") })
        }
      }
    }
  }

  private func chooseProjects() {
    let panel = NSOpenPanel()
    panel.directoryURL = model.projects
    (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
    panel.prompt = "Choose"
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    model.setProjects(folder)
  }
}

/// Installs a plan's program, or signs in to it, at a click (plan 124).
struct PlanButtons: View {
  let model: SettingsModel
  let row: ConnectionRow
  var isMain = false

  var body: some View {
    HStack(spacing: 8) {
      if model.installing == row.id || model.signingIn == row.id {
        ProgressView().controlSize(.small).accessibilityHidden(true)
        Button("Cancel") { model.cancelPlanWork() }
      } else {
        if model.hasFailed(row), let page = row.page { PageButton("Its page", page: page) }
        switch row.need {
        case .install(let isUpdate):
          let title = isUpdate ? "Update" : "Install"
          go(title) { model.install(row.id) }
        case .signIn: go("Sign in") { model.signIn(to: row.id) }
        case .key, nil: EmptyView()
        }
      }
    }
  }

  @ViewBuilder private func go(_ title: String, _ act: @escaping () -> Void) -> some View {
    let button = Button(title, action: act).disabled(model.isSeeingToAPlan)
      .accessibilityLabel("\(title), \(row.name)")
    if isMain { button.buttonStyle(.borderedProminent) } else { button }
  }
}

private struct ConnectionCard: View {
  @Bindable var model: SettingsModel
  let row: ConnectionRow
  let look: WindowLook
  /// Where a row's words start, after the mark.
  private static let indent: CGFloat = 36

  var body: some View {
    let chosen = model.connection == row.id
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    VStack(spacing: 0) {
      head(chosen: chosen)
      if model.addingKey == row.id { keyField }
      if chosen, row.isReady { details }
      if row.isAdded, chosen || !row.isReady { removal }
      if row.showsNote, let note = row.note {
        line {
          SettingsRow(note.title, look, detail: note.text) { PageButton(note.button, page: note.page) }
        }
      }
    }
    .background(shape.fill(look.card))
    .clipShape(shape)
    .overlay(shape.strokeBorder(chosen ? look.fill : look.line, lineWidth: chosen ? 2 : 1))
  }

  private func head(chosen: Bool) -> some View {
    HStack(spacing: 14) {
      if row.isReady {
        Button {
          model.connection = row.id
        } label: {
          words(chosen: chosen).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
      } else {
        words(chosen: chosen).accessibilityElement(children: .combine)
      }
      switch row.need {
      case .key where model.addingKey == row.id: Button("Cancel") { model.typeKey(for: nil) }
      case .key: Button("Add key") { model.typeKey(for: row.id) }.accessibilityLabel("Add key, \(row.name)")
      case .signIn, .install: PlanButtons(model: model, row: row)
      case nil: EmptyView()
      }
    }
    .padding(.horizontal, 15)
    .padding(.vertical, 11)
  }

  private func words(chosen: Bool) -> some View {
    HStack(spacing: 14) {
      // One in use that stopped being ready still shows as chosen: Sosia would try it at the next wake.
      ChoiceMark(chosen: chosen, look: look).opacity(row.isReady || chosen ? 1 : 0).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(row.name).font(.system(size: 13.5, weight: .semibold))
        Text(model.detail(of: row))
          .font(.system(size: 12))
          .foregroundStyle(chosen && !row.isReady ? look.warning : look.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
  }

  private var keyField: some View {
    line {
      SettingsRow("API key", look, detail: "Kept in your Keychain") {
        HStack(spacing: 8) {
          SecureField("API key", text: $model.keyField)
            .modifier(SettingsFieldStyle(look: look, width: 180))
            .onSubmit { model.saveKey() }
          Button("Save") { model.saveKey() }.disabled(model.keyField.isEmpty)
        }
      }
    }
  }

  @ViewBuilder private var details: some View {
    line {
      if row.isAdded {
        AddedModelRow(model: model, look: look)
      } else {
        SettingsRow("Model", look, detail: model.modelsNote) {
          SettingsPicker("Model", selection: $model.model, choices: model.models.map { ($0.id, $0.label) })
        }
      }
    }
    line {
      if model.efforts.isEmpty {
        SettingsRow("Effort", look, detail: "This model has no effort setting.") {}
      } else {
        SettingsRow("Effort", look, detail: "Higher thinks for longer before it answers") {
          SettingsPicker(
            "Effort", selection: $model.effort, segmented: true, choices: model.efforts.map { ($0, $0.capitalized) })
        }
      }
    }
    ForEach(model.usage, id: \.minutes) { window in
      line { UsageRow(window: window, look: look) }
    }
    if model.chosen.hasFastMode {
      line {
        SettingsSwitch(
          "Fast mode", look, detail: model.fastNote ?? "Quicker replies at twice the price, on models that have it",
          isOn: $model.fast)
      }
    }
    if model.chosen.payment == .key {
      line {
        SettingsRow("API key", look, detail: "Saved in your Keychain") {
          if !row.isAdded {
            Button("Remove", role: .destructive) { model.removeKey() }
          } else if model.addingKey == row.id {
            Button("Cancel") { model.typeKey(for: nil) }
          } else {
            Button("Replace") { model.typeKey(for: row.id) }
          }
        }
      }
    }
  }

  private var removal: some View {
    line {
      SettingsRow("Remove", look, detail: "Takes \(row.name) out of Sosia, and its key if it has one") {
        Button("Remove", role: .destructive) { model.removeAdded(row.id) }.accessibilityLabel("Remove \(row.name)")
      }
    }
  }

  private func line(@ViewBuilder _ content: () -> some View) -> some View {
    VStack(spacing: 0) {
      Hairline(look: look)
      content().padding(.leading, Self.indent)
    }
  }
}

/// How much of a plan's limit is used, with a bar.
private struct UsageRow: View {
  let window: UsageWindow
  let look: WindowLook

  var body: some View {
    let words = UsageWords(window)
    VStack(alignment: .leading, spacing: 2) {
      Text(words.title).font(.system(size: 13, weight: .medium))
      if let detail = words.detail { Text(detail).font(.system(size: 12)).foregroundStyle(look.ink2) }
      GeometryReader { space in
        ZStack(alignment: .leading) {
          Capsule().fill(look.chosen)
          Capsule().fill(look.fill).frame(width: space.size.width * min(max(window.used, 0), 1))
        }
      }
      .frame(height: 6)
      .padding(.top, 5)
      .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 15)
    .padding(.vertical, 10)
    .accessibilityElement(children: .combine)
  }
}

private struct GuidesPane: View {
  let model: SettingsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look, title: "Notebook",
      note:
        "What you ask Sosia to remember, in one file on this Mac that you can read, change or delete. While it is on, "
        + "it goes to your model with each conversation. Sosia asks before it keeps a line, and before any step on "
        + "something you said never to touch. Off, none of it is used."
    ) {
      SettingsSwitch(
        "Remember what I ask you to", look,
        isOn: Binding(get: { model.notebookOn }, set: { model.setNotebook($0) }))
      ForEach(model.notebookLines) { line in
        SettingsRow(line.text, look, detail: detail(line)) {
          Button("Delete", role: .destructive) { model.forget(line) }
        }
      }
      if !model.notebookLines.isEmpty || model.notebookUnreadable {
        SettingsRow(
          "The file", look,
          detail: model.notebookUnreadable ? "It can't be read, so nothing new in it is held to." : nil, isProblem: true
        ) {
          HStack(spacing: 8) {
            Button("Show in Finder") { model.showNotebook() }
            Button("Delete all", role: .destructive) { model.forgetEverything() }
          }
        }
      }
    }
    routines
    orders
    diary
    guides
  }

  private var routines: some View {
    SettingsGroup(
      look, title: "Routines",
      note:
        "Jobs you asked Sosia to keep: “save that as month-end receipts”. Done again, a routine goes much faster, as your "
        + "model needn't work it out. Every step that would ask still asks. Their names go to your model with each "
        + "request. If one's file is changed outside Sosia, each of its steps asks."
    ) {
      SettingsSwitch(
        "Use routines", look, isOn: Binding(get: { model.routinesOn }, set: { model.setRoutines($0) }))
      ForEach(model.routineList) { routine in
        SettingsRow(
          routine.name, look,
          detail: "\(routine.steps.count) step\(routine.steps.count == 1 ? "" : "s")"
            + (routine.isAsKept ? "" : " · Its file was changed, so each step asks")
        ) {
          Button("Delete", role: .destructive) { model.delete(routine) }
        }
      }
      if !model.routineList.isEmpty {
        SettingsRow("The files", look) { Button("Show in Finder") { model.showRoutines() } }
      }
    }
  }

  private var orders: some View {
    SettingsGroup(
      look, title: "Standing orders",
      note:
        "“When the export finishes, tell me.” “Every weekday at nine, tell me to stretch.” “Tell me "
        + "if Bob messages me on WhatsApp.” Sosia tells you on a card, asleep or awake, and does nothing else. They are kept in a "
        + "file on this Mac. Your model is told too, when you next talk to it. For messages, Sosia looks at the notifications that "
        + "come up and at the app you named, only for that name; the app must be open."
    ) {
      SettingsSwitch(
        "Use standing orders", look, isOn: Binding(get: { model.ordersOn }, set: { model.setOrders($0) }))
      ForEach(model.orderList) { order in
        SettingsRow(order.say, look, detail: order.when.prefix(1).uppercased() + order.when.dropFirst()) {
          HStack(spacing: 8) {
            Button(order.isPaused ? "Carry on" : "Pause") { model.pause(order) }
            Button("Delete", role: .destructive) { model.delete(order) }
          }
        }
      }
    }
  }

  private var diary: some View {
    SettingsGroup(
      look, title: "What Sosia did",
      note:
        "One line for each job, in a file on this Mac: when, what was done in a few words of your model's, in which apps "
        + "and what the check found. The model is told to leave out people's names and what you wrote. It sees the file "
        + "only when you ask what Sosia did. Off, Sosia knows only what it did since it was opened."
    ) {
      SettingsSwitch(
        "Keep a diary of jobs", look, isOn: Binding(get: { model.diaryOn }, set: { model.setDiary($0) }))
      if model.diaryWritten {
        SettingsRow("The file", look) {
          HStack(spacing: 8) {
            Button("Show in Finder") { model.showDiary() }
            Button("Delete all", role: .destructive) { model.deleteDiary() }
          }
        }
      }
    }
  }

  private func detail(_ line: Notebook.Line) -> String? {
    let parts = [
      line.kind == .never ? line.watch.map { "Asks before anything named \($0)" } ?? "Told to the model only" : nil,
      line.fromScreen ? "From the screen" : nil, line.kept,
    ].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  @ViewBuilder private var guides: some View {
    let note =
      "Written from web pages, and read as information only: a guide can't change what Sosia asks first. Deleted, "
      + "it is written again when next needed."
    if model.guideList.isEmpty {
      SettingsGroup(look, title: "App guides", note: note) {
        SettingsRow("None yet", look, detail: "Ask Sosia for help with an app it doesn't know well.") {}
      }
    } else {
      SettingsGroup(look, title: "App guides", note: note) {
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
    if let speech = model.speech, model.needsSetup || model.welcome {
      SetupGroup(model: model, speech: speech, look: look)
    }
    SettingsGroup(
      look, title: "Permissions",
      note: "Screen Recording shows a change after Sosia restarts."
    ) {
      if model.canAllowAll {
        SettingsRow(
          "Allow everything in one go", look, detail: "Sosia takes you through it, with one restart at the end."
        ) {
          Button("Start", action: model.allowAll).buttonStyle(.borderedProminent)
        }
      }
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
    SettingsGroup(look) {
      SettingsSwitch(
        "Hints in the first days", look, detail: "A hello, then a line now and then for a week. Nothing is sent.",
        isOn: Binding(get: { model.hints }, set: { model.setHints($0) }))
    }
    SettingsGroup(look) {
      SettingsSwitch(
        "Show Sosia in recordings", look,
        detail: "Also in screenshots, and when you share your screen: its cards and what they say.",
        isOn: Binding(get: { model.inRecordings }, set: { model.setInRecordings($0) }))
    }
    SettingsGroup(look) {
      SettingsRow(
        "Sosia is in beta", look,
        detail: "\(Self.version)It isn't finished. Expect bugs, and things that don't work yet."
      ) {
        if let page = URL(string: "https://github.com/6imeon/Sosia/issues") {
          PageButton("Report a problem", page: page)
        }
      }
    }
  }

  private static var version: String {
    (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).map { "Version \($0). " } ?? ""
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
      Text("Not asked yet").font(.system(size: 12.5)).foregroundStyle(look.ink2)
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
