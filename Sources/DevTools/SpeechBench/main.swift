// Development only, never bundled: Parakeet against Apple's SpeechAnalyzer on speechy's clips (plan 03, SPEC §13
// Phase 0 item 2). Word errors use a port of speechy's `normalize` (sim/src/speechy_sim/score.py) and a plain word-level
// edit distance.
//   swift run -c release SpeechBench [speech-folder] [runs]
// The folder holds .wav clips with a .txt reference each; default ~/Downloads/speechy/scenarios/speech.
//   swift run -c release SpeechBench --voices <folder> [part] [parts]
// plays scenes of two people through the real Listener, with and without "Only my voice" (see VoiceBench.swift).
//   swift run -c release SpeechBench --readings <folder>
// says how alike the parts of a reading are, for one voice and for two.
//   swift run -c release SpeechBench --turns [speech-folder]
// asks Smart Turn about each clip, whole and cut short, on one thread and on more: the answers must be the same.
//   swift run -c release SpeechBench --memory <folder for the models> asIs|packed [clips]
// loads the models, says the clips three times over, and prints the memory, the times and a print of all the words.
// Prints one line per clip and the totals. Clip names and words go to the terminal only.
import AVFoundation
import Foundation
import Speech
import SpeechModels

struct Clip {
  let name: String
  let samples: [Float]
  let reference: String
}

enum BenchError: Error { case badAudio(String) }

func load(folder: URL) throws -> [Clip] {
  let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
  return try files.compactMap { wav in
    let txt = wav.deletingPathExtension().appendingPathExtension("txt")
    guard let reference = try? String(contentsOf: txt, encoding: .utf8) else { return nil }
    return Clip(
      name: wav.deletingPathExtension().lastPathComponent, samples: try resample(wav),
      reference: reference.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}

/// Any WAV to 16 kHz mono float.
func resample(_ url: URL) throws -> [Float] {
  let file = try AVAudioFile(forReading: url)
  let source = file.processingFormat
  guard let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(file.length)),
    let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
    let converter = AVAudioConverter(from: source, to: target),
    let output = AVAudioPCMBuffer(
      pcmFormat: target, frameCapacity: AVAudioFrameCount(Double(file.length) * 16_000 / source.sampleRate) + 1024)
  else { throw BenchError.badAudio(url.lastPathComponent) }
  try file.read(into: input)
  var given = false
  var failure: NSError?
  _ = converter.convert(to: output, error: &failure) { _, status in
    if given {
      status.pointee = .endOfStream
      return nil
    }
    given = true
    status.pointee = .haveData
    return input
  }
  if let failure { throw failure }
  guard let channel = output.floatChannelData?[0] else { throw BenchError.badAudio(url.lastPathComponent) }
  return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
}

// MARK: SpeechAnalyzer

let analyzerFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)

func analyzerBuffer(_ samples: ArraySlice<Int16>) -> AVAudioPCMBuffer? {
  guard let analyzerFormat,
    let buffer = AVAudioPCMBuffer(pcmFormat: analyzerFormat, frameCapacity: AVAudioFrameCount(samples.count)),
    let channel = buffer.int16ChannelData?[0]
  else { return nil }
  buffer.frameLength = AVAudioFrameCount(samples.count)
  samples.withUnsafeBufferPointer { source in
    if let start = source.baseAddress { channel.update(from: start, count: source.count) }
  }
  return buffer
}

/// A fresh analyzer per pass, as research §4.2 measured: 1 s of silence, the clip, 0.2 s of silence, in 20 ms buffers
/// as fast as possible. Returns the text and the time from the last buffer to the final result.
func analyze(_ samples: [Float]) async throws -> (text: String, ms: Double, totalMs: Double) {
  let started = ContinuousClock.now
  let transcriber = SpeechTranscriber(locale: Locale(identifier: "en-GB"), preset: .transcription)
  let analyzer = SpeechAnalyzer(modules: [transcriber])
  if let analyzerFormat { try await analyzer.prepareToAnalyze(in: analyzerFormat) }
  let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
  let collector = Task {
    var text = ""
    for try await result in transcriber.results where result.isFinal { text += String(result.text.characters) }
    return text
  }
  try await analyzer.start(inputSequence: stream)
  let pcm =
    [Int16](repeating: 0, count: 16_000) + samples.map { Int16(max(-1, min(1, $0)) * 32767) }
    + [Int16](repeating: 0, count: 3_200)
  for start in stride(from: 0, to: pcm.count, by: 320) {
    if let buffer = analyzerBuffer(pcm[start..<min(start + 320, pcm.count)]) {
      continuation.yield(AnalyzerInput(buffer: buffer))
    }
  }
  let fed = ContinuousClock.now
  continuation.finish()
  try await analyzer.finalizeAndFinishThroughEndOfInput()
  let text = try await collector.value
  return (text.trimmingCharacters(in: .whitespaces), ms(since: fed), ms(since: started))
}

func ms(since start: ContinuousClock.Instant) -> Double { (ContinuousClock.now - start).milliseconds }

// MARK: speechy's normaliser and word errors

let ones = [
  "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
  "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
]
let tens = ["_", "_", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
let scales = [(1_000_000_000, "billion"), (1_000_000, "million"), (1000, "thousand"), (100, "hundred")]
let ordinals = [
  "one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth",
  "twelve": "twelfth",
]
let fillers: Set<String> = ["um", "umm", "uh", "uhm", "er", "erm"]
let contractions: [(String, String)] = [
  (#"\bwon't\b"#, "will not"), (#"\bcan't\b"#, "can not"), (#"\bcannot\b"#, "can not"),
  (#"\bshan't\b"#, "shall not"), (#"\blet's\b"#, "let us"), (#"n't\b"#, " not"), (#"'re\b"#, " are"),
  (#"'ve\b"#, " have"), (#"'ll\b"#, " will"), (#"'d\b"#, " would"), (#"'m\b"#, " am"),
  (#"\b(it|that|what|there|here|who|where|how|he|she)'s\b"#, "$1 is"),
]

func numberWords(_ n: Int) -> String {
  if n < 20 { return ones[n] }
  if n < 100 { return tens[n / 10] + (n % 10 == 0 ? "" : " \(ones[n % 10])") }
  if n >= 1_000_000_000_000 {
    return String(n).compactMap { $0.wholeNumberValue.map { ones[$0] } }.joined(separator: " ")
  }
  for (size, name) in scales where n >= size {
    let (head, rest) = n.quotientAndRemainder(dividingBy: size)
    return "\(numberWords(head)) \(name)" + (rest == 0 ? "" : " \(numberWords(rest))")
  }
  return String(n)
}

func ordinalWords(_ n: Int) -> String {
  var words = numberWords(n).split(separator: " ").map(String.init)
  let last = words.removeLast()
  let ordinal = ordinals[last] ?? (last.hasSuffix("y") ? String(last.dropLast()) + "ieth" : last + "th")
  return (words + [ordinal]).joined(separator: " ")
}

func replace(_ pattern: String, in text: String, with template: String) -> String {
  guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
  return regex.stringByReplacingMatches(
    in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
}

func normalize(_ text: String) -> String {
  var t = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(
    of: "\u{2018}", with: "'")
  t = t.replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "%", with: " percent ")
  for (pattern, template) in contractions { t = replace(pattern, in: t, with: template) }
  if let number = try? NSRegularExpression(pattern: #"(?<![\w.])(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d+))?(st|nd|rd|th)?\b"#)
  {
    let source = t as NSString
    var out = ""
    var at = 0
    for match in number.matches(in: t, range: NSRange(location: 0, length: source.length)) {
      out += source.substring(with: NSRange(location: at, length: match.range.location - at))
      let n = Int(source.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")) ?? 0
      if match.range(at: 3).location != NSNotFound {
        out += " \(ordinalWords(n)) "
      } else {
        var words = numberWords(n)
        if match.range(at: 2).location != NSNotFound {
          words +=
            " point "
            + source.substring(with: match.range(at: 2)).compactMap { $0.wholeNumberValue.map { ones[$0] } }
            .joined(separator: " ")
        }
        out += " \(words) "
      }
      at = match.range.location + match.range.length
    }
    t = out + source.substring(from: at)
  }
  t = replace(#"[^a-z0-9'\-\s]"#, in: t, with: "")
  let words = t.split(whereSeparator: \.isWhitespace).map(String.init)
    .filter { !fillers.contains($0.trimmingCharacters(in: CharacterSet(charactersIn: "-'"))) }
  return words.joined(separator: " ").replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: "")
    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// Word-level edit distance: substitutions + deletions + insertions, as jiwer counts errors.
func wordErrors(reference: String, hypothesis: String) -> (errors: Int, words: Int) {
  let ref = normalize(reference).split(separator: " ")
  let hyp = normalize(hypothesis).split(separator: " ")
  var previous = Array(0...hyp.count)
  for i in 1...max(ref.count, 1) where !ref.isEmpty {
    var current = [i] + [Int](repeating: 0, count: hyp.count)
    for j in stride(from: 1, through: hyp.count, by: 1) {
      current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (ref[i - 1] == hyp[j - 1] ? 0 : 1))
    }
    previous = current
  }
  return (ref.isEmpty ? hyp.count : previous[hyp.count], ref.count)
}

// MARK: Run

func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

let arguments = CommandLine.arguments
if arguments.count > 2, ["--voices", "--readings"].contains(arguments[1]) {
  do {
    if arguments[1] == "--readings" {
      try VoiceBench.readings(folder: URL(fileURLWithPath: arguments[2]))
      exit(0)
    }
    try VoiceBench.run(
      folder: URL(fileURLWithPath: arguments[2]), part: arguments.count > 3 ? Int(arguments[3]) ?? 0 : 0,
      parts: arguments.count > 4 ? Int(arguments[4]) ?? 1 : 1)
    exit(0)
  } catch {
    print("VoiceBench failed: \(error)")
    exit(1)
  }
}
let clipsFolder = NSString(string: "~/Downloads/speechy/scenarios/speech").expandingTildeInPath
if arguments.count > 3, arguments[1] == "--memory" {
  do {
    try MemoryBench.run(
      models: URL(fileURLWithPath: arguments[2]), isPacked: arguments[3] == "packed",
      clips: URL(fileURLWithPath: arguments.count > 4 ? arguments[4] : clipsFolder))
    exit(0)
  } catch {
    print("MemoryBench failed: \(error)")
    exit(1)
  }
}
if arguments.count > 1, arguments[1] == "--turns" {
  do {
    try TurnBench.run(folder: URL(fileURLWithPath: arguments.count > 2 ? arguments[2] : clipsFolder))
    exit(0)
  } catch {
    print("TurnBench failed: \(error)")
    exit(1)
  }
}
let folder = URL(
  fileURLWithPath: arguments.count > 1
    ? arguments[1] : clipsFolder)
let runs = arguments.count > 2 ? Int(arguments[2]) ?? 3 : 3

do {
  let clips = try load(folder: folder)
  print("\(clips.count) clips from \(folder.path), \(runs) runs each. Loading Parakeet…")
  let loadStarted = ContinuousClock.now
  let models = try SpeechModelSet.load(store: ModelStore.standard())
  print("Parakeet loaded and warmed in \(Int(ms(since: loadStarted))) ms.")
  if !SpeechTranscriber.isAvailable { print("SpeechTranscriber isn't available on this Mac.") }

  var totals = (words: 0, parakeet: 0, analyzer: 0)
  var parakeetTimes: [Double] = []
  var analyzerTimes: [Double] = []
  var analyzerTotals: [Double] = []
  var perSecond: [(Double, Double)] = []
  print(
    ["clip", "s", "P ms", "SA ms", "SA total", "P err", "SA err", "words", "P text", "SA text"].joined(separator: "\t"))
  for clip in clips {
    var pTimes: [Double] = []
    var pText = ""
    for _ in 0..<runs {
      let started = ContinuousClock.now
      pText = try clip.samples.withUnsafeBufferPointer { try models.transcribe($0) }
      pTimes.append(ms(since: started))
    }
    var aTimes: [Double] = []
    var aTotal: [Double] = []
    var aText = ""
    for _ in 0..<runs {
      let result = try await analyze(clip.samples)
      aText = result.text
      aTimes.append(result.ms)
      aTotal.append(result.totalMs)
    }
    let p = wordErrors(reference: clip.reference, hypothesis: pText)
    let a = wordErrors(reference: clip.reference, hypothesis: aText)
    totals.words += p.words
    totals.parakeet += p.errors
    totals.analyzer += a.errors
    let seconds = Double(clip.samples.count) / 16_000
    parakeetTimes.append(median(pTimes))
    analyzerTimes.append(median(aTimes))
    analyzerTotals.append(median(aTotal))
    perSecond.append((median(pTimes) / seconds, median(aTimes) / seconds))
    print(
      [
        clip.name, String(format: "%.2f", seconds), String(Int(median(pTimes))), String(Int(median(aTimes))),
        String(Int(median(aTotal))), String(p.errors), String(a.errors), String(p.words), pText, aText,
      ].joined(separator: "\t"))
  }
  let words = Double(max(totals.words, 1))
  print(
    String(
      format: "\nWords %d. Parakeet: %d errors (%.1f%%), median %.0f ms, max %.0f ms, %.0f ms per second of audio.",
      totals.words, totals.parakeet, Double(totals.parakeet) * 100 / words, median(parakeetTimes),
      parakeetTimes.max() ?? 0, median(perSecond.map(\.0))))
  print(
    String(
      format:
        "SpeechAnalyzer: %d errors (%.1f%%), median %.0f ms after the last sample (max %.0f), %.0f ms with setup and feeding.",
      totals.analyzer, Double(totals.analyzer) * 100 / words, median(analyzerTimes), analyzerTimes.max() ?? 0,
      median(analyzerTotals)))

  // The other two models, for the record: Smart Turn on a full 8 s window, Silero on one 32 ms window.
  let eight = clips.flatMap(\.samples).prefix(8 * 16_000)
  let window = Array(eight.prefix(512))
  let detector = try models.newVoiceDetector()
  var turnTimes: [Double] = []
  var windowTimes: [Double] = []
  try Array(eight).withUnsafeBufferPointer { audio in
    for _ in 0..<11 {
      let started = ContinuousClock.now
      _ = try models.turnFinished(audio)
      turnTimes.append(ms(since: started))
    }
  }
  try window.withUnsafeBufferPointer { window in
    for _ in 0..<101 {
      let started = ContinuousClock.now
      _ = try detector.confidence(window)
      windowTimes.append(ms(since: started))
    }
  }
  print(
    String(
      format: "Smart Turn, 8 s: median %.1f ms. Silero, one window: median %.3f ms.", median(turnTimes),
      median(windowTimes)))
} catch {
  print("SpeechBench failed: \(error)")
  exit(1)
}
