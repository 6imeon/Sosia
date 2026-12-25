import Overlay
import SwiftUI

/// Settings → Working → Your home (plan 82).
struct HomeGroup: View {
  @Bindable var model: SettingsModel
  @Bindable var form: HomeForm
  let look: WindowLook

  private var home: HomeSetting { model.doors.home }

  var body: some View {
    SettingsGroup(
      look, title: "Your home",
      note:
        "Sosia controls lights, speakers and the rest through your own Home Assistant. Lights, blinds, fans, speakers, "
        + "vacuums, humidifiers and ordinary heating go at once when you ask. Locks, doors, plugs, scripts, loud volume "
        + "and the like ask, whatever Approvals says, unless you let one through here. The names of your devices, and how they are when Sosia looks, go to your model. "
        + "Signed in, Sosia can do all that user can: in Home Assistant, give it a user of its own that isn't an "
        + "administrator. The key stays in your Keychain."
    ) {
      SettingsSwitch("Use my Home Assistant", look, isOn: $model.doors.home.isOn)
      if home.isOn {
        if let account = home.account {
          SettingsRow(
            account.url.host() ?? "Home Assistant", look, detail: form.words.text, isProblem: form.words.isProblem
          ) {
            HStack(spacing: 8) {
              if form.status == .elsewhere { Button("Use it here too") { model.allowHomeHere() } }
              Button("Sign out", role: .destructive) { model.leaveHome() }
            }
          }
          items(
            "Needn’t ask", "Plugs, scenes, scripts and shutters you let through", home.free,
            form.things.filter(HomeSetting.mayBeFree), \.free)
          items("Left out", "Sosia never looks at these or touches them", home.leftOut, form.things, \.leftOut)
        } else {
          signIn
        }
      }
    }
    .onAppear { form.look(for: home) }
    .onDisappear { form.rest() }
    .onChange(of: home) { _, new in form.look(for: new) }
  }

  @ViewBuilder private var signIn: some View {
    ForEach(form.found) { one in
      SettingsRow(one.name, look, detail: one.url.absoluteString) {
        Button("Sign in") { model.joinHome(at: one.url) }.disabled(form.isSigningIn)
      }
    }
    SettingsRow(
      form.isSigningIn ? "Sign in on the page that opened…" : form.found.isEmpty ? "Its address" : "Another address",
      look, detail: form.problem ?? "Such as homeassistant.local:8123", isProblem: form.problem != nil
    ) {
      HStack(spacing: 8) {
        if form.isSigningIn {
          Button("Stop") { form.cancel() }
        } else {
          TextField("Address", text: $form.address).modifier(SettingsFieldStyle(look: look, width: 200))
            .onSubmit { model.joinHome() }
          Button("Sign in") { model.joinHome() }.disabled(!form.canSignIn)
        }
      }
    }
  }

  /// The things in one of the two lists, and a menu by room to add another.
  @ViewBuilder private func items(
    _ title: String, _ detail: String, _ chosen: [HomeSetting.Item], _ all: [HomeThing],
    _ list: WritableKeyPath<HomeSetting, [HomeSetting.Item]>
  ) -> some View {
    let rest = all.filter { thing in !chosen.contains { $0.id == thing.id } }
    SettingsRow(title, look, detail: detail) {
      Menu("Add…") {
        ForEach(rooms(rest), id: \.self) { room in
          Menu(room ?? "No room") {
            ForEach(rest.filter { $0.room == room }) { thing in
              Button("\(thing.name) (\(thing.kind?.word ?? ""))") {
                model.doors.home[keyPath: list].append(.init(id: thing.id, name: thing.name))
              }
            }
          }
        }
      }
      .fixedSize()
      .disabled(rest.isEmpty)
    }
    ForEach(chosen) { item in
      SettingsRow(item.name, look) {
        Button("Remove") { model.doors.home[keyPath: list].removeAll { $0.id == item.id } }
      }
    }
  }

  private func rooms(_ things: [HomeThing]) -> [String?] {
    things.reduce(into: []) { rooms, thing in if !rooms.contains(thing.room) { rooms.append(thing.room) } }
  }
}
