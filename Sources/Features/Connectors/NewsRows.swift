import Overlay
import SwiftUI
import WidgetFacts

/// The news in the connectors' window (plan 114, docs/design/news.html): a switch for each paper, all off at first.
struct NewsRows: View {
  @Bindable var form: NewsForm
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look,
      note:
        "Say “what’s in the news?”, “FT markets” or “anything about oil on the BBC?”. Each paper you turn on gets a request "
        + "when you ask, and sees this Mac’s internet address. Sosia keeps no headlines, and your model never gets them. "
        + "A story you open isn’t sent to it either, unless you ask Sosia about that page. A myFT link tells the FT it is you."
    ) {
      ForEach(NewsSource.ready) { source in
        toggle(source)
        if source.id == NewsSource.ft.id, form.setting.isOn(source.id) { mine }
      }
    }
    SettingsGroup(look, title: "Other sites", note: "Any site with a news feed. Look on it for “RSS”.") {
      ForEach(form.setting.own) { feed in
        SettingsRow(feed.name, look, detail: feed.site) {
          HStack(spacing: 10) {
            Button("Remove") { form.remove(feed.id) }
            Toggle(feed.name, isOn: isOn(feed.id)).toggleStyle(.switch).controlSize(.small).labelsHidden()
          }
        }
      }
      SettingsRow(
        "Add a site", look, detail: form.problem ?? "The feed’s address", isProblem: form.problem != nil
      ) {
        field("The feed’s address", $form.address, isReady: form.canAdd) { await form.add() }
      }
    }
  }

  private func isOn(_ id: String) -> Binding<Bool> {
    Binding(get: { form.setting.isOn(id) }, set: { form.set(id, on: $0) })
  }

  private func toggle(_ source: NewsSource) -> some View {
    SettingsSwitch(source.name, look, detail: source.detail, isOn: isOn(source.id))
  }

  /// The topics the owner follows at the FT, if they want them.
  @ViewBuilder private var mine: some View {
    if form.setting.hasMine {
      SettingsRow("Your myFT topics", look, detail: form.mineProblem ?? "The link is in your Keychain") {
        Button("Remove") { form.removeMine() }
      }
      SettingsRow("“FT headlines” shows", look, detail: "Ask for “my topics” or “the front page” at any time") {
        SettingsPicker(
          "FT headlines shows",
          selection: Binding(get: { form.setting.minesFirst }, set: { form.setMinesFirst($0) }), segmented: true,
          choices: [(true, "My topics"), (false, "Front page")])
      }
    } else {
      SettingsRow(
        "Your myFT topics", look,
        detail: form.mineProblem
          ?? "If you like. On FT.com, turn on the RSS feed under Contact preferences and copy its link",
        isProblem: form.mineProblem != nil
      ) {
        field("Your myFT link", $form.mine, isReady: form.canAddMine) { await form.addMine() }
      }
    }
  }

  private func field(
    _ title: String, _ text: Binding<String>, isReady: Bool, add: @escaping () async -> Void
  ) -> some View {
    HStack(spacing: 8) {
      TextField(title, text: text).modifier(SettingsFieldStyle(look: look, width: 200)).onSubmit {
        Task { await add() }
      }
      Button("Add") { Task { await add() } }.disabled(!isReady)
    }
  }
}
