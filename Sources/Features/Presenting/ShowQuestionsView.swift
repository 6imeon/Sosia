import AppKit
import Overlay
import SwiftUI

/// What they may ask, and what Sosia would say (plan 111). Those nobody has answered come first.
struct ShowQuestionsView: View {
  @Bindable var model: ShowModel
  let look: WindowLook
  /// Set when it opens and when one comes or goes: one being answered doesn't jump away from under the owner's hands.
  private let order = State(initialValue: [Int]())

  init(model: ShowModel, look: WindowLook) { (self.model, self.look) = (model, look) }

  var body: some View {
    let questions = model.show?.questions ?? []
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        Text("What they may ask").font(.system(size: 23, weight: .bold))
        Text(about(questions)).font(.system(size: 14)).foregroundStyle(look.ink2).padding(.top, 4)
        sources.padding(.top, 8).padding(.bottom, 16)
        ForEach(order.wrappedValue, id: \.self) { row($0) }
        HStack(spacing: 12) {
          Button(questions.isEmpty ? "Think of questions" : "Think of more") { model.thinkOfQuestions() }
            .buttonStyle(ShowKey(look: look, isMain: questions.isEmpty)).disabled(model.isWriting)
          Button("Add one") { model.addQuestion() }.buttonStyle(ShowKey(look: look))
            .disabled(questions.count >= Show.questionLimit)
        }
        .padding(.top, 18)
      }
      .padding(.horizontal, 48).padding(.vertical, 30).frame(maxWidth: 1_240, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .frame(maxHeight: .infinity)
    .onAppear { sort() }.onChange(of: questions.count) { sort() }.onChange(of: model.entry?.id) { sort() }
    .onChange(of: model.isWriting) { sort() }
  }

  private func sort() {
    let questions = model.show?.questions ?? []
    order.wrappedValue =
      questions.indices.filter { questions[$0].isOpen } + questions.indices.filter { !questions[$0].isOpen }
  }

  private func about(_ questions: [Show.Question]) -> String {
    let open = questions.filter(\.isOpen).count
    guard !questions.isEmpty else {
      return
        "\(model.name()) can think of what these people are likely to ask, and show you its answers before they hear them."
    }
    return switch open {
    case 0: "These are the answers it gives, in its own words. Change any of them."
    case 1: "One has no answer in what you gave \(model.name()). Write it, or it says that you will come back on it."
    default:
      "\(open) have no answer in what you gave \(model.name()). Write them, or it says that you will come back on them."
    }
  }

  @ViewBuilder private func row(_ index: Int) -> some View {
    if let question = model.question(index) {
      HStack(alignment: .firstTextBaseline, spacing: 30) {
        TextField(
          "Question",
          text: Binding(
            get: { model.question(index)?.ask ?? "" },
            set: { new in model.setQuestion(index) { $0.ask = String(new.prefix(200)) } }),
          axis: .vertical
        )
        .font(.system(size: 15, weight: .semibold)).foregroundStyle(question.isOpen ? look.warning : look.ink)
        .frame(width: 330)
        TextField(
          "",
          text: Binding(
            get: { model.question(index)?.answer ?? "" },
            set: { new in
              model.setQuestion(index) { $0.answer = new.isEmpty ? nil : String(new.prefix(Show.answerLimit)) }
            }),
          prompt: Text("Write the answer").foregroundStyle(look.ink2), axis: .vertical
        )
        .font(.system(size: 14)).lineSpacing(3).accessibilityLabel("Answer")
        .padding(question.isOpen ? 9 : 0)
        .background(question.isOpen ? look.card : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(question.isOpen ? "Nowhere in what it was given" : question.from ?? "").font(.system(size: 12.5))
          .foregroundStyle(look.ink2).frame(width: 170, alignment: .leading)
        Button {
          model.removeQuestion(index)
        } label: {
          Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(.plain).foregroundStyle(look.ink2).accessibilityLabel("Remove “\(question.ask)”")
      }
      .textFieldStyle(.plain).padding(.vertical, 15).overlay(alignment: .top) { look.line.frame(height: 1) }
    }
  }

  /// What questions are answered from, and the way to give it more.
  private var sources: some View {
    let names = model.sources.map { "“\(($0 as NSString).lastPathComponent)”" }
    return HStack(alignment: .firstTextBaseline, spacing: 14) {
      Text(
        names.isEmpty ? "It answers from its notes only." : "It answers from \(names.formatted(.list(type: .and)))."
      )
      .foregroundStyle(look.ink2).fixedSize(horizontal: false, vertical: true)
      Button("Add documents or code…") { choose() }.buttonStyle(ShowWord(look: look))
      if !model.sources.isEmpty {
        Menu("Leave out") {
          ForEach(model.sources, id: \.self) { source in
            Button((source as NSString).abbreviatingWithTildeInPath) { model.leaveOut(source) }
          }
        }
        .menuStyle(.borderlessButton).fixedSize()
      }
    }
    .font(.system(size: 13))
  }

  private func choose() {
    let panel = NSOpenPanel()
    (panel.canChooseDirectories, panel.canChooseFiles) = (true, true)
    panel.message =
      "Choose documents, or a project with its code. When somebody asks something, \(model.name()) looks in it. What fits goes to your model, and everybody there hears the answer."
    panel.prompt = "Add"
    if panel.runModal() == .OK, let file = panel.url { model.addSource(file.standardizedFileURL) }
  }
}
