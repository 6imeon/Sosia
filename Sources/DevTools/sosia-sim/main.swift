// sosia-sim: speechy's scenario suite through Sosia's Listener and the Speaker's output path, in virtual time
// (plan 05; docs/research/talk-loop-harness.md). Ported from speechy (the owner's own project):
// sim/src/speechy_sim/run_scenario.py (`build_segments`, `wait_reply`, `Call.turns`) and mixer.py (`EchoLayer`,
// `Mix.describe`), with the same rules and output fields. Writes speechy's `result.json` and `events.jsonl` per scenario, for
// speechy's own scorer. Development only, never bundled. Run it through scripts/sim/run.sh.
//   swift run -c release sosia-sim --plan plan.json --out DIR [--id ID] [--think-ms 1191] [--echo-path-ms 180]
//     [--voice maeve|deepCalmMan|lowCalmWoman|apple]
// The voice is Maeve unless told otherwise, as in speechy, so runs compare with those recorded in plan 05.
//
// Virtual time: the clock is the caller's audio, 20 ms a frame, and model compute takes no time on it. The brain is
// scripted (research §2.3): after each turn the Listener ends, it waits `--think-ms`, then plays a fixed reply. The
// talk rules are Conversation's, copied: a new turn cuts the reply, the Listener's interrupt cuts it, and speech that
// starts before the reply plays holds it until the speech makes a turn (which drops it) or comes to nothing.
import AudioIO
import Foundation
import Listener
import Speaker
import SpeechModels

func report(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

func option(_ name: String) -> String? {
  let arguments = CommandLine.arguments
  guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
  return arguments[index + 1]
}

struct Plan: Decodable {
  struct Item: Decodable {
    let file: String?
    let gap: Double?
    let waitFor: String?
    let offset: Double?
  }
  struct Noise: Decodable {
    let file: String
    let snrDb: Double
    let seed: Int
    let start: Int
  }
  struct Echo: Decodable {
    let delayMs: Double
    let gainDb: Double
  }
  struct Scenario: Decodable {
    let id: String
    let kind: String
    let recordOnly: Bool
    let speech: [Item]
    let noise: Noise?
    let echo: Echo?
  }
  let suite: String
  let root: String
  let vocabulary: [String]
  let scenarios: [Scenario]
}

/// The scripted brain's replies (research §2.3): a first reply of about 12–13 s, so backchannels, barge-ins and
/// echo overlap it as they did Spark's, then a short one.
enum Replies {
  static let first =
    "Sure, here's a quick answer. The simplest way is to start early, keep things short, and check each step as you "
    + "go. If you'd like more detail on any part of that, just ask and I'll explain it."
  static let later = "Sure. What would you like to know?"
}

/// Says `text` as the Speaker would: chunked, made speakable, trimmed, at 24 kHz.
func render(_ text: String, voice: any TextToSpeech) async throws -> [Float] {
  var chunker = ReplyChunker()
  let chunks = (chunker.push(text) + chunker.flush()).map(Speakable.from).filter { $0.contains { !$0.isWhitespace } }
  var samples: [Float] = []
  for (index, chunk) in chunks.enumerated() {
    var trim = try SpeechTrim(sampleRate: Playback.sampleRate, firstOfTurn: index == 0)
    for try await piece in voice.speak(chunk) { samples += PCM16.floats(try trim.push(piece)) }
    samples += PCM16.floats(try trim.end())
  }
  return samples
}

/// One RTVI message on the call clock.
struct Event {
  let t: Double
  let type: String
  let data: [String: Any]?
}

/// Collects the Listener's events as it hears each frame.
final class Heard {
  var events: [ListenEvent] = []
}

struct Settings {
  let thinkSecs: Double
  let echoPathSecs: Double
  let voiceName: String
}

/// One scenario, played as a call.
func run(
  _ scenario: Plan.Scenario, plan: Plan, models: SpeechModelSet, replies: (first: [Float], later: [Float]),
  settings: Settings, out: URL
) async throws -> String {
  let root = URL(filePath: plan.root)
  // The caller's segments (`build_segments`).
  var segments: [Segment] = []
  var current = Segment()
  var stems: [String] = []
  func close() {
    guard !current.parts.isEmpty || !current.pcm.isEmpty else { return }
    current.label = stems.joined(separator: "+")
    segments.append(current)
    current = Segment()
    stems = []
  }
  for item in scenario.speech {
    if let file = item.file {
      let pcm = try Call.read(root.appending(path: "speech/\(file)"))
      current.parts.append(.init(file: file, start: current.pcm.count, end: current.pcm.count + pcm.count))
      current.pcm += pcm
      stems.append((file as NSString).deletingPathExtension)
    } else if let gap = item.gap {
      current.pcm += [Float](repeating: 0, count: Int((gap * Double(Call.rate)).rounded()))
    } else if item.waitFor != nil {
      close()
      current.waitFor = true
      current.offset = item.offset ?? 0
    }
  }
  close()

  // Noise and echo (`build_mix`, `EchoLayer`).
  var noise: NoiseLoop?
  let speechRms = Call.activeRms(segments.flatMap(\.pcm))
  if let bed = scenario.noise {
    let pcm = try Call.read(root.appending(path: "noise/\(bed.file)"))
    let gain = speechRms / (Call.rms(pcm[...]) * pow(10, bed.snrDb / 20))
    noise = NoiseLoop(pcm: pcm, gain: Float(gain), position: bed.start % max(1, pcm.count))
  }
  let echoDelay = scenario.echo.map { $0.delayMs / 1_000 + settings.echoPathSecs }
  let echoGain = scenario.echo.map { Float(pow(10, $0.gainDb / 20)) } ?? 0

  let heard = Heard()
  let listener = try Listener(models: models, vocabulary: Vocabulary(plan.vocabulary)) { heard.events.append($0) }
  let down = try Resampler(from: Double(Call.rate), to: Double(listeningSampleRate))
  let up = try Resampler(from: Double(Playback.sampleRate), to: Double(Call.rate))
  let playback = Playback()
  var events: [Event] = [Event(t: 0, type: "bot-ready", data: ["version": "sosia-sim"])]
  // The speakers play the 20 ms after the mic frame the Listener just heard, so the recording starts a frame late.
  var botRecording = [Float](repeating: 0, count: Call.frame)
  var micClipped = 0
  var echoMissing = 0

  // The caller's side.
  struct Played {
    let segment: Int
    var trigger: Double?
    var start: Double?
    var end: Double?
    var skipped: String?
    var lateMs: Int?
  }
  var played: [Played] = []
  var next = 0
  var playing: (segment: Int, position: Int)?
  var startFrame: Int?
  var waitingSince = 0.0
  var stopped = false

  // The bot's side.
  struct Pending {
    let turn: Int
    let due: Double
    let speechEnd: Double
    let eotBy: String
    let eotMs: Int
    let text: String
    /// Wall-clock compute the virtual clock leaves out: Parakeet's last pass and Smart Turn's last answer.
    let sttMs: Int
    let smartTurnMs: Int
  }
  var sttMs = 0.0
  var smartTurnMs = 0.0
  var userTurns = 0
  var repliesMade = 0
  var pending: Pending?
  var lastSpeech: Double?
  var reply: (turn: Int, queuedAt: Double, started: Double?, cut: Bool, text: String, pending: Pending)?
  var botStarts: [Double] = []
  var botStops: [Double] = []
  var lastVoiced = 0.0
  var assistantSpeaking = false
  var thinking = false
  /// The user spoke again while the reply was due: it waits (Conversation's `held`).
  var holding = false

  // The end (`wait_reply`).
  var after: Double?
  var waitStart = 0.0

  let maxFrames = 180 * 50
  var frame = 0
  while frame < maxFrames {
    let t = Double(frame) * Call.frameSecs
    let tEnd = t + Call.frameSecs

    // Start the next segment when it is due.
    if playing == nil, !stopped, next < segments.count {
      if startFrame == nil {
        if !segments[next].waitFor {
          startFrame = max(frame, 26)  // 0.5 s lead, on the next frame (research §1.6).
          played.append(Played(segment: next))
        } else {
          let since = played.last.flatMap(\.start) ?? 0
          if let trigger = botStarts.first(where: { $0 >= since }) {
            let due = trigger + segments[next].offset
            startFrame = max(frame, Int((due / Call.frameSecs - 1e-9).rounded(.up)))
            var entry = Played(segment: next)
            entry.trigger = trigger
            played.append(entry)
          } else if t - waitingSince >= 30 {
            var entry = Played(segment: next)
            entry.skipped = "no bot-started-speaking within 30.0 s"
            played.append(entry)
            stopped = true
          }
        }
      }
      if let start = startFrame, frame >= start {
        playing = (next, 0)
        startFrame = nil
        played[played.count - 1].start = round4(t)
        if let trigger = played[played.count - 1].trigger {
          played[played.count - 1].lateMs = Int(((t - trigger - segments[next].offset) * 1_000).rounded())
        }
      }
    }

    // The mic frame: clip, noise and echo, rounded and clipped to int16.
    var mic = [Float](repeating: 0, count: Call.frame)
    if let (segment, position) = playing {
      let pcm = segments[segment].pcm
      let take = min(Call.frame, pcm.count - position)
      for index in 0..<take { mic[index] = pcm[position + index] }
      if position + take >= pcm.count {
        played[played.count - 1].end = round4(t + Double(take) / Double(Call.rate))
        playing = nil
        next += 1
        waitingSince = t + Double(take) / Double(Call.rate)
      } else {
        playing = (segment, position + take)
      }
    }
    noise?.add(into: &mic)
    if let echoDelay {
      let from = Int(((t - echoDelay) * Double(Call.rate)).rounded())
      for index in 0..<Call.frame {
        let at = from + index
        if at >= 0 && at < botRecording.count {
          mic[index] += botRecording[at] * echoGain
        } else if at >= 0 {
          echoMissing += 1
        }
      }
    }
    for index in mic.indices {
      let value = mic[index].rounded()
      if value > 32_767 || value < -32_768 { micClipped += 1 }
      mic[index] = min(32_767, max(-32_768, value)) / 32_768
    }

    // The Listener hears it, knowing whether Sosia's voice is playing.
    let speaking = playback.isPlaying
    if speaking != assistantSpeaking {
      assistantSpeaking = speaking
      listener.assistantSpeaking(speaking)
    }
    try listener.hear(try down.process(mic).withUnsafeBufferPointer { Array($0) }.withUnsafeBufferPointer { $0 })
    let decided = heard.events
    heard.events = []
    for event in decided {
      switch event {
      case .speechStarted:
        events.append(Event(t: tEnd, type: "user-started-speaking", data: nil))
        // As Conversation does: speaking again before the reply plays holds it.
        if pending != nil { holding = true }
      case .speechStopped:
        // Speech stopped six windows (0.192 s) before the pause was called.
        lastSpeech = tEnd - 0.192
        events.append(Event(t: tEnd, type: "user-stopped-speaking", data: nil))
      case .turnEnded(_, let text, let reason):
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        holding = false
        guard !said.isEmpty else { continue }
        userTurns += 1
        events.append(Event(t: tEnd, type: "user-transcription", data: ["text": said, "final": true]))
        // A turn while a reply is under way supersedes it (Conversation.startTurn): the user hears it stop.
        if var cut = reply, playback.isPlaying {
          if let started = cut.started {
            events.append(
              Event(
                t: tEnd, type: "server-message",
                data: [
                  "event": "interruption", "turn": cut.turn, "offset_ms": Int(((tEnd - started) * 1_000).rounded()),
                  "by": "turn",
                ]))
          }
          playback.interrupt()
          cut.cut = true
          reply = cut
        }
        let end = lastSpeech ?? tEnd
        let eotBy =
          switch reason {
          case .smartTurn: "smart_turn"
          case .finishedSentence: "finished_sentence"
          case .silence: "stop_secs"
          case .released: "released"
          }
        pending = Pending(
          turn: userTurns, due: tEnd + settings.thinkSecs, speechEnd: end, eotBy: eotBy,
          eotMs: Int(((tEnd - end) * 1_000).rounded()), text: said, sttMs: Int(sttMs.rounded()),
          smartTurnMs: Int(smartTurnMs.rounded()))
        thinking = true
        events.append(Event(t: tEnd, type: "server-message", data: ["event": "state", "state": "thinking"]))
      case .interrupted:
        guard var cut = reply, playback.isPlaying, let started = cut.started else { continue }
        events.append(
          Event(
            t: tEnd, type: "server-message",
            data: [
              "event": "interruption", "turn": cut.turn, "offset_ms": Int(((tEnd - started) * 1_000).rounded()),
              "by": "barge_in",
            ]))
        playback.interrupt()
        cut.cut = true
        reply = cut
      case .words(_, _, let ms):
        sttMs = ms
      case .turnDecision(_, _, _, let ms):
        smartTurnMs = ms
      case .speechIgnored:
        holding = false
      // Only with "Only my voice", which the scenarios don't use.
      case .someoneElse, .hearsEveryone: break
      }
    }

    // The scripted brain answers when its thinking time is up.
    if let due = pending, tEnd >= due.due, !holding {
      pending = nil
      thinking = false
      if let open = reply {
        // Still fading out from a cut: it ends here.
        playback.interrupt()
        if open.started != nil {
          let stop = round3(tEnd)
          botStops.append(stop)
          events.append(Event(t: stop, type: "bot-stopped-speaking", data: nil))
        }
        reply = nil
      }
      repliesMade += 1
      let samples = repliesMade == 1 ? replies.first : replies.later
      _ = await playback.play(samples)
      reply = (due.turn, tEnd, nil, false, repliesMade == 1 ? Replies.first : Replies.later, due)
    }

    // The speakers: 20 ms of playback at 24 kHz, recorded at 48 kHz on the call clock.
    var block = [Float](repeating: 0, count: Playback.sampleRate / 50)
    block.withUnsafeMutableBufferPointer { playback.render(into: $0) }
    let loud = { (sample: Float) in abs(sample) * 32_768 >= 3.3e-1 }  // −100 dBFS
    if let last = block.lastIndex(where: loud) { lastVoiced = tEnd + Double(last + 1) / Double(Playback.sampleRate) }
    if var current = reply, current.started == nil, let first = block.firstIndex(where: loud) {
      let at = round3(tEnd + Double(first) / Double(Playback.sampleRate))
      current.started = at
      reply = current
      botStarts.append(at)
      let v2v = Int(((at - current.pending.speechEnd) * 1_000).rounded())
      let think = Int((settings.thinkSecs * 1_000).rounded())
      events.append(Event(t: at, type: "bot-started-speaking", data: nil))
      events.append(Event(t: at, type: "server-message", data: ["event": "state", "state": "speaking"]))
      events.append(
        Event(
          t: at, type: "server-message",
          data: [
            "event": "turn_metrics", "turn": current.turn, "v2v_ms": v2v, "v2v_excl_llm_ms": v2v - think,
            "eot_delay_ms": current.pending.eotMs, "eot_by": current.pending.eotBy, "llm_ms": think,
            "llm_ttft_ms": think, "tts_ttfb_ms": Int(((at - current.queuedAt) * 1_000).rounded()),
            "stt_final_ms": current.pending.sttMs, "stt_ms": current.pending.sttMs,
            "smart_turn_ms": current.pending.smartTurnMs, "turn_verdicts": [Any](), "user_text": current.pending.text,
            "interrupted": false,
          ]))
    }
    if let current = reply, let started = current.started, !playback.isPlaying {
      // Pipecat calls the bot stopped after 0.35 s of quiet.
      let stop = round3(max(started, lastVoiced) + 0.35)
      botStops.append(stop)
      events.append(Event(t: stop, type: "bot-stopped-speaking", data: nil))
      if !current.cut {
        events.append(
          Event(
            t: stop, type: "bot-output", data: ["text": current.text, "spoken_status": "completed", "spoken": true]))
      }
      events.append(Event(t: stop, type: "server-message", data: ["event": "state", "state": "listening"]))
      reply = nil
    }
    botRecording += try up.process(block).map { $0 * 32_768 }

    // The end (`wait_reply`): after the last segment, wait for the reply to finish, or for nothing to come.
    frame += 1
    if playing == nil, startFrame == nil, next >= segments.count || stopped {
      if after == nil {
        let last = played.last.map { segments[$0.segment] }
        let lastStart = played.last?.start ?? 0
        let spans = last.map { Call.spans($0.pcm) } ?? []
        after = spans.last.map { lastStart + $0.end } ?? played.last?.end ?? t
        waitStart = tEnd
      }
      guard let after, frame % 5 == 0 else { continue }
      let started = botStarts.contains { $0 > after }
      let open = reply?.started != nil
      let lastQuiet = max(after, lastVoiced, botStops.last ?? 0)
      let quiet = open ? 0 : tEnd - lastQuiet
      if started && quiet >= 2 { break }
      if !started && quiet >= 6 && !thinking && pending == nil { break }
      if tEnd - waitStart >= 30 { break }
    }
  }

  // What was played, and the turns as speechy counts them (`Call.turns`).
  let botSpans = Call.spans(botRecording)
  let botSignal = Call.spans(botRecording, threshold: Call.signalDbfs, minSecs: 0)
  let transcripts = events.filter { $0.type == "user-transcription" }
  let outputs = events.filter { $0.type == "bot-output" }
  let started = played.filter { $0.start != nil }
  var turns: [[String: Any]] = []
  for (index, entry) in started.enumerated() {
    guard let start = entry.start else { continue }
    let segment = segments[entry.segment]
    let spans = Call.spans(segment.pcm)
    let speechStart = spans.first.map { round3(start + $0.start) }
    let speechEnd = spans.last.map { round3(start + $0.end) }
    let nextStart = index + 1 < started.count ? started[index + 1].start ?? .infinity : .infinity
    let from = speechEnd ?? entry.end ?? start
    let event = botStarts.first { $0 > from && $0 < nextStart }
    let firstAudio: Double?
    let firstSignal: Double?
    if let event {
      firstAudio = botSpans.first { $0.start >= event - 0.1 }?.start
      firstSignal = botSignal.first { $0.start >= event - 0.1 }?.start
    } else if botStarts.isEmpty {
      firstAudio = botSpans.first { $0.start > from }?.start
      firstSignal = botSignal.first { $0.start > from }?.start
    } else {
      (firstAudio, firstSignal) = (nil, nil)
    }
    let v2v = firstAudio.flatMap { audio in speechEnd.map { Int(((audio - $0) * 1_000).rounded()) } }
    let userText = transcripts.filter { $0.t > start && $0.t < nextStart }.compactMap { $0.data?["text"] as? String }
    let botText = outputs.filter { output in
      // A reply belongs to the latest clip that had started when it began.
      let began = botStarts.last { $0 <= output.t } ?? output.t
      return began >= start && began < nextStart
    }.compactMap { $0.data?["text"] as? String }
    turns.append([
      "clip": segment.label, "start": start, "end": entry.end ?? NSNull(), "speech_start": speechStart ?? NSNull(),
      "speech_end": speechEnd ?? NSNull(), "bot_started_event": event ?? NSNull(),
      "first_bot_audio": firstAudio ?? NSNull(), "first_bot_signal": firstSignal ?? NSNull(),
      "client_v2v_ms": v2v ?? NSNull(), "user_text": userText.joined(separator: " "),
      "bot_text": botText.joined(separator: " "),
    ])
  }
  let playedJSON: [[String: Any]] = played.map { entry in
    let segment = segments[entry.segment]
    let parts: [[String: Any]] = segment.parts.map { part in
      guard let start = entry.start else { return ["file": part.file, "start": NSNull(), "end": NSNull()] }
      return [
        "file": part.file, "start": round4(start + Double(part.start) / Double(Call.rate)),
        "end": round4(start + Double(part.end) / Double(Call.rate)),
      ]
    }
    return [
      "label": segment.label, "wait_for": segment.waitFor ? "bot_speaking" : NSNull(), "offset": segment.offset,
      "trigger": entry.trigger ?? NSNull(), "start": entry.start ?? NSNull(), "end": entry.end ?? NSNull(),
      "parts": parts, "skipped": entry.skipped ?? NSNull(), "late_ms": entry.lateMs ?? NSNull(),
    ]
  }
  let mix: [String: Any] = [
    "segments": segments.map { segment -> [String: Any] in
      [
        "label": segment.label, "wait_for": segment.waitFor ? "bot_speaking" : NSNull(), "offset": segment.offset,
        "secs": round4(Double(segment.pcm.count) / Double(Call.rate)),
        "parts": segment.parts.map {
          ["file": $0.file, "start": Double($0.start) / Double(Call.rate), "end": Double($0.end) / Double(Call.rate)]
        },
      ]
    },
    "speech_active_dbfs": (20 * log10(max(speechRms, 1e-3) / 32_768) * 100).rounded() / 100,
    "noise": scenario.noise.map { bed -> [String: Any] in
      [
        "file": bed.file, "snr_db": bed.snrDb,
        "gain_db": ((20 * log10(Double(noise?.gain ?? 1))) * 100).rounded() / 100,
        "seed": bed.seed, "start_secs": round4(Double(bed.start) / Double(Call.rate)),
      ]
    } ?? NSNull(),
    "echo": scenario.echo.map { ["delay_ms": $0.delayMs, "gain_db": $0.gainDb] } ?? NSNull(),
  ]
  let complete = played.allSatisfy { $0.skipped == nil } && played.count == segments.count
  let result: [String: Any] = [
    "scenario": ["suite": plan.suite, "id": scenario.id],
    "turns": turns,
    "played": playedJSON,
    "bot_spans": botSpans.map { [$0.start, $0.end] },
    "complete": complete,
    "replied": botStarts.contains { $0 > (after ?? 0) },
    "mic_clipped": micClipped,
    "echo_missing_secs": scenario.echo == nil ? NSNull() : round3(Double(echoMissing) / Double(Call.rate)),
    "mic_origin": 0, "bot_origin": 0,
    "mix": mix,
    "sim": [
      "harness": "sosia-sim", "time": "virtual: model compute takes no time on the clock",
      "think_ms": Int(settings.thinkSecs * 1_000), "echo_path_ms": Int(settings.echoPathSecs * 1_000),
      "voice": settings.voiceName,
    ],
  ]
  let folder = out.appending(path: scenario.id)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appending(path: "result.json"))
  var lines = ""
  for event in events.sorted(by: { $0.t < $1.t }) {
    let data = try JSONSerialization.data(
      withJSONObject: event.data ?? NSNull(), options: [.sortedKeys, .fragmentsAllowed])
    let type = try JSONSerialization.data(withJSONObject: event.type, options: [.fragmentsAllowed])
    lines +=
      "{\"t\": \(round3(event.t)), \"type\": \(String(decoding: type, as: UTF8.self)), "
      + "\"data\": \(String(decoding: data, as: UTF8.self))}\n"
  }
  try Data(lines.utf8).write(to: folder.appending(path: "events.jsonl"))
  let interruptions = events.filter { ($0.data?["event"] as? String) == "interruption" }.count
  return "\(scenario.id): \(botStarts.count) replies, \(interruptions) interruptions, complete \(complete)"
}

// MARK: - Main

guard let planPath = option("--plan"), let outPath = option("--out") else {
  report("usage: sosia-sim --plan plan.json --out DIR [--id ID] [--think-ms 1191] [--echo-path-ms 180] [--voice V]")
  exit(2)
}
let plan: Plan
do {
  let decoder = JSONDecoder()
  decoder.keyDecodingStrategy = .convertFromSnakeCase
  plan = try decoder.decode(Plan.self, from: Data(contentsOf: URL(filePath: planPath)))
} catch {
  report("sosia-sim: can't read the plan: \(error)")
  exit(2)
}
let settings = Settings(
  thinkSecs: (Double(option("--think-ms") ?? "") ?? 1_191) / 1_000,
  echoPathSecs: (Double(option("--echo-path-ms") ?? "") ?? 180) / 1_000,
  voiceName: option("--voice") ?? VoiceChoice.maeve.rawValue)
guard let choice = VoiceChoice(rawValue: settings.voiceName) else {
  report("sosia-sim: --voice is one of \(VoiceChoice.allCases.map(\.rawValue).joined(separator: ", ")).")
  exit(2)
}
let only = option("--id")
let scenarios = plan.scenarios.filter { only == nil || $0.id == only }
guard !scenarios.isEmpty else {
  report("sosia-sim: no scenario \(only ?? "")")
  exit(2)
}

do {
  let models = try SpeechModelSet.load(store: try ModelStore.standard())
  let voice = choice.make()
  try await voice.prepare()
  let first = try await render(Replies.first, voice: voice)
  let later = try await render(Replies.later, voice: voice)
  report(
    String(
      format: "Voice %@: first reply %.1f s, later %.1f s", voice.name,
      Double(first.count) / Double(Playback.sampleRate), Double(later.count) / Double(Playback.sampleRate)))
  let out = URL(filePath: outPath)
  for scenario in scenarios {
    report(
      try await run(
        scenario, plan: plan, models: models, replies: (first, later), settings: settings, out: out))
  }
} catch {
  report("sosia-sim: \(error)")
  exit(1)
}
