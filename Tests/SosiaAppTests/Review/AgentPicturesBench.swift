import Brain
import CoreGraphics
import CoreText
import Eyes
import Foundation
import Testing

@testable import SosiaApp

/// Whether a real coding agent opens the pictures of a review by their paths (plan 107). What it is to do is only in the
/// pictures: words on a sign, and the moment a ball jumps in a strip. It works in a new folder of its own and uses a little
/// of the owner's plan, so only with their yes:
///
///   SOSIA_REAL_AGENTS=claude,codex,grok SOSIA_REAL_FOLDER=<an empty folder> swift test --filter AgentPicturesBench
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SOSIA_REAL_AGENTS"] != nil))
struct AgentPicturesBench {
  nonisolated private static let environment = ProcessInfo.processInfo.environment
  nonisolated static let agents = (environment["SOSIA_REAL_AGENTS"] ?? "").split(separator: ",").compactMap {
    CodeAgent(rawValue: String($0))
  }

  @Test(.timeLimit(.minutes(8)), arguments: agents) func itReadsThePictures(_ agent: CodeAgent) async throws {
    if let trouble = await agent.trouble() {
      print("\(agent.name): can't take a job: \(trouble.words)")
      return
    }
    let base = URL(filePath: Self.environment["SOSIA_REAL_FOLDER"] ?? NSTemporaryDirectory())
    let project = base.appending(path: "\(agent.rawValue)-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    let page = project.appending(path: "index.html")
    try Data("<!doctype html>\n<h1>Tide</h1>\n<p id=\"sign\">Old words</p>\n<p id=\"jump\"></p>\n".utf8).write(to: page)
    try Self.git(["init", "-q"], in: project)
    let sending = try Self.review(in: base.appending(path: "review-\(UUID().uuidString.prefix(6))"))
    try sending.bring(into: project)

    let began = ContinuousClock.now
    let work = try await agent.start(
      HandedStart(
        agent: agent, session: ConversationNumber(), name: "Tide", words: sending.message, folder: project,
        isResumed: false, origin: .owners))
    var (end, tokens, asked) = (AgentWorkEnd?.none, 0, [String]())
    for await event in work.events {
      switch event {
      case .ended(let how): end = how
      case .tokens(let count): tokens = count
      case .wants(let id, let what):
        asked.append(what)
        work.refuse(id, because: "Do it without that.")
      case .asks(let id, let questions):
        asked.append(contentsOf: questions.map(\.words))
        work.answer(id, Dictionary(questions.map { ($0.words, "Do what you think best") }) { one, _ in one })
      case .commits(let id, _): work.committed(id, "Not now.")
      default: break
      }
    }
    let took = (ContinuousClock.now - began) / .seconds(1)
    let made = try String(contentsOf: page, encoding: .utf8)
    let results = HandedReview.results(sending.name, in: project)
    let status = try Self.git(["status", "--porcelain", "--untracked-files=all"], in: project)
    print("== \(agent.name): \(Int(took)) s, \(tokens) tokens, \(end.map { "\($0)" } ?? "no end")")
    print(made)
    print("results: \(results.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.outcome): \($0.value.words)" })")
    print("asked: \(asked)")
    #expect(made.contains("KESTREL 47"), "the words on the sign")
    #expect(made.contains("1.5") && made.contains("1.0"), "the two times round the jump")
    #expect(results[1]?.outcome == .fixed && results[2]?.outcome == .fixed)
    #expect(!status.contains(".sosia"))
  }

  private static func review(in source: URL) throws -> HandedReview {
    let pictures = source.appending(path: "pictures", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
    let sign = try picture { context in
      context.setFillColor(CGColor(srgbRed: 0.1, green: 0.3, blue: 0.4, alpha: 1))
      context.fill(CGRect(x: 380, y: 300, width: 520, height: 160))
      write("KESTREL 47", at: CGPoint(x: 440, y: 350), in: context)
    }
    try #require(ImageEncoder.jpeg(sign)).write(to: pictures.appending(path: "01.jpg"))
    // Half a second apart, to the right each time, and back to the left after the fifth.
    let stills = try (0..<8).map { step in
      let ball = try picture { context in
        context.setFillColor(CGColor(srgbRed: 0.85, green: 0.3, blue: 0.1, alpha: 1))
        let x = step < 5 ? 100 + step * 220 : 100 + (step - 5) * 220
        context.fillEllipse(in: CGRect(x: x, y: 330, width: 140, height: 140))
      }
      return FilmClip.Still(image: ball, at: -3.5 + Double(step) / 2)
    }
    let strip = try #require(FilmStrip.draw(stills, zero: 0))
    try #require(ImageEncoder.jpeg(strip)).write(to: pictures.appending(path: "02-strip-1.jpg"))
    return HandedReview(
      subject: "Tide", name: "review-2026-12-28-1", source: source,
      items: [
        .init(
          id: 1, title: "The page doesn’t match the sign",
          said: ["Put exactly the words on this sign in the page, instead of the old words"],
          place: "index.html, the paragraph “sign”", pictures: ["01.jpg"]),
        .init(
          id: 2, title: "Note when the ball jumps back",
          said: ["The ball jumps back just then, write in the jump paragraph between which two times it does"],
          place: "index.html, the paragraph “jump”", pictures: [], film: "02-strip-1.jpg"),
      ])
  }

  private static func picture(_ draw: (CGContext) -> Void) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil, width: 1_280, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(gray: 0.94, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1_280, height: 800))
    draw(context)
    return try #require(context.makeImage())
  }

  private static func write(_ words: String, at point: CGPoint, in context: CGContext) {
    let text = NSAttributedString(
      string: words,
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
          "Helvetica-Bold" as CFString, 64, nil),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
      ])
    context.textPosition = point
    CTLineDraw(CTLineCreateWithAttributedString(text), context)
  }

  @discardableResult private static func git(_ arguments: [String], in folder: URL) throws -> String {
    let (process, out) = (Process(), Pipe())
    process.executableURL = URL(filePath: "/usr/bin/git")
    process.arguments = arguments
    process.currentDirectoryURL = folder
    process.standardOutput = out
    try process.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
  }
}
