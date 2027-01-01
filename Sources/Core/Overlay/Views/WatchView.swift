import SwiftUI
import WidgetFacts

/// The note on a video (plan 119, docs/design/watching.html, A): the newest claim with an answer large, and the others a line
/// each. A click on one opens it. When the video is over, every claim with its answer.
struct WatchView: View {
  let watch: WidgetCard.Watch
  let model: WidgetModel
  let act: (WidgetCard.Button.Action) -> Void
  let refit: () -> Void
  @Environment(\.widgetInks) private var inks

  private typealias Look = Tokens.Watch

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(watch.topic).font(.system(size: 12, weight: .semibold)).foregroundStyle(inks.faint.color)
        .padding(.trailing, Tokens.Widget.closeSize).accessibilityAddTraits(.isHeader)
      if watch.isOver { summary } else { now }
      if !watch.status.isEmpty {
        Text(watch.status).font(.system(size: 11.5)).foregroundStyle(inks.faint.color).padding(.top, 12)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var now: some View {
    if let claim = watch.claims.last(where: { $0.id == watch.front }) ?? watch.claims.last {
      Text("“\(claim.words)”").font(Look.face(16)).lineSpacing(2).foregroundStyle(inks.soft.color).padding(.top, 12)
      Text(claim.verdict?.words ?? "Checking").font(Look.face(33, .bold)).tracking(-0.8)
        .foregroundStyle(Look.colour(claim.verdict, inks.isDark).color)
        .padding(.top, 8)
      answer(claim, 16.5).padding(.top, 5)
      let older = watch.claims.filter { $0.id != claim.id }
      if !older.isEmpty {
        line.padding(.top, 14)
        VStack(alignment: .leading, spacing: 6) {
          let hidden = older.count - Look.older
          if hidden > 0 {
            Text("\(hidden) before these").font(.system(size: 12)).foregroundStyle(inks.faint.color)
          }
          ForEach(older.suffix(Look.older)) { row($0) }
        }
        .padding(.top, 10)
      }
    } else {
      Text("I’ll check what they say as it goes.").font(Look.face(16.5)).lineSpacing(2)
        .foregroundStyle(inks.soft.color).padding(.top, 10)
    }
  }

  @ViewBuilder private var summary: some View {
    if watch.claims.isEmpty {
      Text("Nothing they said needed checking.").font(Look.face(16.5)).foregroundStyle(inks.soft.color).padding(
        .top, 10)
    } else {
      Text(watch.tally).font(Look.face(21, .bold)).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 8)
      line.padding(.top, 12)
      ScrollView {
        VStack(alignment: .leading, spacing: 13) {
          ForEach(watch.claims) { claim in
            VStack(alignment: .leading, spacing: 3) {
              row(claim, isWhole: true)
              answer(claim, 13.5).padding(.leading, Look.mark)
            }
          }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollIndicators(.automatic)
      .frame(maxHeight: Look.most)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var line: some View { Rectangle().fill(inks.hairline.color).frame(height: 1) }

  /// Why, and who says so. Both lines keep their room from the first, so the note doesn't jump as an answer comes.
  @ViewBuilder private func answer(_ claim: WidgetCard.Claim, _ size: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(claim.verdict == nil ? "Looking it up" : claim.reason).font(Look.face(size)).lineSpacing(2)
        .foregroundStyle(claim.verdict == nil ? inks.soft.color : inks.ink.color)
      if let source = claim.source {
        Button {
          act(.source(source.page))
        } label: {
          Text(source.words).font(.system(size: 12)).underline().foregroundStyle(inks.faint.color)
            .multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens in your browser")
      }
    }
  }

  @ViewBuilder private func row(_ claim: WidgetCard.Claim, isWhole: Bool = false) -> some View {
    let isOpen = model.opened == claim.id
    let words = HStack(alignment: .firstTextBaseline, spacing: 0) {
      Text(claim.verdict?.mark ?? "…").fontWeight(.heavy)
        .foregroundStyle(Look.colour(claim.verdict, inks.isDark).color)
        .frame(width: Look.mark, alignment: .leading)
      Text(claim.words).foregroundStyle(inks.soft.color).lineLimit(isWhole || isOpen ? nil : 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .font(.system(size: 13, weight: isWhole ? .semibold : .regular))
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(claim.words). \(claim.verdict?.words ?? "Checking")")
    if isWhole {
      words
    } else {
      VStack(alignment: .leading, spacing: 4) {
        Button {
          model.opened = isOpen ? nil : claim.id
          refit()
        } label: {
          words
        }
        .buttonStyle(.plain)
        if isOpen { answer(claim, 13.5).padding(.leading, Look.mark).padding(.bottom, 4) }
      }
    }
  }
}
