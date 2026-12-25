import Brain
import Foundation
import Observation

/// "Add another model" in Settings (plan 51): a provider or an address, its key, a model from its list or typed, and
/// a check before it is added.
@Observable
final class AddModelForm {
  typealias List = @Sendable (_ address: URL, _ key: String?) async throws -> [ModelInfo]
  typealias Check = @Sendable (AddedModel, _ key: String?) async -> ModelCheck.Outcome
  /// Keeps a model that passed. Returns why it couldn't, or nil.
  typealias Add = (AddedModel, _ key: String?, _ models: [ModelInfo]) -> String?

  static let choices = ModelProvider.all.map(\.name) + [otherAddress]
  static let otherAddress = "Another address"

  /// A provider's name, or `otherAddress`.
  var choice = choices[0] {
    didSet { if choice != oldValue { choose() } }
  }
  var address = "" {
    didSet { if address != oldValue { forgetList() } }
  }
  var key = ""
  var model = "" {
    didSet { if model != oldValue { problem = nil } }
  }
  private(set) var models: [ModelInfo] = []
  /// Why there is no list to pick from.
  private(set) var listNote: String?
  private(set) var isListing = false
  private(set) var isChecking = false
  /// Whether the model is used once it is added. Not when the owner chose another while it was checked.
  var takesUp = true
  /// Why the last try didn't add it.
  private(set) var problem: String?

  private let list: List
  private let check: Check
  private let add: Add
  private var listing: Task<Void, Never>?
  private var checking: Task<Void, Never>?

  init(list: @escaping List = ModelCheck.models, check: @escaping Check = ModelCheck.run, add: @escaping Add) {
    (self.list, self.check, self.add) = (list, check, add)
    choose()
  }

  var provider: ModelProvider? { ModelProvider.all.first { $0.name == choice } }
  /// A provider that needs none doesn't ask; another address may.
  var asksForKey: Bool { provider?.takesKey ?? true }
  var keyDetail: String {
    provider == nil ? "If it needs one. Kept in your Keychain" : "Kept in your Keychain"
  }

  private var place: URL? { try? AddedModel.address(address) }

  /// Said before anything is sent: where the owner's words and screen would go.
  var destination: String? { place.map { AddedModel.destination($0, model: trimmedModel) } }

  private var trimmedModel: String { model.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// The list's models that fit what is typed.
  var matches: [ModelInfo] { ModelSearch.matches(model, in: models) }

  var canCheck: Bool {
    !isChecking && !trimmedModel.isEmpty && !address.isEmpty && (provider?.takesKey != true || !key.isEmpty)
  }

  private func choose() {
    address = provider?.address ?? ""
    (key, model) = ("", "")
    forgetList()
    // One that needs no key can be asked at once.
    if provider?.takesKey == false { loadList() }
  }

  private func forgetList() {
    listing?.cancel()
    (models, listNote, isListing, problem) = ([], nil, false, nil)
  }

  /// What is wrong with what was typed, in words.
  private struct Problem: Error { var words: String }

  /// The address, and the key if there is one.
  private func typed() throws(Problem) -> (place: URL, key: String?) {
    let place: URL
    do throws(AddedModel.AddressProblem) { place = try AddedModel.address(address) } catch {
      throw Problem(words: error.words)
    }
    guard asksForKey, !key.isEmpty else { return (place, nil) }
    guard let clean = APIKeyStore.cleaned(key) else { throw Problem(words: "That doesn't look like an API key.") }
    return (place, clean)
  }

  private func read() -> (place: URL, key: String?)? {
    do throws(Problem) { return try typed() } catch {
      problem = error.words
      return nil
    }
  }

  func loadList() {
    forgetList()
    guard let (place, key) = read() else { return }
    isListing = true
    listing = Task { [list] in
      var (found, note): ([ModelInfo], String?) = ([], nil)
      do {
        found = try await list(place, key)
        if found.isEmpty { note = "It lists no models. Type the model's name." }
      } catch let failure as ModelListFailure {
        note =
          switch failure.status {
          case 401, 403: "It refused the key."
          // Two of the providers answer a wrong key with this.
          case 400: "Its models couldn't be listed (error 400). The key may be wrong."
          case let status: "Its models couldn't be listed (error \(status)). Type the model's name."
          }
      } catch {
        note = "It couldn't be reached."
      }
      guard !Task.isCancelled else { return }
      (models, listNote, isListing) = (found, note, false)
    }
  }

  /// Checks the model with a made-up picture, and adds it if it can work the Mac.
  func checkAndAdd() {
    guard canCheck else { return }
    problem = nil
    guard let (place, key) = read() else { return }
    let name = provider?.name ?? place.host() ?? place.absoluteString
    var candidate = AddedModel(name: name, address: place, takesKey: key != nil, model: trimmedModel)
    isChecking = true
    takesUp = true
    checking = Task { [check] in
      let outcome = await check(candidate, key)
      guard !Task.isCancelled else { return }
      isChecking = false
      switch outcome {
      case .works(let pictures):
        candidate.pictures = pictures
        problem = add(candidate, key, models)
      default: problem = outcome.words
      }
    }
  }

  /// The form closes: nothing under way may add a model now.
  func cancel() {
    listing?.cancel()
    checking?.cancel()
    isChecking = false
    key = ""
  }
}

extension ModelCheck.Outcome {
  /// What went wrong; nil when it works.
  var words: String? {
    switch self {
    case .works: nil
    case .noTools: "This model didn't use the tool it was given, so it can't work your Mac. Try another."
    case .noPictures: "This model didn't see the test picture, so it can't see your screen. Try another."
    case .failed(let why): why
    }
  }
}

/// Finds models in a list that can hold hundreds.
enum ModelSearch {
  /// How many are shown under the field; typing more finds the rest.
  static let shown = 6

  /// The models with every word typed in their name or id. None once one is typed whole.
  static func matches(_ typed: String, in models: [ModelInfo]) -> [ModelInfo] {
    guard !models.contains(where: { $0.value == typed }) else { return [] }
    let words = typed.lowercased().split(separator: " ")
    return models.filter { model in
      let text = "\(model.value) \(model.label)".lowercased()
      return words.allSatisfy(text.contains)
    }
  }
}
