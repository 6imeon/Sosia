import Foundation
import Testing

@testable import Brain

/// The real programs against a pretend model, by hand: `SOSIA_ACP_TRY` names a file with the command, its settings and what
/// to do. Never the owner's own set-up: a home of its own is among the settings.
/// The model is a small server on 127.0.0.1 that answers with a script, such as Hermes's and OpenCode's own tests have.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_ACP_TRY"] != nil), .timeLimit(.minutes(1)))
struct AcpTryTests {
  @Test func aJobRunsToItsEnd() async throws {
    let file = try #require(ProcessInfo.processInfo.environment["SOSIA_ACP_TRY"])
    let conf = try #require(JSONValue.parse(try String(contentsOfFile: file, encoding: .utf8)))
    let program: AcpProgram = conf["program"]?.string == "hermes" ? .hermes : .openCode
    var environment = (conf["env"]?.object ?? [:]).compactMapValues(\.string).merging(program.fixedVariables) { $1 }
    if let extra = conf["settings"]?.object {
      environment["OPENCODE_CONFIG_CONTENT"] =
        JSONValue.object((AcpProgram.settings.object ?? [:]).merging(extra) { $1 }).line
    }
    let folder = URL(filePath: try #require(conf["cwd"]?.string))
    var session: ConversationNumber?
    var ends: [AgentWorkEnd] = []
    for words in conf["runs"]?.array?.compactMap(\.string) ?? [] {
      let child = try ChildProcess(
        executable: try #require(conf["cmd"]?.string), arguments: program.arguments, environment: environment,
        directory: folder.path)
      if !program.worksElsewhere { child.followAll() }
      let began = ContinuousClock.now
      let job = try await AcpJob.open(
        child, program, session: session, name: "Tide app", words: words, folder: folder, end: program.ending(child))
      print("== \(words): open after \(began.duration(to: .now))")
      var refused = false
      if let early = conf["early"]?.string { job.say(early) }
      for await event in job.events {
        print("  ", event)
        switch event {
        case .began(let number): session = number
        case .ended(let end): ends.append(end)
        case .asks(let id, let questions):
          job.answer(id, [questions[0].words: conf["answer"]?.string ?? questions[0].choices.first ?? "Yes"])
        case .wants(let id, _):
          if refused { job.allow(id) } else { job.refuse(id, because: "The owner said no to this. Go on without it.") }
          refused = true
        case .does(_, .run):
          if let say = conf["say"]?.string, words != "Again." { job.say(say) }
          if conf["stop"]?.bool == true { job.stop() }
        default: break
        }
      }
    }
    let hoped = conf["ends"]?.array?.compactMap(\.string) ?? []
    #expect(ends.map { "\($0)" }.count == hoped.count && zip(ends, hoped).allSatisfy { "\($0)".contains($1) })
  }
}
