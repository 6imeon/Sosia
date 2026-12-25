// sosia-say: speaks text through Sosia's speaking path, for development (plan 04). Not bundled in the app.
//   swift run sosia-say [--voice deepCalmMan|lowCalmWoman|maeve|apple] [--voice-processing] [--silent] [--cold] [--runs N] [text…]
// With no text, reads standard input. Prints the time from text to first audio for each run.
//   --silent            plays nothing; only times the voice
//   --cold              doesn't ready the voice first, so the first run includes loading it
//   --phonon-voice NAME  speaks with Phonon's voice NAME, a file in the model folder's voices/, for trying a new voice
//   --out FILE          writes the voice to FILE as raw 24 kHz mono PCM16 and plays nothing, for the advert's lines
//   --batch DIR         speaks each line of standard input as a reply of its own, cut and written out as Sosia's are, and
//                       writes them to DIR as 00000.pcm, 00001.pcm and so on: for checking many words at once
//   --voice-processing  turns on the echo canceller and the microphone, and reports the 16 kHz frames it heard
import AudioIO
import Foundation
import Speaker

func option(_ name: String) -> String? {
  let arguments = CommandLine.arguments
  guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
  return arguments[index + 1]
}

func flag(_ name: String) -> Bool { CommandLine.arguments.contains(name) }

func report(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

let valued: Set = ["--voice", "--phonon-voice", "--runs", "--out", "--batch"]
var words: [String] = []
var skip = false
for argument in CommandLine.arguments.dropFirst() {
  if skip {
    skip = false
  } else if valued.contains(argument) {
    skip = true
  } else if !argument.hasPrefix("--") {
    words.append(argument)
  }
}
var text = words.joined(separator: " ")
if text.isEmpty {
  text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}
guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
  report("sosia-say: nothing to say.")
  exit(2)
}

guard let choice = VoiceChoice(rawValue: option("--voice") ?? VoiceChoice.standard.rawValue) else {
  report("sosia-say: --voice is one of \(VoiceChoice.allCases.map(\.rawValue).joined(separator: ", ")).")
  exit(2)
}
let runs = max(1, Int(option("--runs") ?? "1") ?? 1)
let silent = flag("--silent")

// --phonon-voice speaks with Phonon alone, with no fallback, so a voice that fails to load is an error.
let voice: any TextToSpeech = option("--phonon-voice").map { PhononVoice(voice: $0) } ?? choice.make()
if let path = option("--out") {
  do {
    var bytes: [UInt8] = []
    for try await piece in voice.speak(text) { bytes += piece }
    try Data(bytes).write(to: URL(filePath: path))
    exit(0)
  } catch {
    report("sosia-say: the voice failed: \(error)")
    exit(1)
  }
}
if let folder = option("--batch") {
  do {
    for (number, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
      var chunker = ReplyChunker()
      var bytes: [UInt8] = []
      for chunk in chunker.push(String(line)) + chunker.flush() {
        for try await piece in voice.speak(Speakable.from(chunk)) { bytes += piece }
      }
      try Data(bytes).write(to: URL(filePath: folder).appending(path: String(format: "%05d.pcm", number)))
    }
    exit(0)
  } catch {
    report("sosia-say: the voice failed: \(error)")
    exit(1)
  }
}
let playback = Playback()
var engine: AudioEngine?
var drain: Task<Void, Never>?
var listening: Task<Int, Never>?
let opened = ContinuousClock.now
if silent {
  // Nothing plays: render the queue away as fast as it fills, so `play` never waits for room.
  drain = Task.detached {
    var buffer = [Float](repeating: 0, count: 2_400)
    while !Task.isCancelled {
      buffer.withUnsafeMutableBufferPointer { playback.render(into: $0) }
      try? await Task.sleep(for: .milliseconds(1))
    }
  }
} else {
  let audio = AudioEngine(mode: flag("--voice-processing") ? .talk : .play, playback: playback)
  do {
    try await audio.start()
  } catch {
    report("sosia-say: audio didn't start: \(error)")
    exit(1)
  }
  engine = audio
  if flag("--voice-processing") {
    // Counts what the microphone side delivers, to check it gives 16 kHz frames with voice processing on.
    listening = Task {
      var samples = 0
      for await frame in audio.frames { samples += frame.count }
      return samples
    }
  }
}

report("Voice: \(voice.name)")
if !flag("--cold") {
  let loading = ContinuousClock.now
  do {
    try await voice.prepare()
    report("Ready after \((ContinuousClock.now - loading).formatted(.units(allowed: [.milliseconds])))")
  } catch {
    report("sosia-say: the voice didn't load: \(error)")
  }
}
let queue = SpeakQueue(voice: voice, playback: playback)

/// Starts one run: the whole text as one reply.
func begin() async -> (reply: Int, started: ContinuousClock.Instant) {
  let started = ContinuousClock.now
  let reply = await queue.beginReply()
  await queue.text(text, reply: reply)
  await queue.endOfReply(reply: reply)
  return (reply, started)
}

var run = 1
var heard = 0
var current = await begin()
speaking: for await event in queue.events {
  switch event {
  case .firstAudio(current.reply):
    heard += 1
    let elapsed = ContinuousClock.now - current.started
    report("Run \(run): first audio after \(elapsed.formatted(.units(allowed: [.milliseconds])))")
  case .voiceFailed(current.reply):
    report("Run \(run): the voice failed on a chunk.")
  case .replyQueued(current.reply, let mark):
    if !silent { await playback.waitUntilPlayed(mark) }
    if run == runs { break speaking }
    run += 1
    current = await begin()
  default:
    break
  }
}
if heard == 0 {
  // Every chunk was dropped before speech: symbols, an ellipsis or markup with no words in it (see `Speakable`).
  report("sosia-say: nothing was spoken: the text has no words to say.")
}
// Let the last of the audio leave the speakers.
if !silent { try? await Task.sleep(for: .milliseconds(200)) }
drain?.cancel()
await queue.close()
await engine?.stop()
if let listening {
  let heard = Double(await listening.value) / Double(listeningSampleRate)
  let open = (ContinuousClock.now - opened) / .seconds(1)
  report(String(format: "Microphone: %.1f s of 16 kHz audio in %.1f s", heard, open))
}
