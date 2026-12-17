// The call audio of speechy's simulator (the owner's own project): sim/src/speechy_sim/mixer.py and
// run_scenario.py, as described in docs/research/talk-loop-harness.md §1. Same rates, frames, levels and spans.
import AVFAudio
import AudioIO
import Foundation

/// speechy's call audio: 48 kHz mono, in 20 ms frames, samples on the int16 scale.
enum Call {
  static let rate = 48_000
  static let frame = 960
  static let frameSecs = 0.02
  /// `SPEECH_DBFS`, `SIGNAL_DBFS`, `SPAN_GAP_SECS`, `SPAN_MIN_SECS`.
  static let speechDbfs = -45.0
  static let signalDbfs = -100.0
  static let spanGap = 0.6
  static let spanMin = 0.1

  /// A file's first channel at 48 kHz, on the int16 scale.
  static func read(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
      throw AudioFailure.unreadableFile
    }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0] else { throw AudioFailure.unreadableFile }
    var samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    if format.sampleRate != Double(rate) {
      let resampler = try Resampler(from: format.sampleRate, to: Double(rate))
      samples = try resampler.process(samples) + resampler.finish()
    }
    return samples.map { $0 * 32_768 }
  }

  static func rms(_ samples: ArraySlice<Float>) -> Double {
    guard !samples.isEmpty else { return 0 }
    return (samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
  }

  /// `dbfs`: an empty frame is −120.
  static func dbfs(_ samples: ArraySlice<Float>) -> Double {
    guard !samples.isEmpty else { return -120 }
    return 20 * log10(max(rms(samples), 1e-3) / 32_768)
  }

  /// `speech_spans`: frames of 20 ms at or above `threshold`, merged across gaps under 0.6 s, shorter than
  /// `minSecs` dropped, in seconds to 3 places.
  static func spans(_ pcm: [Float], rate: Int = rate, threshold: Double = speechDbfs, minSecs: Double = spanMin)
    -> [(start: Double, end: Double)]
  {
    let step = rate / 50
    var spans: [(start: Double, end: Double)] = []
    var index = 0
    while index < pcm.count {
      let end = min(index + step, pcm.count)
      if dbfs(pcm[index..<end]) >= threshold {
        let start = Double(index) / Double(rate)
        let stop = Double(end) / Double(rate)
        if let last = spans.last, start - last.end < spanGap {
          spans[spans.count - 1].end = stop
        } else {
          spans.append((start, stop))
        }
      }
      index = end
    }
    return spans.filter { $0.end - $0.start >= minSecs }.map { (round3($0.start), round3($0.end)) }
  }

  /// RMS over the speech-active frames of `pcm` (`active_rms`).
  static func activeRms(_ pcm: [Float]) -> Double {
    var sum = 0.0
    var count = 0
    var index = 0
    while index < pcm.count {
      let end = min(index + frame, pcm.count)
      if dbfs(pcm[index..<end]) >= speechDbfs {
        for sample in pcm[index..<end] { sum += Double(sample) * Double(sample) }
        count += end - index
      }
      index = end
    }
    return count == 0 ? 0 : (sum / Double(count)).squareRoot()
  }
}

func round3(_ value: Double) -> Double { (value * 1_000).rounded() / 1_000 }
func round4(_ value: Double) -> Double { (value * 10_000).rounded() / 10_000 }

/// One stretch of the caller's speech: the items between two waits (`build_segments`).
struct Segment {
  struct Part {
    let file: String
    let start: Int
    let end: Int
  }

  var label = ""
  var waitFor = false
  var offset = 0.0
  var pcm: [Float] = []
  var parts: [Part] = []
}

/// The noise bed, looped from its start for the whole call (`NoiseLoop`).
struct NoiseLoop {
  let pcm: [Float]
  let gain: Float
  var position: Int

  mutating func add(into frame: inout [Float]) {
    guard !pcm.isEmpty else { return }
    for index in frame.indices {
      frame[index] += pcm[(position + index) % pcm.count] * gain
    }
    position = (position + frame.count) % pcm.count
  }
}
