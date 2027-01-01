import AppKit
import SwiftUI
import WidgetFacts

/// A task's round app icon with its state ring (plan 29, docs/design/task-icons.html design 1): a turning arc while
/// working, a dim ring while waiting on the app, orange with a "?" while it needs the owner, green with a tick when
/// done, a grey dashed ring when stopped, red with "!" when it failed. Reduce Motion stops the turn and the pulse.
struct JobIconView: View {
  let job: JobCard
  let size: CGFloat
  let icon: NSImage?
  let theme: Theme
  let motion: Bool
  let open: Bool
  let action: () -> Void

  private var colour: RGBA { theme.job(job.state) }
  private var outer: CGFloat { Tokens.Job.outer(size) }

  var body: some View {
    Button(action: action) {
      ZStack {
        if open { Circle().fill(theme.ink.opacity(0.16).color).frame(width: outer + 8, height: outer + 8) }
        face
        ring
        badge
      }
      .frame(width: outer, height: outer)
      .opacity(job.state == .stopped ? 0.55 : 1)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help("\(job.title) · \(job.state.words)")
    .accessibilityLabel("\(job.title): \(job.state.words)")
    .accessibilityHint(open ? "Closes its card" : "Opens its card")
  }

  /// The app's icon, round; or its first letter on a tint when the app isn't found.
  @ViewBuilder private var face: some View {
    if let work = job.work, let logo = AgentLogo.image(work.mark, isNight: theme.isNight) {
      // Whole, in its own colours, on its tint.
      Image(nsImage: logo).resizable().interpolation(.high)
        .frame(width: size * 0.64, height: size * 0.64)
        .frame(width: size, height: size)
        .background(Circle().fill(RGBA(theme.isNight ? work.mark.night : work.mark.day).color))
    } else if let icon {
      Image(nsImage: icon)
        .resizable()
        .interpolation(.high)
        .frame(width: size * 1.18, height: size * 1.18)
        .frame(width: size, height: size)
        .clipShape(Circle())
    } else {
      Text(String(job.app.prefix(1)).uppercased())
        .font(.system(size: size * 0.42, weight: .bold))
        .foregroundStyle(theme.onBody.color)
        .frame(width: size, height: size)
        .background(Circle().fill(theme.body.color))
    }
  }

  /// Nothing on an agent's job moves by itself (plan 87).
  private var turns: Bool { motion && job.work == nil }

  @ViewBuilder private var ring: some View {
    let width = Tokens.Job.ringWidth
    let circle = Tokens.Job.outer(size) - width
    switch job.state {
    case .working:
      if turns {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
          arc(circle, width).rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate * 257))
        }
      } else {
        arc(circle, width)
      }
    case .needsYou:
      if turns {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
          let phase = (sin(context.date.timeIntervalSinceReferenceDate * .pi / 0.8) + 1) / 2
          Circle()
            .stroke(colour.color, lineWidth: width)
            .frame(width: circle, height: circle)
            .background(Circle().stroke(colour.opacity(0.3 * phase).color, lineWidth: 4 * phase + width))
        }
      } else {
        Circle().stroke(colour.color, lineWidth: width).frame(width: circle, height: circle)
      }
    case .stopped:
      Circle()
        .stroke(colour.color, style: StrokeStyle(lineWidth: width, dash: [3, 2.5]))
        .frame(width: circle, height: circle)
    case .queued, .waiting, .done, .failed:
      Circle().stroke(colour.color, lineWidth: width).frame(width: circle, height: circle)
    }
  }

  private func arc(_ circle: CGFloat, _ width: CGFloat) -> some View {
    Circle()
      .trim(from: 0, to: 0.3)
      .stroke(colour.color, style: StrokeStyle(lineWidth: width, lineCap: .round))
      .frame(width: circle, height: circle)
  }

  /// The small mark on an icon's ring.
  private enum Badge {
    case question, failed, tick

    init?(_ look: JobLook) {
      switch look {
      case .needsYou: self = .question
      case .failed: self = .failed
      case .done: self = .tick
      case .queued, .working, .waiting, .stopped: return nil
      }
    }
  }

  @ViewBuilder private var badge: some View {
    if let mark = Badge(job.state) {
      ZStack {
        Circle().fill(colour.color)
        Circle().stroke(theme.window.color, lineWidth: 1.5)
        switch mark {
        case .tick:
          Image(systemName: "checkmark").font(.system(size: 7, weight: .heavy)).foregroundStyle(Color.white)
        case .question, .failed:
          Text(mark == .question ? "?" : "!").font(.system(size: 9, weight: .heavy))
            .foregroundStyle(Tokens.Job.onNeedsYou.color)
        }
      }
      .frame(width: Tokens.Job.badge, height: Tokens.Job.badge)
      .offset(x: outer / 2 - 3, y: -outer / 2 + 3)
      .accessibilityHidden(true)
    }
  }
}

/// A task's card under its icon, with a caret (plan 29): the title and a state chip, the latest step or the
/// question, the app, and the buttons for its state.
struct JobCardView: View {
  let job: JobCard
  let theme: Theme
  let glass: AnyView
  /// The card's back is solid (Reduce transparency): its caret is too.
  var isSolid = false
  /// The caret's middle, from the card's left edge: under the icon.
  let caretX: CGFloat
  let close: () -> Void
  let action: (JobAction) -> Void

  var body: some View {
    let padding = Tokens.Job.cardPadding
    VStack(alignment: .leading, spacing: Tokens.Job.cardSpacing) {
      HStack(spacing: 8) {
        Text(job.title)
          .font(Font(JobCardMetrics.titleFont as CTFont))
          .foregroundStyle(theme.ink.color)
          .lineLimit(1)
          .truncationMode(.tail)
        Text(job.state.words)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(chipInk.color)
          .padding(.horizontal, 7)
          .padding(.vertical, 2)
          .background(Capsule().fill(theme.ink.opacity(0.09).color))
          .fixedSize()
        Spacer(minLength: Tokens.Job.close)
      }
      .frame(height: Tokens.Job.titleHeight)
      Text(job.line)
        .font(Font(JobCardMetrics.lineFont as CTFont))
        .foregroundStyle(theme.ink.color)
        .lineLimit(3)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      Text(job.app)
        .font(Font(JobCardMetrics.appFont as CTFont))
        .foregroundStyle(theme.ink3.color)
      ButtonRows(spacing: Tokens.Job.buttonGap, width: JobCardMetrics.textWidth) {
        ForEach(Array(JobCardMetrics.buttons(job).enumerated()), id: \.offset) { index, button in
          cardButton(button.title, primary: job.state == .needsYou && index == 0) { action(button.action) }
        }
      }
      .padding(.top, 4)
    }
    .padding(.horizontal, padding.width)
    .padding(.vertical, padding.height)
    .frame(width: Tokens.Job.cardWidth, alignment: .topLeading)
    .background(alignment: .topLeading) {
      ZStack(alignment: .topLeading) {
        glass
        // The caret: a small square turned, under the icon, its lower half hidden by the card.
        Rectangle()
          .fill(isSolid ? theme.window.color : theme.glass.color)
          .frame(width: Tokens.Job.caret, height: Tokens.Job.caret)
          .rotationEffect(.degrees(45))
          .offset(x: caretX - Tokens.Job.caret / 2, y: -Tokens.Job.caret / 2)
      }
    }
    .overlay(alignment: .topTrailing) {
      Button(action: close) {
        Image(systemName: "xmark")
          .font(.system(size: 10, weight: .bold))
          .foregroundStyle(theme.ink3.color)
          .frame(width: Tokens.Job.close, height: Tokens.Job.close)
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .padding(8)
      .accessibilityLabel("Close")
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("\(job.title), \(job.state.words)")
  }

  private var chipInk: RGBA { job.state == .waiting || job.state == .stopped ? theme.ink2 : theme.job(job.state) }

  private func cardButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(Font(JobCardMetrics.buttonFont as CTFont))
        .foregroundStyle(primary ? Tokens.Job.onNeedsYou.color : theme.ink.color)
        .lineLimit(1)
        .truncationMode(.tail)
        .padding(.horizontal, Tokens.Job.buttonPadding)
        .frame(height: Tokens.Job.buttonHeight)
        .frame(maxWidth: JobCardMetrics.textWidth)
        .background(Capsule().fill(primary ? theme.job(.needsYou).color : theme.ink.opacity(0.09).color))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
  }
}

/// A handed-over job's card, under its icon as the others are (plan 87).
struct WorkCardView: View {
  let job: JobCard
  let face: AgentFace
  let theme: Theme
  let isContrasty: Bool
  let caretX: CGFloat
  let close: () -> Void
  let action: (JobAction) -> Void

  var body: some View {
    let buttons = JobCardMetrics.buttons(job)
    let view = AgentFaceView(
      title: job.title, line: job.line, face: face, asks: job.state == .needsYou, isNight: theme.isNight,
      isContrasty: isContrasty, buttons: buttons.map(\.title), hasMain: buttons.first?.action != .stop
    ) { action(buttons[$0].action) }
    view
      .clipShape(RoundedRectangle(cornerRadius: Tokens.Widget.radius, style: .continuous))
      .background(alignment: .topLeading) {
        Rectangle().fill(view.tint).frame(width: Tokens.Job.caret, height: Tokens.Job.caret)
          .rotationEffect(.degrees(45))
          .offset(x: caretX - Tokens.Job.caret / 2, y: -Tokens.Job.caret / 2)
      }
      .shadow(color: .black.opacity(0.28), radius: 12, y: 8)
      .overlay(alignment: .topTrailing) {
        Button(action: close) {
          Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(white: 0.24))
            .frame(width: Tokens.Widget.closeSize, height: Tokens.Widget.closeSize)
            .background(Circle().fill(.white).shadow(color: .black.opacity(0.22), radius: 2, y: 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .offset(x: Tokens.Agents.closeOver, y: -Tokens.Agents.closeOver)
        .accessibilityLabel("Close")
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("\(job.title), \(job.state.words)")
  }
}

/// Buttons in rows, wrapped at the proposed width, as `JobCardMetrics.buttonRows` counts them.
struct ButtonRows: Layout {
  var spacing: CGFloat
  /// The width to wrap at when none is proposed.
  var width: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? self.width
    let rows = arrange(subviews, in: width)
    let height = rows.map(\.height).reduce(0, +) + CGFloat(max(rows.count - 1, 0)) * spacing
    return CGSize(width: width, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var y = bounds.minY
    for row in arrange(subviews, in: bounds.width) {
      var x = bounds.minX
      for (index, size) in row.items {
        subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
        x += size.width + spacing
      }
      y += row.height + spacing
    }
  }

  private func arrange(_ subviews: Subviews, in width: CGFloat) -> [(items: [(Int, CGSize)], height: CGFloat)] {
    let sizes = subviews.indices.map { index in
      var size = subviews[index].sizeThatFits(.unspecified)
      size.width = min(size.width, width)
      return size
    }
    return ButtonWrap.rows(sizes.map(\.width), in: width, gap: spacing).map { row in
      (row.map { ($0, sizes[$0]) }, row.map { sizes[$0].height }.max() ?? 0)
    }
  }
}
