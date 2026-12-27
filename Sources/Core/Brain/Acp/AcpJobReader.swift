import Foundation

/// Makes events of what OpenCode and Hermes send (plan 94). Pure, so it is tested without a program.
struct AcpJobReader {
  /// A request that waits for the owner.
  struct Asked: Equatable {
    /// One field of a form.
    struct Field: Equatable {
      var name: String
      /// Its choices, each with what stands for it.
      var values: [String: String] = [:]
      var isList = false
      /// Where words of the owner's own go; nil when that is the field itself.
      var own: String?

      func takes(_ answer: String) -> Bool { values.isEmpty || values[answer] != nil || own != nil }
    }
    enum Kind: Equatable {
      /// Its questions' words, each with its field.
      case form([String: Field])
      /// A step, with its own names for yes and no, each for this once.
      case step(yes: String, no: String?)
    }
    var id: String
    var request: JSONValue
    /// The step's own number, by which it says that it no longer waits.
    var call: String?
    var kind: Kind
    /// It takes only its own choices where a field has no room for others.
    var isStrict = false

    /// What the owner said that its form has no room for, in words for a turn of its own; nil when the form takes it all.
    func unsaid(_ answers: [String: String]) -> String? {
      guard case .form(let fields) = kind else { return nil }
      let said = answers.filter { !$0.value.isEmpty }
      guard said.isEmpty || said.contains(where: { fields[$0.key]?.takes($0.value) != true }) else { return nil }
      guard !said.isEmpty else { return "The owner left your question open. Decide yourself, or do without." }
      return said.sorted { $0.key < $1.key }.map { "You asked: \($0.key)\nThe owner says: \($0.value)" }
        .joined(separator: "\n")
    }

    func answered(_ answers: [String: String]) -> JSONValue? {
      guard case .form(let fields) = kind else { return nil }
      if isStrict, unsaid(answers) != nil { return ["action": "cancel"] }
      var content: [String: JSONValue] = [:]
      for (question, field) in fields {
        guard let answer = answers[question], !answer.isEmpty else { continue }
        if field.values[answer] == nil, let own = field.own {
          content[own] = .string(answer)
        } else {
          let value = JSONValue.string(field.values[answer] ?? answer)
          content[field.name] = field.isList ? [value] : value
        }
      }
      return content.isEmpty ? ["action": "cancel"] : ["action": "accept", "content": .object(content)]
    }

    func allowed() -> JSONValue? {
      guard case .step(let yes, _) = kind else { return nil }
      return Self.chosen(yes)
    }

    func refused() -> JSONValue? {
      guard case .step(_, let no) = kind else { return nil }
      return Self.refusal(no)
    }

    static func refusal(_ no: String?) -> JSONValue { no.map(chosen) ?? ["outcome": ["outcome": "cancelled"]] }

    private static func chosen(_ option: String) -> JSONValue {
      ["outcome": ["outcome": "selected", "optionId": .string(option)]]
    }
  }

  struct News {
    var events: [AgentWorkEvent] = []
    var asked: Asked?
    /// The number of a step that is over: whatever it asked about it, it no longer waits.
    var settled: String?
    /// An answer that needs nobody; nil refuses it.
    var answer: (id: JSONValue, JSONValue?)?
    /// Words that need a turn of their own, and those to be sent to the one under way.
    var prompt: String?
    var say: [String] = []
    var end: AgentWorkEnd?
  }

  /// The protocol's code for a sign-in that is missing or no longer good.
  static let signedOut = -32_000

  private let program: AcpProgram
  let session: String
  /// The request its turn began with.
  var turn: String?
  /// What it is told to go on with, for one whose turn ends at a no or at a form given back empty.
  var onward: String?
  /// None are told when it isn't known what was used before.
  private var tokens: Int?
  /// What was used before its counter began, once that is known.
  private var before: Int?
  private var steps: [AgentStep] = []
  /// The calls of its list of steps.
  private var lists: Set<String> = []
  private var last = ""
  private var isSpeaking = false
  private var acts = ActsUnderWay()
  /// The owner's words it hasn't said it has, by the request they went with.
  private var sent: [String: String] = [:]
  /// Words that wait for it to be at work, or for a turn of their own.
  private var held: [String] = []
  /// Words it has, but has taken no step since: they may have come too late for this turn.
  private var unread: [String] = []
  /// It has said or done something in this turn.
  private var isAtWork = false
  private var hasDone = false
  private var message: String?
  /// The commands it left running when it went on, and those it was asked about.
  private var running: Set<Int> = []
  private let isRunning: (Int) -> Bool
  private let isResumed: Bool
  /// How its turn ended, while such words are still on their way.
  private var ending: AgentWorkEnd?
  /// It is trying again after too many requests.
  private var isLimited = false

  init(
    _ program: AcpProgram, session: String, isResumed: Bool = false, tokens: Int? = 0,
    isRunning: @escaping (Int) -> Bool = { kill(pid_t(truncatingIfNeeded: $0), 0) == 0 }
  ) {
    (self.program, self.session, self.isResumed, self.tokens) = (program, session, isResumed, tokens)
    self.isRunning = isRunning
  }

  mutating func said(_ words: String, by id: String) { sent[id] = words }

  /// Whether these words wait until it is at work. Sent before that, Hermes would keep them as a second turn, and a Stop would
  /// end only that one.
  mutating func holds(_ words: String) -> Bool {
    guard program.worksElsewhere, turn != nil, !isAtWork else { return false }
    held.append(words)
    return true
  }

  mutating func read(_ message: AppServer.Incoming) -> News {
    var news = News()
    switch message {
    case .request(let id, let method, let params): ask(id, method, params, &news)
    case .notice("session/update", let params):
      if params["sessionId"]?.string == session { note(params["update"], &news) }
    case .notice: break
    case .answer(let id, let result):
      if id == turn {
        ended(result, &news)
      } else if let words = sent.removeValue(forKey: id) {
        heard(words, result, &news)
      }
    }
    return news
  }

  // MARK: Its turn

  private mutating func ended(_ result: Result<JSONValue, AppServer.Failure>, _ news: inout News) {
    // What it says after this is another turn's.
    (turn, isSpeaking, isAtWork) = (nil, false, false)
    let end: AgentWorkEnd
    switch result {
    case .failure(let failure):
      end = self.end(failure)
    case .success(let answer):
      count(answer["usage"], &news)
      let reason = answer["stopReason"]?.string
      if let next = next(after: reason) {
        news.prompt = next
        return
      }
      end = self.end(reason)
    }
    // Words on their way have a turn of their own, or were read in this one: its answer to them says which.
    if sent.isEmpty { news.end = end } else { ending = end }
  }

  /// What its next turn begins with, when its job isn't over with this one.
  private mutating func next(after reason: String?) -> String? {
    if reason == "cancelled" {
      defer { onward = nil }
      return onward
    }
    guard reason == "end_turn" else { return nil }
    onward = nil
    if !held.isEmpty {
      defer { held = [] }
      return held.joined(separator: "\n")
    }
    if !unread.isEmpty {
      defer { unread = [] }
      return """
        This came as you were ending your turn: \(unread.joined(separator: " "))
        If you did it already, only sum up the job again.
        """
    }
    // It ends its turn to wait for them, but the job would be over, and they with it. Asked once.
    let left = running.filter(isRunning)
    running = []
    if !left.isEmpty {
      let ids = left.sorted().map(String.init).joined(separator: " ")
      return """
        You left a command running (PID \(ids)), and this job is over when you end your turn. If you need it to finish, wait \
        for it in the foreground with a timeout of 600000: while kill -0 \(ids) 2>/dev/null; do sleep 2; done. If you \
        don't, only sum up the job again.
        """
    }
    return nil
  }

  private func end(_ failure: AppServer.Failure) -> AgentWorkEnd {
    let detail = failure.detail?["details"]?.string ?? ""
    // Hermes's background program went in the middle of an earlier turn: that conversation takes nothing more.
    if isResumed, !hasDone, detail.hasPrefix("unknown_execution") { return .gone }
    if detail.contains("outcome is unknown") { return .failed(program.words.lost) }
    return .failed(
      failure.code == Self.signedOut
        ? program.words.signedOut : isLimited ? program.words.limit : program.words.failed)
  }

  private func end(_ reason: String?) -> AgentWorkEnd {
    switch reason {
    case "end_turn": .finished(last.trimmingCharacters(in: .whitespacesAndNewlines))
    case "refusal": .failed(program.words.declined)
    default: .failed(program.words.ended)
    }
  }

  /// Its answer to words sent while it worked.
  private mutating func heard(
    _ words: String, _ result: Result<JSONValue, AppServer.Failure>, _ news: inout News
  ) {
    let answer = try? result.get()
    if answer == nil || answer?["outcome"]?.string == "promptRequired" {
      ending = nil
      // Another turn may have begun meanwhile. What it wouldn't take waits for that to end.
      if turn == nil { news.prompt = words } else if answer == nil { held.append(words) } else { news.say = [words] }
      return
    }
    if ending == nil { unread.append(words) }
    // One whose words are a prompt has a turn for them by itself when none was under way, and this is its end.
    if ending != nil, let reason = answer?["stopReason"]?.string { ending = end(reason) }
    count(answer?["usage"], &news)
    guard sent.isEmpty, turn == nil, let ending else { return }
    // OpenCode took them, but its turn was over: they would wait there for another.
    if case .request = program.steering {
      (news.prompt, self.ending) = (words, nil)
    } else {
      news.end = ending
    }
  }

  /// What it only read again from its cache isn't in `inputTokens`. Hermes's `outputTokens` have its thoughts in them.
  private mutating func count(_ usage: JSONValue?, _ news: inout News) {
    let names = ["inputTokens", "outputTokens", "thoughtTokens"].prefix(program.countsAll ? 2 : 3)
    let new = names.reduce(0) { $0 + max(0, usage?[$1]?.whole ?? 0) }
    guard new > 0, let used = tokens else { return }
    // A counter of the whole conversation begins again with the program that keeps it, so one that is behind is another's.
    if program.countsAll, before == nil { before = new > used ? 0 : used }
    let all = program.countsAll ? (before ?? 0) + new : used + new
    guard all > used else { return }
    tokens = all
    news.events.append(.tokens(all))
  }

  // MARK: What it does

  /// It has shown a sign of work: words that waited for that can go.
  private mutating func works(_ news: inout News) {
    (isAtWork, hasDone, isLimited) = (true, true, false)
    news.say += held
    held = []
  }

  private mutating func note(_ update: JSONValue?, _ news: inout News) {
    // What a helper says and does isn't the job's own.
    guard update?["_meta"]?[AcpReading.helper] == nil else { return }
    switch update?["sessionUpdate"]?.string {
    case "agent_message_chunk":
      let words = update?["content"]?["text"]?.string ?? ""
      if case .command(_, let echo) = program.steering, words.hasPrefix(echo) { return }
      if let id = update?["messageId"]?.string, id != message { (message, unread, isSpeaking) = (id, [], false) }
      works(&news)
      // Its last words are those after its last step.
      if !isSpeaking { (last, isSpeaking) = ("", true) }
      last += words
    case "tool_call":
      // What it said before a step is whole once the step begins.
      if isSpeaking { news.events += AgentWorkEvent.said(last) }
      (isSpeaking, unread) = (false, [])
      works(&news)
      act(update, &news)
    case "tool_call_update": act(update, &news)
    case "plan":
      works(&news)
      show(update?["entries"]?.array, &news)
    case "session_info_update":
      guard let retry = update?["_meta"]?["opencode/retry"] else { return }
      isLimited = retry["error"]?["type"]?.string == "provider.rate-limit"
      // It would wait there for longer than anyone watches a card.
      if isLimited, let at = retry["nextRetryAt"]?.string.flatMap(AcpReading.date),
        at.timeIntervalSinceNow > Self.longestWait
      {
        news.end = .failed(program.words.limit)
      }
    default: break
    }
  }

  static let longestWait: TimeInterval = 120

  private mutating func act(_ update: JSONValue?, _ news: inout News) {
    guard let id = update?["toolCallId"]?.string else { return }
    if update?["name"]?.string == program.listTool { lists.insert(id) }
    if lists.contains(id) { show(update?["rawInput"]?["todos"]?.array, &news) }
    let status = update?["status"]?.string
    if status == "completed" || status == "failed" {
      let kept = update?["rawOutput"]?["metadata"]
      if kept?["status"]?.string == "running", let pid = kept?["pid"]?.whole { running.insert(pid) }
      // Hermes gives it the words with a step's result.
      if case .command = program.steering { unread = [] }
      news.settled = id
      news.events += acts.ends(id, isDone: status == "completed")
    } else if let act = AcpReading.act(
      update?["kind"]?.string, update?["locations"]?.array?.first?["path"]?.string ?? "")
    {
      news.events += acts.begins(id, act)
    }
  }

  private mutating func show(_ rows: [JSONValue]?, _ news: inout News) {
    guard let rows else { return }
    let new = AcpReading.steps(rows)
    guard new != steps else { return }
    steps = new
    news.events.append(.steps(new))
  }

  // MARK: What it asks

  private mutating func ask(_ id: JSONValue, _ method: String, _ params: JSONValue, _ news: inout News) {
    works(&news)
    switch method {
    case "elicitation/create":
      let (questions, fields) = Self.form(params)
      guard !questions.isEmpty else {
        news.answer = (id, ["action": "cancel"])
        if program.stopsAtNo { onward = "The owner can't be shown that question. Decide yourself, or do without." }
        return
      }
      news.asked = Asked(
        id: id.line, request: id, call: params["toolCallId"]?.string, kind: .form(fields), isStrict: program.stopsAtNo)
      news.events.append(.asks(id: id.line, questions))
    case "session/request_permission":
      let option = { (kind: String) in
        params["options"]?.array?.first { $0["kind"]?.string == kind }?["optionId"]?.string
      }
      let no = option("reject_once")
      // Only for this once: a yes for always would be a rule the owner never saw. And they can't allow what isn't said.
      guard let yes = option("allow_once"), let words = AcpReading.words(params["toolCall"], plain: ["description"])
      else {
        news.answer = (id, Asked.refusal(no))
        let because = "The owner can't be shown what this step is. Do it another way, or leave it out."
        if program.stopsAtNo { onward = because } else { news.say.append(because) }
        return
      }
      news.asked = Asked(
        id: id.line, request: id, call: params["toolCall"]?["toolCallId"]?.string, kind: .step(yes: yes, no: no))
      news.events.append(.wants(id: id.line, words))
    default: news.answer = (id, nil)
    }
  }

  /// A form's fields as questions. OpenCode has a second field for each, for words of the owner's own.
  private static func form(_ params: JSONValue) -> ([AgentQuestion], [String: Asked.Field]) {
    let properties = params["requestedSchema"]?["properties"]?.object ?? [:]
    var (questions, fields): ([AgentQuestion], [String: Asked.Field]) = ([], [:])
    for name in properties.keys.sorted(using: .localizedStandard) where !name.hasSuffix(ownWords) {
      let field = properties[name]
      let isList = field?["type"]?.string == "array"
      guard isList || field?["type"]?.string == "string" else { continue }
      let words = field?["description"]?.string ?? params["message"]?.string ?? ""
      guard !words.isEmpty, fields[words] == nil else { continue }
      let from = isList ? field?["items"] : field
      let named = (from?["oneOf"] ?? from?["anyOf"])?.array?.compactMap { one in
        one["const"]?.string.map { (one["title"]?.string ?? $0, $0) }
      }
      let choices = named ?? (from?["enum"]?.array ?? []).compactMap { one in one.string.map { ($0, $0) } }
      questions.append(AgentQuestion(words, choices: choices.map(\.0)))
      fields[words] = Asked.Field(
        name: name, values: Dictionary(choices, uniquingKeysWith: { first, _ in first }), isList: isList,
        own: properties[name + ownWords] == nil ? nil : name + ownWords)
    }
    return (questions, fields)
  }

  private static let ownWords = "_custom"
}
