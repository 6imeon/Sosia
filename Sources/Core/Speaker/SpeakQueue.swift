// The speaking loop of Spark's backend/src/Spark.App/Voice/VoiceCall.cs, without the call around it
// (docs/research/speaking-and-audio.md §1). Sounds in a reply (`cue`) are Sosia's own addition
// (docs/research/quiet-replies.md §1.3); Spark has none.

import AudioIO

/// Speaks a reply as it streams in: chunks it, makes each chunk speakable, has the voice say it, trims the silence
/// and queues the audio, one chunk at a time and in order.
///
/// Each reply is a generation. `beginReply()` starts a new one and `interrupt()` ends the current one; chunks of an
/// older generation are skipped, even ones queued late, and the chunk being made is cancelled.
///
/// Call `close()` when done: until then its worker keeps it, its voice and its playback alive.
public actor SpeakQueue {
  public enum Event: Sendable, Equatable {
    /// The reply's first audio is queued to play.
    case firstAudio(reply: Int)
    /// All of the reply's audio is queued; it has finished once playback passes `mark`.
    case replyQueued(reply: Int, mark: Int)
    /// All of one chunk's audio is queued, and it has been heard once playback passes `mark`. `text` is the chunk
    /// as the brain wrote it: it carries what the brain said, so it is never logged. Empty for words said with `aloud`.
    case chunkQueued(reply: Int, text: String, mark: Int)
    /// A `sentence` is heard from `mark` on: its first audio is queued there. One with nothing to hear, as with replies
    /// shown, begins where the audio before it ends (plan 99).
    case sentenceBegan(reply: Int, id: Int, mark: Int)
    /// The voice failed on a chunk. That chunk is skipped; the rest of the reply goes on.
    case voiceFailed(reply: Int)
  }

  private struct Chunk: Sendable {
    enum Part: Sendable {
      case words(String)
      /// A sound to play here, in place of words.
      case sound([Float])
      /// The reply's end.
      case end
    }
    let reply: Int
    let part: Part
    /// Whether its words are said: the mode when the chunk was queued, not when the worker reaches it.
    var spoken = true
    /// The `sentence` that begins with it.
    var sentence: Int?
    /// Said with `aloud`: nobody is told what it was.
    var isPrivate = false
  }

  public nonisolated let events: AsyncStream<Event>
  private let eventSink: AsyncStream<Event>.Continuation
  private let chunks: AsyncStream<Chunk>
  private let chunkSink: AsyncStream<Chunk>.Continuation
  private var voice: any TextToSpeech
  /// A voice chosen since, once ready: it takes over at the next reply, so no reply changes voice half way by itself.
  private var nextVoice: (any TextToSpeech)?
  /// Counts the changes of voice, so the last one asked for wins whichever is ready first.
  private var changes = 0
  private let playback: Playback

  /// The reply being spoken; 0 before the first.
  public private(set) var reply = 0
  private var chunker = ReplyChunker()
  /// The reply whose first chunk has gone to the voice, so its later chunks keep their lead-in. As in Spark, this is
  /// set before the chunk is made, whether or not it gives any audio.
  private var spokenReply = 0
  /// The reply whose `firstAudio` has been sent.
  private var announcedReply = 0
  private var speaking: Task<Bool, Never>?
  /// False when replies are shown, not spoken (plan 19): words go by without the voice, and sounds still play.
  private var speaksWords = true
  private var worker: Task<Void, Never>?

  public init(voice: any TextToSpeech, playback: Playback) {
    self.voice = voice
    self.playback = playback
    (events, eventSink) = AsyncStream.makeStream(of: Event.self)
    (chunks, chunkSink) = AsyncStream.makeStream(of: Chunk.self)
  }

  /// Gets the voice ready, so the first reply doesn't wait for it.
  public func prepare() async throws {
    try await voice.prepare()
  }

  /// The owner has said something, so a reply is likely: the voice wakes meanwhile (plan 123). Not while it speaks, nor when
  /// replies are only shown.
  public func warm() async {
    guard speaksWords, speaking == nil else { return }
    await (nextVoice ?? voice).warm()
  }

  /// Speaks with `new` from the next reply after it is ready; the voice in use carries on until then. One that can't
  /// be readied still takes over, as at launch, and the failure is thrown for the caller to log. `atOnce` is for when
  /// the owner asked aloud: the rest of the reply that answers them is in the new voice.
  public func change(to new: any TextToSpeech, atOnce: Bool = false) async throws {
    changes += 1
    let mine = changes
    defer {
      if mine == changes {
        if atOnce { (voice, nextVoice) = (new, nil) } else { nextVoice = new }
      }
    }
    try await new.prepare()
  }

  /// Starts a new reply, leaving any earlier one unsaid: what's left of it fades out. Returns its number, for `text`
  /// and `endOfReply`.
  @discardableResult
  public func beginReply() -> Int {
    endCurrentReply()
    if playback.isPlaying { playback.interrupt() }
    return reply
  }

  /// More of the reply's text, as it streams. Ignored if `reply` is not the current one.
  public func text(_ text: String, reply: Int) {
    guard reply == self.reply else { return }
    enqueue(chunker.push(text))
  }

  /// One message of the reply is complete (more may follow, after a tool runs): says what's held back.
  public func endOfMessage(reply: Int) {
    guard reply == self.reply else { return }
    enqueue(chunker.flush())
  }

  /// The reply is complete. `replyQueued` follows once all of it is queued to play.
  public func endOfReply(reply: Int) {
    guard reply == self.reply else { return }
    enqueue(chunker.flush())
    send(Chunk(reply: reply, part: .end))
  }

  /// A sound in the reply, in order with its words: says what's held back, then plays it. It is not speech, so
  /// it doesn't announce `firstAudio`.
  public func cue(_ cue: Cue, reply: Int) {
    guard reply == self.reply else { return }
    enqueue(chunker.flush())
    send(Chunk(reply: reply, part: .sound(cue.samples)))
  }

  /// A whole sentence something waits for (plan 99): says what's held back, then it, and `sentenceBegan` tells when it is
  /// heard. An interrupt before then sends nothing.
  public func sentence(_ text: String, id: Int, reply: Int) {
    guard reply == self.reply else { return }
    enqueue(chunker.flush())
    let texts = chunker.sentence(text)
    send(Chunk(reply: reply, part: .words(texts.first ?? ""), sentence: id))
    enqueue(Array(texts.dropFirst()))
  }

  /// Words only the owner is to hear (plan 114): says what's held back, then each of these whole. What they were is in no event.
  public func aloud(_ sentences: [String], reply: Int) {
    guard reply == self.reply else { return }
    enqueue(chunker.flush())
    for sentence in sentences { send(Chunk(reply: reply, part: .words(sentence), isPrivate: true)) }
  }

  /// Whether words are said from here on. Without the voice, each chunk still sends `chunkQueued`, marked where the
  /// audio queued so far ends, so a reply's words count as heard once any sound before them has played.
  public func speakWords(_ on: Bool) {
    speaksWords = on
  }

  /// Stops speaking at once: the chunk being made is cancelled, the rest of the reply is skipped and what's playing
  /// fades out. Text for the interrupted reply is ignored from here on.
  public func interrupt() {
    endCurrentReply()
    playback.interrupt()
  }

  /// Stops for good.
  public func close() {
    interrupt()
    chunkSink.finish()
    worker?.cancel()
    eventSink.finish()
  }

  private func endCurrentReply() {
    reply += 1
    chunker = ReplyChunker()
    // Cancelled before any `playback.interrupt()`, so `Playback.play` sees one or the other.
    speaking?.cancel()
  }

  private func enqueue(_ texts: [String]) {
    for text in texts { send(Chunk(reply: reply, part: .words(text))) }
  }

  private func send(_ chunk: Chunk) {
    if worker == nil { worker = Task { await self.run() } }
    var chunk = chunk
    chunk.spoken = speaksWords
    chunkSink.yield(chunk)
  }

  private func run() async {
    for await chunk in chunks {
      guard chunk.reply == reply else { continue }
      let text: String
      switch chunk.part {
      case .words(let words):
        text = words
      case .sound(let sound):
        let task = Task { [playback] in await playback.play(sound) != nil }
        speaking = task
        _ = await task.value
        speaking = nil
        continue
      case .end:
        eventSink.yield(.replyQueued(reply: chunk.reply, mark: playback.queued))
        continue
      }
      let start = playback.queued
      let began: @Sendable () -> Void = { [eventSink] in
        if let id = chunk.sentence { eventSink.yield(.sentenceBegan(reply: chunk.reply, id: id, mark: start)) }
      }
      let told = chunk.isPrivate ? "" : text
      let spoken = Speakable.from(text)
      if spoken.isBlank {
        began()
        continue
      }
      guard chunk.spoken else {
        began()
        eventSink.yield(.chunkQueued(reply: chunk.reply, text: told, mark: playback.queued))
        continue
      }
      let first = spokenReply != chunk.reply
      spokenReply = chunk.reply
      if first, let next = nextVoice { (voice, nextVoice) = (next, nil) }
      let announce = announcedReply != chunk.reply
      let task = Task { [voice, playback, eventSink] in
        var started = false
        do {
          try await Self.say(spoken, voice: voice, playback: playback, firstOfReply: first) {
            started = true
            began()
            if announce { eventSink.yield(.firstAudio(reply: chunk.reply)) }
          }
        } catch {
          // A cancelled chunk was interrupted, not failed.
          if !Task.isCancelled && !(error is CancellationError) {
            eventSink.yield(.voiceFailed(reply: chunk.reply))
          }
        }
        return started
      }
      speaking = task
      if await task.value {
        announcedReply = chunk.reply
        // The worker is the only writer, so everything queued so far is this chunk's or earlier.
        if chunk.reply == reply { eventSink.yield(.chunkQueued(reply: chunk.reply, text: told, mark: playback.queued)) }
      } else {
        // The voice failed on it: what waits for it goes on.
        began()
      }
      speaking = nil
    }
  }

  /// Has `voice` say `text` and queues the audio as it comes, trimmed. `firstQueued` runs once the first of it is
  /// queued, if any is; audio cut off by an interrupt doesn't count.
  private nonisolated static func say(
    _ text: String, voice: any TextToSpeech, playback: Playback, firstOfReply: Bool,
    firstQueued: () -> Void
  ) async throws {
    var trim = try SpeechTrim(sampleRate: Playback.sampleRate, firstOfTurn: firstOfReply)
    var queued = false
    func play(_ bytes: [UInt8]) async throws {
      try Task.checkCancellation()
      guard !bytes.isEmpty else { return }
      guard await playback.play(PCM16.floats(bytes)) != nil else { throw CancellationError() }
      if !queued { firstQueued() }
      queued = true
    }
    for try await piece in voice.speak(text) { try await play(try trim.push(piece)) }
    try await play(trim.end())
  }
}
