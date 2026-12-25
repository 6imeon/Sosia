import Overlay
import SwiftUI

/// The owner's Home Assistant in the connectors' window (plans 82 and 85): finding it.
struct HomeFinderRows: View {
  let model: ConnectorsModel
  @Bindable var form: HomeForm
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look,
      note: "Sosia is looking on your network. It can also be reached from outside, if its address begins with https."
    ) {
      ForEach(form.found) { one in
        SettingsRow(one.name, look, detail: one.url.absoluteString) {
          Button("Sign in") { model.joinHome(at: one.url) }
        }
      }
      SettingsRow(
        form.found.isEmpty ? "Its address" : "Another address", look,
        detail: form.problem ?? "Such as homeassistant.local:8123", isProblem: form.problem != nil
      ) {
        HStack(spacing: 8) {
          TextField("Address", text: $form.address).modifier(SettingsFieldStyle(look: look, width: 200))
            .onSubmit { model.joinHome() }
          Button("Sign in") { model.joinHome() }.disabled(!form.canSignIn)
        }
      }
    }
  }
}

/// Signed in: how the line is, what may go without asking, and what Sosia leaves alone.
struct HomeRows: View {
  let model: ConnectorsModel
  let form: HomeForm
  let look: WindowLook

  private var home: HomeSetting { model.choices.home }

  var body: some View {
    SettingsGroup(look) {
      SettingsRow(
        home.account?.url.host() ?? "", look, detail: home.isOn ? form.words.text : "Turned off",
        isProblem: home.isOn && form.words.isProblem
      ) {
        HStack(spacing: 8) {
          if form.status == .elsewhere { Button("Use it here too") { model.allowHomeHere() } }
          Button("Disconnect", role: .destructive) { model.disconnect() }
        }
      }
      SettingsSwitch(
        "Use it", look, isOn: Binding(get: { home.isOn }, set: { isOn in model.editHome { $0.isOn = isOn } }))
    }
    SettingsGroup(
      look, title: "Without asking first",
      note:
        "Lights, blinds, fans, speakers, vacuums, humidifiers and ordinary heating go at once. Locks, doors, plugs, "
        + "scripts and loud volume ask. The names of your devices, and how they are when Sosia looks, go to your model. "
        + "Signed in, Sosia can do all that user can: in Home Assistant, give it a user of its own that isn’t an "
        + "administrator. The key stays in your Keychain."
    ) {
      items(
        "Needn’t ask", "Plugs, scenes, scripts and shutters you let through", home.free,
        form.things.filter(HomeSetting.mayBeFree), \.free)
      items("Left out", "Sosia never looks at these or touches them", home.leftOut, form.things, \.leftOut)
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
                model.editHome { $0[keyPath: list].append(.init(id: thing.id, name: thing.name)) }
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
        Button("Remove") { model.editHome { $0[keyPath: list].removeAll { $0.id == item.id } } }
      }
    }
  }

  private func rooms(_ things: [HomeThing]) -> [String?] {
    things.reduce(into: []) { rooms, thing in if !rooms.contains(thing.room) { rooms.append(thing.room) } }
  }
}
