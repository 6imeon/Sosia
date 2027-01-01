import SwiftUI
import WidgetFacts

/// The front of a newspaper (plan 114, docs/design/news.html, B): its name, the big story, then the rest in two columns.
struct PaperView: View {
  let paper: WidgetCard.Paper
  let act: (WidgetCard.Button.Action) -> Void
  @Environment(\.widgetInks) private var inks

  private typealias Look = Tokens.Paper

  var body: some View {
    TimelineView(.everyMinute) { context in
      VStack(alignment: .leading, spacing: 0) {
        mast
        rule.padding(.top, 2.5)
        if let lead = paper.stories.first {
          StoryButton(story: lead, act: act) { isPointed in
            VStack(alignment: .leading, spacing: 8) {
              Text(lead.title).font(Look.face(lead.title.count > 90 ? 23 : 30, .bold)).tracking(-0.5).lineSpacing(-1)
                .underline(isPointed)
              if !lead.line.isEmpty {
                Text(lead.line).font(Look.face(14.5)).lineSpacing(2).foregroundStyle(inks.soft.color)
              }
            }
          }
          .padding(.top, 14)
          .padding(.bottom, 14)
        }
        if paper.stories.count > 1 {
          rule
          columns(context.date).padding(.top, 13)
        }
        Rectangle().fill(inks.hairline.color).frame(height: 1).padding(.top, 13)
      }
    }
  }

  private var mast: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(paper.name).font(Look.face(22, .bold)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      Text((paper.part.map { "\($0), " } ?? "") + day).font(Look.face(12)).foregroundStyle(inks.soft.color)
        .lineLimit(1).fixedSize()
    }
    .padding(.trailing, Tokens.Widget.closeSize + 4)
    .padding(.bottom, 9)
    .overlay(alignment: .bottom) { rule }
  }

  private var day: String {
    let day = Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.wide)
    return paper.day.formatted(paper.part == nil ? day.weekday(.wide) : day)
  }

  private var rule: some View { Rectangle().fill(inks.ink.color).frame(height: 1) }

  /// Down the first column, then the second.
  private func columns(_ now: Date) -> some View {
    let rest = Array(paper.stories.enumerated().dropFirst())
    let half = (rest.count + 1) / 2
    return HStack(alignment: .top, spacing: Look.gutter) {
      column(rest.prefix(half), now)
      column(rest.dropFirst(half), now)
        .overlay(alignment: .leading) {
          Rectangle().fill(inks.hairline.color).frame(width: 1).offset(x: -Look.gutter / 2)
        }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func column(_ stories: ArraySlice<(offset: Int, element: WidgetCard.Story)>, _ now: Date) -> some View {
    VStack(alignment: .leading, spacing: 13) {
      ForEach(stories, id: \.offset) { index, story in
        StoryButton(story: story, act: act) { isPointed in
          VStack(alignment: .leading, spacing: 2) {
            Text(story.title).font(Look.face(15.5, .semibold)).tracking(-0.1).underline(isPointed)
            // Its number, to ask for it by.
            Text("\(index + 1)" + (story.at.map { " · \(NewsReader.ago($0, now: now))" } ?? ""))
              .font(Look.face(12)).monospacedDigit().foregroundStyle(inks.faint.color)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

/// A story, which opens in the browser.
private struct StoryButton<Words: View>: View {
  let story: WidgetCard.Story
  let act: (WidgetCard.Button.Action) -> Void
  @ViewBuilder let words: (_ isPointed: Bool) -> Words
  // `@State` spelt out: see `TranscriptView.quiet`.
  private var _isPointed = State(initialValue: false)

  init(
    story: WidgetCard.Story, act: @escaping (WidgetCard.Button.Action) -> Void,
    @ViewBuilder words: @escaping (Bool) -> Words
  ) { (self.story, self.act, self.words) = (story, act, words) }

  var body: some View {
    Button {
      act(.open(story.page))
    } label: {
      words(_isPointed.wrappedValue)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { _isPointed.wrappedValue = $0 }
    .accessibilityLabel(story.title)
    .accessibilityHint("Opens in your browser")
  }
}
