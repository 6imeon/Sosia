import Brain
import Overlay
import SwiftUI

/// "Add another model", open under the connections (plan 51).
struct AddModelCard: View {
  @Bindable var form: AddModelForm
  let look: WindowLook
  let close: () -> Void
  private static let fieldWidth: CGFloat = 270

  var body: some View {
    SettingsGroup(look, title: "Add another model") {
      SettingsRow("From", look, detail: form.provider?.advice) {
        SettingsPicker("From", selection: $form.choice, choices: AddModelForm.choices.map { ($0, $0) })
          .disabled(form.isChecking)
      }
      if form.provider == nil {
        SettingsRow("Address", look, detail: "Such as https://example.com/v1") {
          field("Address", text: $form.address, width: Self.fieldWidth).onSubmit { form.loadList() }
        }
      }
      if form.asksForKey {
        SettingsRow("API key", look, detail: form.keyDetail) {
          SecureField("API key", text: $form.key)
            .modifier(SettingsFieldStyle(look: look, width: Self.fieldWidth))
            .onSubmit { form.loadList() }
            .disabled(form.isChecking)
        }
      }
      VStack(spacing: 0) {
        SettingsRow("Model", look, detail: form.listNote ?? "Type its name, or find it in the list") {
          HStack(spacing: 8) {
            if form.models.isEmpty {
              Button(form.isListing ? "Listing…" : "List models") { form.loadList() }
                .disabled(form.isListing || form.isChecking || form.address.isEmpty)
            }
            field("Model", text: $form.model, width: 210).onSubmit { form.checkAndAdd() }
          }
        }
        if !form.isChecking { ModelMatches(matches: form.matches, look: look) { form.model = $0 } }
      }
      VStack(alignment: .leading, spacing: 10) {
        if let destination = form.destination {
          Text(destination).font(.system(size: 12)).foregroundStyle(look.ink2)
        }
        if let problem = form.problem {
          Text(problem).font(.system(size: 12)).foregroundStyle(look.warning)
        }
        HStack(spacing: 8) {
          Button("Check and add") { form.checkAndAdd() }.disabled(!form.canCheck)
          Button("Cancel") { close() }
          if form.isChecking {
            ProgressView().controlSize(.small)
            Text("Asking it to look at a made-up picture. One on this Mac may take minutes to load.").font(
              .system(size: 12)
            ).foregroundStyle(look.ink2)
          }
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 15)
      .padding(.vertical, 12)
    }
  }

  private func field(_ title: String, text: Binding<String>, width: CGFloat) -> some View {
    TextField(title, text: text)
      .modifier(SettingsFieldStyle(look: look, width: width))
      .disabled(form.isChecking)
  }
}

/// The models that fit what is typed, each a click away.
struct ModelMatches: View {
  let matches: [ModelInfo]
  let look: WindowLook
  let choose: (String) -> Void

  var body: some View {
    if !matches.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(matches.prefix(ModelSearch.shown), id: \.value) { match in
          Button {
            choose(match.value)
          } label: {
            HStack {
              Text(match.label).font(.system(size: 12.5))
              Spacer()
              if match.label != match.value {
                Text(match.value).font(.system(size: 11.5)).foregroundStyle(look.ink2)
              }
            }
            .lineLimit(1)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
        if matches.count > ModelSearch.shown {
          Text("\(matches.count - ModelSearch.shown) more. Type to find one.")
            .font(.system(size: 11.5)).foregroundStyle(look.ink2).padding(.vertical, 4)
        }
      }
      .padding(.horizontal, 15)
      .padding(.bottom, 8)
    }
  }
}

/// The model of a connection the owner added: typed or found in its list, and checked before it is trusted.
struct AddedModelRow: View {
  let model: SettingsModel
  let look: WindowLook

  var body: some View {
    @Bindable var model = model
    VStack(spacing: 0) {
      SettingsRow("Model", look, detail: note, isProblem: model.isUnchecked) {
        HStack(spacing: 8) {
          if model.rechecking == model.connection {
            ProgressView().controlSize(.small)
            Button("Cancel") { model.cancelRecheck() }
          } else if model.isUnchecked {
            Button("Check") { model.recheck() }.disabled(model.modelTyped != model.model)
          }
          TextField("Model", text: $model.modelTyped)
            .modifier(SettingsFieldStyle(look: look, width: 230))
            .onSubmit { model.useTypedModel() }
        }
      }
      if model.modelTyped != model.model {
        ModelMatches(matches: model.modelMatches, look: look) {
          model.modelTyped = $0
          model.useTypedModel()
        }
      }
    }
  }

  private var note: String? {
    if model.modelTyped != model.model { return "Press Return to use it" }
    return model.isUnchecked ? model.checkProblem ?? "Not checked yet: it may not see or act" : model.modelsNote
  }
}
