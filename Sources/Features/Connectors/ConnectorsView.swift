import Overlay
import SwiftUI

/// The connectors' window (plan 85, docs/design/connectors.html, idea C): one service at a time, in words the owner could
/// say, and the logos along the bottom.
struct ConnectorsView: View {
  @Bindable var model: ConnectorsModel
  let colour: () -> OrbColour
  @Environment(\.colorScheme) private var scheme

  static let least = CGSize(width: 790, height: 540)
  static let ideal = CGSize(width: 900, height: 640)

  var body: some View {
    let look = WindowLook(colour(), dark: scheme == .dark)
    VStack(spacing: 0) {
      GeometryReader { room in
        ScrollView {
          ConnectorPage(model: model, look: look)
            .frame(maxWidth: 780, alignment: .leading)
            .padding(.horizontal, 60)
            .padding(.top, 46)
            .padding(.bottom, 26)
            .frame(maxWidth: .infinity, minHeight: room.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
      }
      // A new page starts at its top.
      .id(model.page)
      Hairline(look: look)
      Dock(model: model, look: look)
    }
    .background {
      LinearGradient(
        colors: [light.opacity(0.17), light.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.62)
      )
      .background(look.window)
      .animation(.easeOut(duration: 0.3), value: model.page)
    }
    .foregroundStyle(look.ink)
    .tint(look.fill)
    .ignoresSafeArea()
    .frame(minWidth: Self.least.width, maxWidth: .infinity, minHeight: Self.least.height, maxHeight: .infinity)
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      model.refresh()
    }
  }

  private var light: Color { ServiceArt.colour(model.page.art ?? "") }
}

/// A logo on its plain tile. One the owner added has its first letter.
struct ConnectorLogo: View {
  let model: ConnectorsModel
  let page: ConnectorsModel.Page
  let size: CGFloat
  let look: WindowLook

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
    Group {
      if let art = page.art, let image = ServiceArt.image(art) {
        Image(nsImage: image)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .padding(ServiceArt.fillsTile(art) ? 0 : size * 0.2)
          .frame(width: size, height: size)
          .background(.white)
      } else {
        Group {
          if page == .add {
            Image(systemName: "plus").font(.system(size: size * 0.4, weight: .medium))
          } else if page == .news {
            Image(systemName: "newspaper").font(.system(size: size * 0.42))
          } else {
            Text(model.name(page).prefix(1).uppercased()).font(.system(size: size * 0.46, weight: .semibold))
          }
        }
        .foregroundStyle(look.ink2)
        .frame(width: size, height: size)
        .background(look.chosen)
      }
    }
    .clipShape(shape)
    .overlay(shape.strokeBorder(look.line, lineWidth: 1))
    .accessibilityHidden(true)
  }
}

/// The logos, and the page's one button.
private struct Dock: View {
  @Bindable var model: ConnectorsModel
  let look: WindowLook

  var body: some View {
    HStack(spacing: 14) {
      ScrollView(.horizontal) {
        HStack(spacing: 5) {
          ForEach(model.pages + [.add], id: \.self) { page in
            DockLogo(model: model, page: page, look: look)
          }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
      }
      .scrollIndicators(.never)
      button.controlSize(.extraLarge).padding(.trailing, 24)
    }
    .background(look.card)
  }

  @ViewBuilder private var button: some View {
    switch model.stage(model.page) {
    case .before where model.page == .add:
      Button("Connect") { model.add() }.buttonStyle(.borderedProminent).disabled(!model.canAdd)
    case .before:
      Button("Connect \(model.name(model.page))") { model.connect() }.buttonStyle(.borderedProminent)
    case .signedOut:
      Button("Sign in again") { model.connect() }.buttonStyle(.borderedProminent)
    case .finding, .signingIn: Button("Cancel") { model.cancel() }.keyboardShortcut(.cancelAction)
    case .connected:
      if model.isInUse(model.page) {
        HStack(spacing: 7) {
          Circle().fill(look.done).frame(width: 7, height: 7)
          Text(model.page == .news ? "On" : "Connected").font(.system(size: 13)).foregroundStyle(look.ink2)
        }
      }
    }
  }
}

private struct DockLogo: View {
  @Bindable var model: ConnectorsModel
  let page: ConnectorsModel.Page
  let look: WindowLook

  var body: some View {
    let isShown = model.page == page
    let isOut = model.stage(page) == .signedOut
    Button {
      model.page = page
    } label: {
      ConnectorLogo(model: model, page: page, size: 44, look: look)
        .padding(4)
        .overlay(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(isShown ? look.fill : .clear, lineWidth: 2)
        )
        .overlay(alignment: .bottomTrailing) {
          if isOut || model.isInUse(page) {
            Circle().fill(isOut ? look.warning : look.done)
              .frame(width: 11, height: 11)
              .overlay(Circle().strokeBorder(look.card, lineWidth: 2).padding(-2))
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(model.name(page))
    .accessibilityLabel(
      model.name(page) + (isOut ? ", signed out" : model.isInUse(page) ? ", connected" : "")
    )
    .accessibilityAddTraits(isShown ? .isSelected : [])
  }
}

private struct ConnectorPage: View {
  @Bindable var model: ConnectorsModel
  let look: WindowLook

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      HStack(spacing: 14) {
        ConnectorLogo(model: model, page: model.page, size: 44, look: look)
        VStack(alignment: .leading, spacing: 1) {
          Text(model.name(model.page)).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
          if let line { Text(line).font(.system(size: 13)).foregroundStyle(look.ink2) }
        }
      }
      stage
      if let problem = model.problem {
        Text(problem)
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(look.warning)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var service: Service? { if case .service(let id) = model.page { Service.with(id) } else { nil } }

  private var line: String? {
    switch model.page {
    case .service: service?.line
    case .home: "Lights, speakers, heating and cameras"
    case .news: "The headlines on a card, from the papers you choose"
    case .own: model.connector(model.page).map { $0.web?.host() ?? $0.command }
    case .add: "A service on the web, or a program on this Mac, that speaks the Model Context Protocol"
    }
  }

  @ViewBuilder private var stage: some View {
    switch model.stage(model.page) {
    case .before: if model.page == .add { AddRows(model: model, look: look) } else { words }
    case .finding: HomeFinderRows(model: model, form: model.home, look: look).frame(maxWidth: 560)
    case .signingIn(let code): waiting(code)
    case .signedOut:
      if model.page == .home {
        HomeRows(model: model, form: model.home, look: look).frame(maxWidth: 560)
      } else {
        out
      }
    case .connected:
      VStack(alignment: .leading, spacing: 22) {
        if model.page == .home {
          HomeRows(model: model, form: model.home, look: look)
        } else if model.page == .news {
          NewsRows(form: model.news, look: look)
        } else if let one = model.connector(model.page) {
          ConnectedRows(model: model, one: one, service: service, look: look)
        }
      }
      .frame(maxWidth: 560)
    }
  }

  /// What the owner will be able to say.
  private var words: some View {
    let says =
      service?.says ?? ["Turn the kitchen lights down", "Show me the front door", "Tell me when the washing is done"]
    let may: [(Service.May, String)] =
      service.map { [($0.looks, "No need to ask."), ($0.changes, "Asks you first."), ($0.others, "Always asks.")] }
      ?? [
        (.init(title: "Look and listen", detail: "See what’s on, and show a camera"), "No need to ask."),
        (.init(title: "Everyday things", detail: "Lights, blinds, speakers, heating"), "No need to ask."),
        (.init(title: "Locks, doors and plugs", detail: "Scripts and loud volume too"), "Asks you first."),
      ]
    return VStack(alignment: .leading, spacing: 32) {
      VStack(alignment: .leading, spacing: 13) {
        ForEach(says, id: \.self) { say in
          Text("“\(say)”")
            .font(.system(size: 30, weight: .semibold))
            .tracking(-0.5)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      HStack(alignment: .top, spacing: 26) {
        ForEach(may, id: \.0.title) { one, how in
          VStack(alignment: .leading, spacing: 3) {
            Text(one.title).font(.system(size: 13, weight: .semibold))
            Text("\(one.detail). \(how)").font(.system(size: 12.5)).foregroundStyle(look.ink2)
          }
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .accessibilityElement(children: .combine)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(
          (service?.need ?? "Sosia looks for it on your network, and you sign in on its own page.")
            + " What Sosia reads there goes to your model.")
        if let service {
          Link("\(service.name)’s privacy policy", destination: service.privacy).foregroundStyle(look.accent)
        }
      }
      .font(.system(size: 12.5))
      .foregroundStyle(look.ink2)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func waiting(_ code: String?) -> some View {
    VStack(spacing: 14) {
      Text(code == nil ? "Finish in your browser" : "Type this at \(model.name(model.page))")
        .font(.system(size: 24, weight: .semibold))
      if let code {
        Text(code).font(.system(size: 34, weight: .semibold, design: .monospaced)).tracking(2).textSelection(.enabled)
      }
      Text(
        code == nil
          ? "\(model.name(model.page)) is asking whether to let Sosia in. Sosia never sees your password."
          : "It’s copied already. Sosia carries on when \(model.name(model.page)) says yes."
      )
      .foregroundStyle(look.ink2)
      .multilineTextAlignment(.center)
      .frame(maxWidth: 360)
      ProgressView().controlSize(.small).padding(.top, 4)
      if model.page != .home { Button("Open the page again") { model.openAgain() }.padding(.top, 6) }
      if code == nil {
        Text("Page stuck? A pop-up blocker can stop it coming back here. Turn it off for a moment and try again.")
          .font(.system(size: 12.5))
          .foregroundStyle(look.ink2)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: 360)
          .padding(.top, 10)
      }
    }
    .font(.system(size: 14))
    .frame(maxWidth: .infinity)
    .padding(.vertical, 40)
  }

  private var out: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("\(model.name(model.page)) has signed Sosia out.").font(.system(size: 30, weight: .semibold)).tracking(-0.5)
      Text("That happens after a long time unused, or when you end it there. Sign in again and your choices are kept.")
        .font(.system(size: 14))
        .foregroundStyle(look.ink2)
      Button("Disconnect", role: .destructive) { model.disconnect() }.padding(.top, 6)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// A service that is connected: what it may do.
private struct ConnectedRows: View {
  let model: ConnectorsModel
  let one: Connector
  let service: Service?
  let look: WindowLook

  var body: some View {
    SettingsGroup(look) {
      SettingsRow(
        one.since.map {
          "Connected on \($0.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "en_GB"))))"
        }
          ?? "Connected", look, detail: model.counts[one.id].map { "\($0) \($0 == 1 ? "thing" : "things") it can do" }
      ) {
        Button("Disconnect", role: .destructive) { model.disconnect() }
      }
      SettingsSwitch("Use it", look, isOn: Binding(get: { one.isOn }, set: { model.set(\.isOn, $0) }))
    }
    if let service {
      SettingsGroup(
        look, title: "Without asking first?",
        note: "What Sosia reads there goes to your model. You can also end this in \(service.leave)."
      ) {
        choice(service.looks, \.looksFreely, one.looksFreely)
        choice(service.changes, \.changesFreely, one.changesFreely)
        SettingsRow(service.others.title, look, detail: service.others.detail) {
          Text("Always asks").font(.system(size: 12.5, weight: .medium)).foregroundStyle(look.ink2)
        }
      }
    } else {
      SettingsNote(
        (one.web == nil ? "It runs on this Mac with your own permissions. " : "")
          + "Sosia shows you all it would send and asks, every time. What comes back goes to your model.", look)
    }
  }

  private func choice(_ may: Service.May, _ path: WritableKeyPath<Connector, Bool>, _ isFree: Bool) -> some View {
    SettingsRow(may.title, look, detail: may.detail) {
      SettingsPicker(
        may.title, selection: Binding(get: { isFree }, set: { model.set(path, $0) }), segmented: true,
        choices: [(true, "Just do it"), (false, "Ask me")])
    }
  }
}

/// A connector Sosia knows nothing of: an address, or a program.
private struct AddRows: View {
  @Bindable var model: ConnectorsModel
  let look: WindowLook

  var body: some View {
    SettingsGroup(
      look,
      note: model.newKind == .web
        ? "If it asks who you are, its sign-in page opens in your browser. Add only services you trust: Sosia asks before "
          + "every use, and what comes back goes to your model."
        : "The program runs on this Mac with your own permissions, so add only ones you trust. Sosia asks before every "
          + "use, and what comes back goes to your model."
    ) {
      SettingsRow("Where it is", look) {
        SettingsPicker(
          "Where it is", selection: $model.newKind, segmented: true,
          choices: [(.web, "On the web"), (.program, "On this Mac")])
      }
      SettingsRow("Name", look, detail: "What you will call it") { field("Name", $model.newName) }
      if model.newKind == .web {
        SettingsRow("Address", look, detail: "As its own page gives it") { field("Address", $model.newAddress) }
      } else {
        SettingsRow("Command", look, detail: "What its page says to run. It shows here, so keep keys out of it") {
          field("Command", $model.newCommand)
        }
        SettingsRow("Secret", look, detail: "If it needs one: NAME=value. Kept in your Keychain") {
          SecureField("Secret", text: $model.newSecret).modifier(SettingsFieldStyle(look: look, width: 270))
        }
      }
    }
    .frame(maxWidth: 600)
  }

  private func field(_ title: String, _ text: Binding<String>) -> some View {
    TextField(title, text: text).modifier(SettingsFieldStyle(look: look, width: 270)).onSubmit { model.add() }
  }
}
