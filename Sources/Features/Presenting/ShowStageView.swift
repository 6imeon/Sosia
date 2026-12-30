import Overlay
import SwiftUI

/// What the room sees at a line, big; the scene's words beside it; and every scene along the foot (plan 111).
struct ShowStageView: View {
  @Bindable var model: ShowModel
  let show: Show
  let look: WindowLook

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .top, spacing: 28) {
        VStack(alignment: .leading, spacing: 11) {
          picture
          under
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        ScrollView { words.padding(.trailing, 22).padding(.bottom, 12) }
          .scrollIndicators(.automatic).frame(width: 390)
      }
      .padding(.top, 22).padding(.leading, 22).frame(maxHeight: .infinity, alignment: .top)
      ShowStrip(model: model, show: show, look: look).padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 16)
    }
  }

  // MARK: The picture

  @ViewBuilder private var picture: some View {
    let line = model.chosen
    let image = line.flatMap { model.key(model.scene, model.at($0, model.scene)) }.flatMap { model.pictures[$0] }
    Group {
      if let image {
        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
          .overlay {
            if let light = line.flatMap({ model.light($0, model.scene) }) { ShowLit(light: light) }
          }
      } else {
        look.card.aspectRatio(16 / 9, contentMode: .fit).overlay {
          VStack(spacing: 12) {
            Text("What the room sees comes here").font(.system(size: 17, weight: .semibold))
            if !show.stage.places.isEmpty {
              Text("Checking the steps takes a picture at each line.").foregroundStyle(look.ink2)
              Button("Check the steps") { model.start(.check) }.buttonStyle(ShowKey(look: look, isMain: true))
            }
          }
        }
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(look.line))
    .accessibilityLabel("What the room sees at this line")
  }

  private var under: some View {
    HStack(alignment: .firstTextBaseline, spacing: 16) {
      if let line = model.chosen { does(line) }
      Spacer(minLength: 0)
      Button("Rehearse from here") { model.start(.rehearsal, from: model.scene) }.buttonStyle(ShowWord(look: look))
    }
  }

  /// What is done as the line begins, before it the scene's own way in.
  private func does(_ line: ShowModel.Line) -> some View {
    let scene = show.scenes.indices.contains(model.scene) ? show.scenes[model.scene] : nil
    let isFirst = line.part != .extra && line.row.now == 0
    let steps =
      line.part == .brief
      ? scene?.beats.flatMap { $0.steps ?? [] } ?? [] : line.beat.steps ?? []
    let all = (isFirst ? scene?.start ?? [] : []) + steps
    return VStack(alignment: .leading, spacing: 4) {
      ForEach(Array(all.enumerated()), id: \.offset) { _, step in label("cursorarrow", step.words) }
      if let on = line.beat.light?.on { label("light.max", "Lights “\(on)”") }
    }
    .font(.system(size: 12.5)).foregroundStyle(look.ink2)
  }

  private func label(_ symbol: String, _ words: String) -> some View {
    Label {
      Text(words).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: symbol).font(.system(size: 11)).frame(width: 16)
    }
  }

  // MARK: The words

  @ViewBuilder private var words: some View {
    let index = model.scene
    if show.scenes.indices.contains(index) {
      let scene = show.scenes[index]
      let lines = model.lines(index)
      let advice = ShowAdvice.of(show).filter { $0.scene == index }
      VStack(alignment: .leading, spacing: 0) {
        Text(scene.title).font(.system(size: 21, weight: .bold)).fixedSize(horizontal: false, vertical: true)
        HStack {
          Text("How much it matters").font(.system(size: 13)).foregroundStyle(look.ink2)
          Spacer(minLength: 8)
          ShowChoice(
            look: look, choices: [(.brief, "Brief"), (.normal, "Normal"), (.key, "Key")], chosen: scene.counts,
            label: "How much it matters", strong: Show.Weight.key
          ) { model.setWeight($0, index) }
          .help("Brief: a sentence or two. Key: said in full, with an example")
        }
        .padding(.top, 10).padding(.bottom, 8)
        if let trouble = model.troubles[index] {
          Label(trouble, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(
            look.warning
          ).fixedSize(horizontal: false, vertical: true).padding(.vertical, 6)
        }
        ForEach(advice.filter { $0.line == nil }, id: \.words) { hint($0.words) }
        ForEach(Array(lines.enumerated()), id: \.offset) { number, line in
          ShowLineView(
            model: model, line: line, scene: index, number: number, isRecorded: show.isRecorded,
            isLast: index == show.scenes.count - 1 && number == lines.count - 1,
            hint: advice.first { $0.line == number }?.words, look: look)
        }
        if index == show.scenes.count - 1, !show.isRecorded { closing }
      }
    }
  }

  private func hint(_ words: String) -> some View {
    Text(words).font(.system(size: 12.5)).foregroundStyle(look.warning).fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, 4)
  }

  /// Said once the questions are over.
  private var closing: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text("After their questions, it ends with").font(.system(size: 12.5)).foregroundStyle(look.ink2)
      TextField(
        "",
        text: Binding(
          get: { model.show?.close ?? "" },
          set: { words in
            model.change { $0.close = words.isEmpty ? nil : String(words.prefix(Show.sayLimit)) }
          }),
        prompt: Text("The one point, and what you want from them").foregroundStyle(look.ink2), axis: .vertical
      )
      .textFieldStyle(.plain).font(.system(size: 14)).lineSpacing(3).accessibilityLabel("Its closing words")
    }
    .padding(.top, 14).overlay(alignment: .top) { look.line.frame(height: 1) }.padding(.top, 12)
  }
}

/// A line of the script: chosen, it is big and can be typed in.
private struct ShowLineView: View {
  @Bindable var model: ShowModel
  let line: ShowModel.Line
  let scene: Int
  let number: Int
  let isRecorded: Bool
  /// The very last of the script.
  let isLast: Bool
  let hint: String?
  let look: WindowLook
  @FocusState private var isTyping: Bool

  private var isChosen: Bool { model.line == number && model.scene == scene }
  private var isLeftOut: Bool { isRecorded && line.beat.asks == true }

  var body: some View {
    let size: CGFloat = isChosen ? 18.5 : 14
    VStack(alignment: .leading, spacing: 8) {
      Group {
        if line.row.isChange {
          changed.fixedSize(horizontal: false, vertical: true)
        } else if isChosen {
          TextField(
            "What is said",
            text: Binding(get: { line.beat.say }, set: { model.setSay($0, line, scene) }), axis: .vertical
          )
          .textFieldStyle(.plain).focused($isTyping)
        } else {
          Text(line.beat.say).foregroundStyle(look.ink2).strikethrough(isLeftOut)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .font(.system(size: size)).lineSpacing(isChosen ? 4 : 3).frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
      .onTapGesture {
        model.choose(scene, number)
        isTyping = true
      }
      if line.part == .brief, model.show?.scenes[safe: scene]?.counts == .normal {
        note("Said in place of all that when time is short", look.ink2)
      }
      if let does { note(does, look.done) }
      if let hint { note(hint, look.warning) }
      if let left { note(left, look.ink2) }
      if line.row.isChange {
        HStack(spacing: 16) {
          Button("Keep") { model.keep(line, scene) }
          Button("Undo") { model.undo(line, scene) }
        }.buttonStyle(ShowWord(look: look))
      } else if isChosen {
        tools
      }
    }
    .padding(.vertical, isChosen ? 13 : 10)
    .accessibilityElement(children: .contain)
  }

  private var tools: some View {
    HStack(spacing: 15) {
      Button("Hear it") { model.hear(line.beat.say) }
      if line.beat.fixed != true { Button("Shorter") { model.shorten(line, scene) }.disabled(model.isWriting) }
      if line.part != .brief {
        Button(line.beat.fixed == true ? "Let it be changed" : "Never change it") {
          model.setFixed(line.beat.fixed != true, line, scene)
        }
        .help("Whether \(model.name()) may write this line in other words")
        if line.part == .extra || model.show?.scenes[safe: scene]?.beats.count ?? 0 > 1 {
          Button("Leave out") { model.leaveOut(line, scene) }.help("With what is done as it begins")
        }
      }
    }
    .buttonStyle(ShowWord(look: look))
  }

  /// What a recording leaves unsaid of it.
  private var left: String? {
    guard isRecorded else { return line.beat.asks == true ? "It waits here for what they say" : nil }
    if isLeftOut { return "Left out of the recording: it asks people who aren't there" }
    return isLast && Show.withoutQuestion(line.beat.say) != nil ? "The recording ends before the question" : nil
  }

  /// The same words, with something else done or lit.
  private var does: String? {
    guard case .changed(let was) = line.row.kind, was.say == line.beat.say else { return nil }
    let now = line.beat
    return [
      was.steps == now.steps
        ? nil
        : (now.steps ?? []).isEmpty
          ? "Does nothing now" : "Now: " + (now.steps ?? []).map(\.words).joined(separator: ", "),
      was.light == now.light ? nil : now.light?.on.map { "Lights “\($0)”" } ?? "Lights something else",
      was.slide == now.slide ? nil : now.slide.map { "Slide \($0)" } ?? "No slide",
    ].compactMap { $0 }.joined(separator: ". ")
  }

  private func note(_ words: String, _ tone: Color) -> some View {
    Text(words).font(.system(size: 12.5)).foregroundStyle(tone).fixedSize(horizontal: false, vertical: true)
  }

  private var changed: Text {
    var old = AttributedString()
    var new = AttributedString()
    switch line.row.kind {
    case .same: new = AttributedString(line.beat.say)
    case .added: new = AttributedString(line.beat.say)
    case .removed: old = AttributedString(line.beat.say)
    case .changed(let was):
      old = AttributedString(was.say == line.beat.say ? "" : was.say)
      new = AttributedString(line.beat.say)
    }
    old.strikethroughStyle = .single
    old.foregroundColor = look.ink2
    new.foregroundColor = look.done
    if !old.characters.isEmpty, !new.characters.isEmpty { old += AttributedString("  ") }
    return Text(old + new)
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// The rest of a picture is dimmed, as in front of the room.
struct ShowLit: View {
  /// From 0 to 1.
  let light: CGRect

  var body: some View {
    GeometryReader { room in
      let size = room.size
      let hole = CGRect(
        x: light.minX * size.width, y: light.minY * size.height, width: light.width * size.width,
        height: light.height * size.height
      ).insetBy(dx: -5, dy: -5)
      Path {
        $0.addRect(CGRect(origin: .zero, size: size))
        $0.addRoundedRect(in: hole, cornerSize: CGSize(width: 7, height: 7), style: .continuous)
      }
      .fill(.black.opacity(0.5), style: FillStyle(eoFill: true))
    }
    .allowsHitTesting(false)
  }
}

/// Every scene, as wide as it is long, with a picture for each line. Drag one to another place.
struct ShowStrip: View {
  @Bindable var model: ShowModel
  let show: Show
  let look: WindowLook

  private static let gap: CGFloat = 12
  /// The narrowest a scene gets; with many, the strip scrolls.
  private static let least: CGFloat = 96

  var body: some View {
    GeometryReader { room in
      let widths = Self.widths(show.scenes.indices.map { show.seconds(ofScene: $0) }, in: room.size.width)
      ScrollViewReader { reader in
        ScrollView(.horizontal) {
          HStack(spacing: Self.gap) {
            ForEach(Array(show.scenes.enumerated()), id: \.offset) { index, scene in
              self.scene(scene, index).frame(width: widths[index]).id(index)
            }
          }
        }
        .scrollIndicators(.never)
        .onChange(of: model.scene) { withAnimation { reader.scrollTo(model.scene) } }
      }
    }
    .frame(height: 92)
  }

  static func widths(_ seconds: [Double], in room: CGFloat) -> [CGFloat] {
    let free = room - gap * CGFloat(max(seconds.count - 1, 0))
    let whole = max(seconds.reduce(0, +), 1)
    let wanted = seconds.map { max(least, free * CGFloat($0 / whole)) }
    let over = wanted.reduce(0, +) - free
    guard over > 0 else { return wanted }
    // The wide ones give what the narrow ones need.
    let spare = wanted.map { $0 - least }.reduce(0, +)
    let share = spare > 0 ? min(1, over / spare) : 0
    return wanted.map { $0 - ($0 - least) * share }
  }

  private func scene(_ scene: Show.Scene, _ index: Int) -> some View {
    let isOn = model.scene == index
    let lines = model.lines(index)
    return VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 6) {
        if model.troubles[index] != nil {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(look.warning)
        } else if scene.counts == .key {
          Image(systemName: "star.fill").foregroundStyle(look.accent).accessibilityLabel("Key")
        }
        Text(scene.title).fontWeight(.semibold).foregroundStyle(isOn ? look.ink : look.ink2)
        Text(Show.time(show.seconds(ofScene: index))).foregroundStyle(look.ink2).monospacedDigit().layoutPriority(1)
      }
      .font(.system(size: 12.5)).lineLimit(1)
      HStack(spacing: 3) {
        ForEach(Array(lines.enumerated()), id: \.offset) { number, line in
          Button {
            model.choose(index, number)
          } label: {
            ShowThumb(
              image: model.key(index, model.at(line, index)).flatMap { model.pictures[$0] },
              light: model.light(line, index), look: look
            )
            .opacity(isOn && model.line == number ? 1 : 0.55)
            .overlay(alignment: .bottom) { if isOn, model.line == number { look.fill.frame(height: 3) } }
          }
          .buttonStyle(.plain).accessibilityLabel(line.beat.say)
        }
      }
      .frame(height: 66).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
    .contentShape(Rectangle())
    .draggable("scene \(index)") {
      Text(scene.title).font(.system(size: 13, weight: .semibold)).padding(10).background(look.card)
    }
    .dropDestination(for: String.self) { words, _ in
      guard let from = words.first.flatMap({ $0.hasPrefix("scene ") ? Int($0.dropFirst(6)) : nil }) else {
        return false
      }
      model.move(scene: from, to: index)
      return true
    }
    .contextMenu {
      Button("Rehearse From Here") { model.start(.rehearsal, from: index) }
      Button("Move Earlier") { model.move(scene: index, to: index - 1) }.disabled(index == 0)
      Button("Move Later") { model.move(scene: index, to: index + 1) }.disabled(index == show.scenes.count - 1)
      Divider()
      Button("Remove", role: .destructive) { model.remove(scene: index) }.disabled(show.scenes.count < 2)
    }
  }
}

/// A picture close round what is lit, so that no two look alike.
private struct ShowThumb: View {
  let image: NSImage?
  let light: CGRect?
  let look: WindowLook

  var body: some View {
    GeometryReader { room in
      if let image {
        let shape = image.size.height / max(image.size.width, 1)
        // Wide enough to fill it, and never smaller than can be made out.
        let width = max(room.size.width, room.size.height / max(shape, 0.1), 210)
        let height = width * shape
        let middle = light.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0, y: 0)
        Image(nsImage: image).resizable().interpolation(.high).frame(width: width, height: height)
          .offset(
            x: -min(max(middle.x * width - room.size.width / 2, 0), width - room.size.width),
            y: -min(max(middle.y * height - room.size.height / 2, 0), height - room.size.height))
      } else {
        look.card
      }
    }
    .clipped()
  }
}
