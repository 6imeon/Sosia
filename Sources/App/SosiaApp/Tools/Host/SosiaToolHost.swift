import AXKit
import Brain
import CoreGraphics
import Eyes
import Foundation
import Hands
import Overlay
import Safety
import Speaker
import Synchronization
import WidgetFacts
import os

/// Sosia's tools (SPEC §7.4, §8; docs/research/eyes-hands-safety.md §7.1, §12). Every acting tool goes through the
/// same four steps: the risk rules, then the confirm gate if they ask for it, then Hands, then the action log. Its
/// result is a line about what happened, a fresh snapshot, and a screenshot when the snapshot is thin.
///
/// Screen text passes through here to the model as data. It is never logged, and never makes a step safe.
nonisolated final class SosiaToolHost: ToolHost {
  typealias Failure = ToolFailure

  /// What the host shows on screen, on the main actor.
  struct Screen: Sendable {
    /// A pointer dot at a Quartz point.
    var point: @MainActor @Sendable (CGPoint, String?) -> Void
    /// A box around a Quartz rect; `sticky` keeps it past the usual fade.
    var highlight: @MainActor @Sendable (CGRect, String?, Bool, MarkTag) -> Void
    var clearMarks: @MainActor @Sendable () -> Void
    /// Takes a finished review's list off the screen, as Sosia is about to do something there (plan 110). False when there was none.
    var makeRoom: @MainActor @Sendable () async -> Bool = { false }
    /// A permission the tools need and don't have: say why, and ask.
    var needs: @MainActor @Sendable (Need) -> Void
    /// The ghost pointer: travels to a Quartz point, returning when it is nearly there (edge-look.md §6.2).
    var movePointer: @MainActor @Sendable (CGPoint) async -> Void = { _ in }
    /// The ghost pointer's press and ripple, as a click or press lands.
    var click: @MainActor @Sendable () -> Void = {}
    /// A pen mark: arrow, circle, underline, tick, cross or line, in Quartz.
    var draw: @MainActor @Sendable (Drawing) -> Void = { _ in }
    /// Words on the screen, in Quartz.
    /// Returns the size the words were made when the size asked for didn't fit on the screen (plan 27).
    var write: @MainActor @Sendable (Writing) -> CGFloat? = { _ in nil }
    /// Shows or hides the transcript box.
    var transcript: @MainActor @Sendable (Bool) -> Void = { _ in }
    /// Changes marks already on screen by id or name, all or nothing, and says what is there now (plan 14).
    /// The changes, and busy maps of the screens notes are moved onto.
    var changeMarks: @MainActor @Sendable ([MarkChange], [BusyMap]) -> MarkReport = { _, _ in MarkReport() }
    /// Shows the task's checklist, or takes it away with nil (plan 17).
    var showPlan: @MainActor @Sendable (TaskList?) -> Void = { _ in }
    /// A note the overlay places itself (plan 24); nil when it isn't shown.
    var note: @MainActor @Sendable (NoteRequest) -> NotePlaced? = { _ in nil }
    /// A note the model writes in its reply (plan 54): a place for it, its words so far by its mark id, its last
    /// words, or that its reply was cut. The first and third say whether it is there.
    var startNote: @MainActor @Sendable (NoteRequest) -> Bool = { _ in false }
    var writeNote: @MainActor @Sendable (Int, String) -> Void = { _, _ in }
    var endNote: @MainActor @Sendable (Int, String) -> Bool = { _, _ in false }
    var cutNote: @MainActor @Sendable (Int) -> Void = { _ in }
    /// The screen has settled after a step: a good time to find room for a reply shown on it (plan 56).
    var readyReply: @MainActor @Sendable () -> Void = {}
    /// The owner's input paused the job: whether Sosia waits, carries on, or leaves it to them (plan 118).
    var paused: @MainActor @Sendable (PauseNews) -> Void = { _ in }
    /// Takes the widgets away, when the owner asks for a clear screen (plan 57).
    var clearWidgets: @MainActor @Sendable () -> Void = {}
    /// Makes them another size (plan 115): what they are then, in words, or nil when there is no such card.
    var resizeCards: @MainActor @Sendable (WidgetHost.Which, CardResize) -> String? = { _, _ in nil }
    /// The headlines on the screen, a story opened, and words said by Sosia's own voice alone (plan 114). The last is false
    /// when replies aren't spoken.
    var paper: @MainActor @Sendable (String?) -> WidgetCard.Paper? = { _ in nil }
    var openStory: @MainActor @Sendable (URL) -> Void = { _ in }
    var readAloud: @MainActor @Sendable ([String]) async -> Bool = { _ in false }
    /// The sites of the stories the owner has opened from a news card.
    var storySites: @MainActor @Sendable () -> Set<String> = { [] }
    /// Follows a video with the owner (plan 119).
    var watch = WatchWays()
    /// Shows a camera of the owner's home on a card, and takes away those showing by name or room (plan 84).
    var camera: @MainActor @Sendable (HomeThing) async -> CameraEnd = { _ in .gone }
    var hideCameras: @MainActor @Sendable ([String], String?) -> Int = { _, _ in 0 }
    /// Shows the owner's sessions on a card (plan 87). False when it can't.
    var agents: @MainActor @Sendable ([AgentSession]) -> Bool = { _ in false }
    /// Offers to get a coding agent ready for what the user asked (plan 92). False when it couldn't be shown.
    var setUp: @MainActor @Sendable (CodeAgent, JobTrouble.Need, String) -> Bool = { _, _, _ in false }
    /// It takes jobs: such a card has nothing left to say.
    var isSetUp: @MainActor @Sendable (CodeAgent) -> Void = { _ in }
    /// Signs in to a service, by its id, and says how it went; and shows the window with the connectors (plan 85).
    var connect: @MainActor @Sendable (String) async -> ConnectEnd = { _ in .failed("it can't be connected here") }
    var showConnectors: @MainActor @Sendable (String?) -> Void = { _ in }
    /// How Sosia is now, for its handbook, and the way to a place in its windows (plan 95).
    var helpNow: @MainActor @Sendable () -> HelpNow = { HelpNow() }
    var showHelp: @MainActor @Sendable (HelpPlace) -> Void = { _ in }
    /// Shows the card with things to say (plan 96). False when it couldn't be shown.
    var helpCard: @MainActor @Sendable () -> Bool = { false }
    /// A card that says what a job did and what the check of it found (plan 70).
    var receipt: @MainActor @Sendable (JobRecord) -> Void = { _ in }
    /// A picture from a project, on a card (plan 102). False when it can't be shown.
    var picture: @MainActor @Sendable (ProjectPicture, _ of: String) -> Bool = { _, _ in false }
  }

  enum Need: Sendable, Hashable {
    case accessibility
    case screenRecording
  }

  struct Parts: Sendable {
    var ax: AXService
    var snapshotter: Snapshotter
    var capture: ScreenCapture
    /// Nil when no input events can be made: the acting tools then say so.
    var hands: Hands?
    var broker: ConfirmBroker
    var log: ActionLog
    var stop: StopController
    var excluded: @Sendable () -> Set<String>
    /// Everything the user has said this session, for the provenance rule.
    var userWords: @Sendable () -> String
    /// Called just before a step acts, so the input watcher counts the user's pointer movement afresh.
    var willAct: @Sendable () -> Void
    /// Whether the user's own input can be noticed (the input tap is running). Without it, nothing acts.
    var canWatch: @Sendable () -> Bool
    var screen: Screen
    /// Waits until the user's turn is confirmed (true) or superseded (false): early start (SPEC §9). Only acting
    /// tools and `ask_confirm` wait.
    var turnConfirmed: @Sendable () async -> Bool = { true }
    /// Waits while the owner types to Sosia (plan 69).
    var typingEnds: @Sendable () async -> Void = {}
    /// The turn did something the user can see, for its timing line.
    var turnSeen: @Sendable () -> Void = {}
    /// Says a sentence that goes with a drawing, and returns as it begins to be heard (plan 99).
    var tell: @Sendable (String) async -> Told = { _ in .begun }
    /// How fast steps go (plan 18): the key gap and the settle cap follow it.
    var pace = PaceSetting()
    /// Spoken or on-screen replies (plan 19): the `replies` tool sets it when the user asks.
    var replies = ReplyModeSetting()
    /// The owner's name for Sosia and call by name (plan 35): the `call` tool sets them when the owner asks.
    var calling = CallSetting()
    /// Sosia's own voice: the `voice` tool changes it when the owner asks.
    var voice = VoiceSetting()
    /// Which kinds of step the owner lets through (plan 23). Every kind asks unless the caller says otherwise.
    var approvals = ApprovalsSetting()
    /// What the owner asked to be remembered (plan 68). Nil: there is no notebook.
    var notebook: NotebookSetting? = nil
    /// What Sosia has done (plan 70), shared by every session's tools.
    var diary = JobDiary()
    /// The owner's routines (plan 71). Nil: there are none here.
    var routines: RoutineBook? = nil
    /// Ways in without clicking, and what each does (plan 73).
    var doors = DoorsSetting()
    var ways = DoorWays()
    /// How a control is put back (plan 77). Nil: with the hands.
    var putBack: PutBackWays?
    /// How a browser's tabs are read and closed, and those Sosia opened, shared by every session (plan 109).
    var tabWays: TabWays?
    var openedTabs = OpenedTabs()
    /// The owner's standing orders (plan 75).
    var orders: OrderBook?
    var connectors = ConnectorDesk()
    /// The owner's home (plan 82).
    var home = HomeDesk.none
    /// The owner's coding agents (plan 87).
    var agents: [CodeAgent: AgentDesk] = [:]
    /// Where new projects go, for a job handed over (plan 87).
    var projects = ProjectHome()
    /// What the user said in this turn and the one before, for "Ask when risky".
    var recentWords: @Sendable () -> String = { "" }
    /// The notes on screen and the ones the user closed, for each turn's note (plan 24).
    var notes = NotesShown()
    /// Where a display is busy, for placing a note; nil means from the latest screenshot. Tests give their own, so
    /// they never capture the screen.
    var busyMap: (@Sendable (DisplayInfo) async -> BusyMap?)? = nil
    /// Waits while the owner does a step Sosia showed (plan 26). The input watcher and speech end its waits, so the
    /// caller passes the one they feed.
    var ownerTurn: OwnerTurn
    /// The displays now, for saying where a note is. Tests give their own, so the words don't depend on the Mac.
    var displays: @Sendable () -> [DisplayInfo] = { Displays.current() }
    /// "Use this screen only" (plan 28): held here, checked at every look, step and mark.
    var fence = ScreenFenceSetting()
    /// The screens' names and visible frames, kept fresh on the main actor.
    var screenDetails = ScreenDetails()
    /// The display the pointer is on, for "you're here". Tests give their own.
    var here: @Sendable () -> CGPoint? = { ScreenDetails.pointer() }
    /// The tasks beside the island (plan 29).
    var jobs = JobDesk()
    /// Who this host works for (plan 30): the conductor, which hears the owner, or a background task.
    var role = Role.conductor
    /// The hands shared with the other sessions (plan 30). Nil: no other session acts, so nothing is waited for.
    var sharing: HandsSharing? = nil
    /// How it carries on after the owner's input paused it (plan 118).
    var pause = PauseWays()
    /// The background tasks' sessions (plan 30), for the conductor's `task` tool. Nil: tasks are only tracked.
    var runner: JobRunner? = nil
    /// What the user said in this turn, for `task tell`: these go to a task as they are. Sosia's own go only after a click (plan 103).
    var latestWords: @Sendable () -> String = { "" }
    /// The last so many things the owner said, oldest first (plan 105).
    var lastSaid: @Sendable (Int) -> [String] = { _ in [] }
    /// Going through something together (plan 106). Nil: there are no reviews here.
    var review: ReviewTalk? = nil
    /// Presentations (plan 111). Nil: there are none here.
    var present: ShowDesk? = nil
    var showWays = ShowWays()
    /// The tasks' plan usage, for the turn note (plan 30).
    var taskUsage = TaskUsage()
    /// The coding programs' hooks, each offered once before the first task in one of its apps (plan 31).
    var hookOffers: [HookOffer] = []
    /// Told what a task is about to type in Codex, so its conversation there can be known (plan 52).
    var conversations: TaskConversations? = nil
    /// An app's bundle id by its name, for `task start`. Nil: found through Hands. Tests give their own.
    var bundleFor: (@Sendable (String) -> String?)? = nil
    /// Starts research sessions, and holds the app guides (plan 32). Nil: no research, and no guides are read.
    var researcher: Researcher? = nil
    /// The front app's bundle id, for its guide in the turn note (plan 32). Tests give their own.
    var frontApp: @Sendable () -> (bundleID: String?, name: String)? = { Apps.front().map { ($0.bundleID, $0.name) } }
    /// The front app, for the screen in the conductor's turn note (plan 33). Tests give their own.
    var frontWindow: @Sendable () -> AppInfo? = { Apps.front() }
    /// The app whose window is under the pointer, and how long ago the owner moved it (plan 72). Tests give their own.
    var windowAt: @Sendable (CGPoint) -> (app: AppInfo, frame: CGRect)? = { WindowOwner.window(at: $0) }
    var pointerMoved: @Sendable () -> TimeInterval = {
      CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved)
    }
    /// An app's window now, for the look before a message is sent (plan 80). Nil: through the snapshotter. Tests give
    /// their own.
    var peek: (@Sendable (AppInfo?) async -> UISnapshot?)? = nil
    /// How a reply is written behind the owner's app (plan 81). Nil: with the hands.
    var replyWays: ReplyWays? = nil
    /// Told of each message Sosia sends so: text, to whom, in which app. It isn't news when it shows.
    var messageSent: @Sendable (String, String, String) -> Void = { _, _, _ in }
    /// The text selected in an app. Nil: asked of Hands.
    var selection: (@Sendable (AppInfo) async -> String?)? = nil
  }

  /// Who a host works for (plan 30).
  enum Role: Sendable {
    case conductor
    case task(TaskRole)
  }

  /// A background task's host (plan 30): its own app, the owner's words it may act on, and how its app is brought
  /// forward.
  struct TaskRole: Sendable {
    /// The task's board id.
    var job: Int
    var app: String
    var bundleID: String?
    var record: OwnerRecord
    /// Set for a research session (plan 32): its only tools are `save_guide` and `report`.
    var research: ResearchRole? = nil
    /// Brings an app to the front, waiting until it is there. Tests give their own.
    var bringForward: @Sendable (AppInfo) async -> Void = { app in await SosiaToolHost.bringForward(app) }
    /// Gives the owner's app the front back after another took it, without waiting: that one may take it again.
    var giveBack: @Sendable (AppInfo) async -> Void = { app in await AppLauncher().giveFront(to: app) }

    /// Its app, as the foreground knows it (plan 34).
    var foregroundApp: Foreground.TaskApp { Foreground.TaskApp(name: app, bundleID: bundleID) }
  }

  /// The hands, shared by the conductor and every task (plan 30).
  struct HandsSharing: Sendable {
    var lock: HandsLock
    var idle: OwnerIdle
    /// The conductor's turn and the tasks working in front (plan 34): a task waits for the conductor's turn to end,
    /// and a step that switches apps waits for the foreground to go quiet.
    var foreground: Foreground
    /// The app in front, for the foreground check. Tests give their own.
    var front: @Sendable () -> AppInfo? = { Apps.front() }
    /// How long the owner must have used nothing before a task acts.
    var quiet: Duration = HandsSharing.ownerQuiet

    static let ownerQuiet: Duration = .seconds(4)
  }

  static let log = Logger(subsystem: "app.sosia", category: "tools")

  /// Tools that only look.
  static let looks: Set<String> = ["ui_snapshot", "screenshot"]
  /// Tools that only draw on Sosia's own overlay.
  static let marks: Set<String> = [
    "point", "highlight", "draw", "write", "note", "change_marks", "clear_marks", "transcript",
  ]
  /// Tools that change nothing in any app, so they may run before the turn is confirmed: looks, marks, the
  /// checklist and the pace. The reply mode is saved, and a task's start and tell set a session working (plan 30),
  /// so `replies` and `task` wait for the turn like a step.
  static let readOnly = looks.union(marks).union([
    "plan", "pace", "finish", "history", "agents", "help", "review", "present", waitTool,
  ])
  /// Overlay tools the user doesn't see as a step of the task, for the turn's timing.
  static let unseen: Set<String> = [
    "clear_marks", "card_size", "transcript", "plan", "pace", "replies", "call", "voice", "remember", "task",
    "research", "finish",
    "history", "agents", "hand_over", "help", "review", "present", waitTool,
  ]
  /// The conductor's tools after which its turn may end without words (plan 33): every tool but the two looks,
  /// which are never the last thing a turn does, and the wait for the owner, whose turn goes on. Lookups such as
  /// `screens` may end a turn silently too, as in the benchmark (docs/research/latency.md §4b).
  static func terminalTools(_ names: [String]) -> [String] {
    names.filter { !looks.contains($0) && $0 != waitTool }
  }

  static let superseded = "superseded: the user kept talking, so this wasn't done; wait for what they say next"

  /// A step that went through, for the wait and the look after it.
  struct DoneStep {
    var step: Step
    var before: ScreenBefore
    var end: ContinuousClock.Instant
    var events: Bool
  }

  /// A look the model has: it can be told what changed since.
  struct SeenLook {
    var look: UISnapshot
    var text: String
    /// How many looks since the whole one told only what changed.
    var changes = 0
  }

  /// What the turn notes have told the model.
  struct Given {
    /// The front window, as last told (plan 33).
    var screen: SeenLook?
    /// The guides, by key, with the date of the version given (plan 32).
    var guides: [String: Date] = [:]
    /// The notebook (plan 68), the Shortcuts (plan 73) and the selected text (plan 72).
    var notebook: String?
    var doors: String?
    var selection: String?
    /// The tabs Sosia opened (plan 109).
    var tabs: String?
    /// How to use what is seldom used (plan 123). Unlike the rest, it stays told over a sleep that keeps the conversation.
    var howTos: Set<HowTo> = []
  }

  struct State {
    var latest: UISnapshot?
    /// The front window as the last turn note showed it (plan 33): the same again is said in one line.
    /// What the turn notes have told the model, so it isn't told twice.
    var given = Given()
    /// The same before the note now being made, until its turn is sent: a turn dropped first told the model nothing.
    var givenBefore: Given?
    /// Counts the notes: one still being made when a newer begins says nothing of what was given.
    var noteSerial = 0
    /// Waits for the owner in a row that nothing came of (plan 118).
    var emptyWaits = 0
    /// The window the job was in when last looked at, before any pause of the owner's (plan 118).
    var workingIn: UISnapshot?
    /// The app a step was opening when the owner's input cut it, if it had no window in use before: that is where the job was
    /// going.
    var wasOpening: String?
    /// How often the owner's input has paused this job, when Sosia last carried on by itself, and the pause it left to them.
    var pauses = 0
    var carriedOnAt: ContinuousClock.Instant?
    var leftPaused: StopController.Takeover?
    /// The text of this session's snapshots, newest last, for the provenance rule: an address read three looks ago
    /// is still from the screen.
    var screenText = ""
    /// The display last looked at, by snapshot or screenshot: coordinates without a display are on it.
    var lastDisplay: CGDirectDisplayID?
    var asked: Set<Need> = []
    /// The last mark id given out; ids count up for the session, so one is never reused.
    var lastMark = 0
    /// The task's checklist. It outlives a cut turn, and goes once every item is done or skipped, or with the
    /// session.
    var plan: TaskPlan?
    /// The checklist is from an earlier turn: it is hidden and kept off results until the model takes it up.
    var planCarried = false
    /// The diagram being drawn in a whiteboard app (plan 20), until the session ends.
    var whiteboard: DiagramBoard?
    /// The last key Sosia pressed and in which app, while its steps are keys one after another (plan 39).
    var lastKey: (pid: pid_t, chord: KeyChord)?
    /// Sosia pressed ⌘A then Delete in the app being drawn in since the last diagram call (plan 39).
    var whiteboardKeysCleared = false
    /// The picture last begun, for its later pieces (plan 98).
    var picture: BegunPicture?
    /// The piece being drawn while the model writes the next (plan 99).
    var drawing: Task<ToolResult, Never>?
    /// A picture is being explained; and the owner spoke meanwhile, so its next piece waits for the answer (plan 99).
    var isExplaining = false
    var isSpokenOver = false
    /// The turn's reply was cut or failed: no more of its picture is drawn.
    var isReplyCut = false
    /// When Sosia opened a whiteboard's page, which is still loading for a while (plan 99).
    var boardOpened: ContinuousClock.Instant?
    /// The diagram drawn on the overlay when no whiteboard app was in front (plan 20).
    var overlayDiagram: DiagramBoard?
    /// The one drawn for the room while Sosia presents (plan 113).
    var shownDiagram: DiagramBoard?
    /// The chat as the model last looked at it, and as it was at the look a message was written on (plan 80). Screen
    /// text: never logged.
    var lookedAt: KeptChat?
    var writtenOn: KeptChat?
    /// The last step typed text, so a Return now sends it rather than answering another app's AI (plan 30).
    var typedLast = false
    /// The last step pressed a character key: a task presses one at a time, never a run of them (plan 30).
    var keyedLast = false
    /// This host holds the shared hands now, so a step inside (a confirmed `ask_confirm`) doesn't take them again.
    var holdingHands = false
    /// Services the owner said no to connecting (plan 85): not offered again in this turn.
    var declined: Set<String> = []
    /// Apps where a step behind the owner's changed nothing (plan 76): they are worked in front from then on.
    var onlyInFront: Set<pid_t> = []
    /// Gives the owner's app the front back, during a step behind it and for a while after (plan 76).
    var keeper: Task<Void, Never>?
    /// A `do` list is running (plan 67): each step's look waits for the end, or for the next step's own.
    var listing = false
    /// The list's last step, until the screen has settled after it.
    var lastDone: DoneStep?
    /// The job its steps belong to, in the diary (plan 70). Nil until the turn's first step.
    var job: Int?
    /// A task was told once to check its work before it reports done.
    var askedToCheck = false
    /// The job last checked was shown to be done, and nothing was done since: it may be kept as a routine (plan 71).
    var isCheckedDone = false
    /// What the routines done since the wake hold. Apart from the screen's text, which old looks fall out of.
    var routineText = ""
    /// The app its last step was in: what is checked is checked there. Nil after a step that opened one.
    var jobApp: AppInfo?
    /// A list of steps ticked the checklist's last item.
    var finishedPlan = false
    /// The note being written in the model's reply (plan 54).
    var replyNote: ReplyNote?
    /// Counts them, so one whose place came too late, after its reply was cut, isn't kept.
    var replyNoteCount = 0
    /// What the next tool result says of finished ones.
    var replyNoteResults: [String] = []
    /// The screen's busy map made while the model thinks, until a step changes the screen (plan 54).
    var earlyMap: (display: CGDirectDisplayID, made: ContinuousClock.Instant, map: Task<BusyMap?, Never>)?
    /// Counts what changes the screen, so a map is made only once a step has nothing after it.
    var screenChanges = 0
  }

  /// A chat, whose it is, and when it was read (plan 80).
  struct KeptChat: Sendable {
    let pid: pid_t?
    var chat: ChatView
    let at = ContinuousClock.now
  }

  /// A note in the model's reply. Holds its words: never log it.
  struct ReplyNote {
    let tag: MarkTag
    var text = ""
    /// What was wrong with its attributes, for the model.
    let trouble: [String]
  }

  /// A busy map older than this is made again: the screen may have changed.
  static let earlyMapLife: Duration = .seconds(8)

  /// How much screen text the provenance rule keeps.
  static let screenTextLimit = 100_000

  let parts: Parts
  let state = Mutex(State())
  /// The messages the owner was told of (plan 81). They outlive a sleep.
  let heardMessages = Mutex<[HeardMessage]>([])
  /// When the owner began to speak or type, for the turn to come and for the one under way.
  let ownerTurnTimes = Mutex<(next: ContinuousClock.Instant?, now: ContinuousClock.Instant)>((nil, .now))
  /// A reply Sosia couldn't take out of its field again.
  let leftInField = Mutex<String?>(nil)
  /// What the last job changed (plan 77).
  let ledger = ChangeLedger()
  /// Counts sleeps: a look that began before one doesn't write its snapshot into the fresh state (plan 33).
  let wakes = Mutex(0)

  init(parts: Parts) {
    self.parts = parts
  }

  var tools: [ToolSpec] {
    guard let task else { return ToolSchemas.all }
    return task.research == nil ? ToolSchemas.forTask : ToolSchemas.forResearch
  }

  /// The task this host works for, or nil for the conductor.
  var task: TaskRole? {
    if case .task(let task) = parts.role { return task }
    return nil
  }

  // MARK: - Session

  /// A new session: steps may run again, and the frame stream starts on the main display, or the one Sosia is
  /// limited to (plan 28), if Screen Recording is allowed.
  func wake() async {
    parts.stop.resume()
    let displays = parts.displays()
    guard ScreenCapture.allowed, let display = parts.fence.current?.display(in: displays) ?? displays.first else {
      return
    }
    try? await parts.capture.start(on: display)
  }

  /// Stop: halts Hands and cancels a pending confirm at once, without the model (SPEC §11).
  func halt() {
    let busy = parts.stop.isActing || parts.broker.pending != nil
    parts.stop.stop()
    dropDrawing()
    // The confirm row is shared with the other sessions (plan 30): a task's own question ends with its tool call,
    // which its brain cancels as it shuts down; the conductor's Stop cancels every question.
    if task == nil { parts.broker.cancelAll() }
    parts.ownerTurn.stopped()
    if busy {
      let log = parts.log
      Task { await log.write(ActionLogEntry(kind: "stopped", result: "stopped")) }
    }
  }

  /// Ends the session: everything Sosia changed or kept for it goes. With `keeping` (plan 36), what a kept
  /// conversation refers to stays for the next wake: the checklist (hidden until the model takes it up, as after a
  /// cut turn), the mark count, so an id is never reused, the whiteboard diagram, and the screen text, so an
  /// address seen before the sleep still counts as from the screen after it (SPEC §11). `forget` drops them.
  func sleep(keeping: Bool = false) async {
    halt()
    closeJob()
    await parts.connectors.closeAll()
    if !keeping { letGoOfChanges() }
    wakes.withLock { $0 += 1 }
    state.withLock { state in
      var fresh = State()
      if keeping {
        fresh.lastMark = state.lastMark
        fresh.plan = state.plan
        fresh.planCarried = state.plan != nil
        fresh.whiteboard = state.whiteboard
        fresh.screenText = state.screenText
        fresh.routineText = state.routineText
        // A note made for a turn that was never sent told nothing.
        fresh.given.howTos = (state.givenBefore ?? state.given).howTos
      }
      state = fresh
    }
    parts.notes.clear()
    await showPlan()
    await parts.capture.stop()
    await parts.ax.reset()
    await parts.snapshotter.restoreTrees()
    await parts.screen.clearMarks()
  }

  /// Text the owner pasted into a message (plan 69), or that came in a chat, counts as from the screen, not as their words.
  func pasted(_ text: String) {
    state.withLock { $0.screenText = String(($0.screenText + "\n" + text).suffix(Self.screenTextLimit)) }
  }

  /// The kept conversation was forgotten (plan 36): what `sleep(keeping:)` kept for it goes.
  func forget() {
    letGoOfChanges()
    heardMessages.withLock { $0.removeAll(where: \.isGiven) }
    state.withLock { $0 = State() }
  }

  // MARK: - Calls

  /// Every result goes through here, whatever its tool, so what a page or a file says can't pass for a how-to of Sosia's own.
  /// The computer toolset's calls come through again as Sosia's own, and are done then.
  func call(_ call: ToolCall) async -> ToolResult {
    let result = await answer(call)
    guard call.toolset != ComputerToolset.name else { return result }
    return withHowTo(HowTo.disarmed(result), of: call)
  }

  private func answer(_ call: ToolCall) async -> ToolResult {
    guard let task else {
      // Whatever else it does comes after the piece being drawn, and hears if that went wrong (plan 99).
      if call.name != "sketch", let drawn = await drawingEnds(), drawn.endsBatch {
        // It was written before the model could know, so it isn't done, as with any call after one that failed.
        return ToolResult(
          content: [.text("not_done: the last piece of the picture wasn't drawn, so this wasn't done either.")]
            + drawn.content, isError: drawn.isError, endsBatch: true)
      }
      return await afterPause(await conductorCall(call), of: call)
    }
    return await taskCall(call, task)
  }

  private func conductorCall(_ call: ToolCall) async -> ToolResult {
    if let held = reviewHolds(call) ?? showHolds(call) { return held }
    // The confirm row is shared (plan 30): a question is asked only while its session holds the hands, so one
    // session's question never replaces another's.
    if ["ask_confirm", "remember", "undo", "when", "shortcut", "script", "planner", "connector", "hand_over"]
      .contains(call.name)
      || (call.name == "routine" && call.arguments["action"]?.string != "run") || Self.passesOn(call)
      || Self.opensHelp(call) || (call.name == "news" && call.arguments["action"]?.string == "open")
      || (call.name == "present" && call.arguments["action"]?.string == "read")
      || (call.name == "home" && !["look", "show", "hide"].contains(call.arguments["action"]?.string))
    {
      return withReplyNotes(await withHands(bringing: nil) { await self.dispatch(call) })
    }
    var result = await dispatch(call)
    if let known = ToolSchemas.argumentNames[call.name],
      Self.withoutStraySay(call.arguments, known: known) != call.arguments
    {
      result.content.append(.text(Self.sayLeftOut))
    }
    return withReplyNotes(result)
  }

  /// `task` tell that may ask: what isn't the owner's last sentence is shown to them first (plan 103).
  private static func passesOn(_ call: ToolCall) -> Bool {
    call.name == "task" && call.arguments["action"]?.string == "tell"
      && ["words", "when_done", "kept"].contains { call.arguments[$0] != nil }
  }

  private func taskCall(_ call: ToolCall, _ task: TaskRole) async -> ToolResult {
    // A research session reads the web in its brain; here it only saves the guide and reports (plan 32).
    if let research = task.research {
      switch call.name {
      case "report": return report(call, task)
      case "save_guide": return saveGuide(call, research)
      default: return .error("unknown_tool: \(call.name) isn't a research session's tool")
      }
    }
    // A task has its own tools; the conductor's marks, notes and settings aren't for it.
    guard call.toolset == ComputerToolset.name || ToolSchemas.taskTools.contains(call.name) else {
      return .error("unknown_tool: \(call.name) isn't a background task's tool")
    }
    if call.name == "report" {
      let result = report(call, task)
      if isTaskOver(task) {
        parts.openedTabs.tidying(task.job) {
          await self.tidyTabs()
          self.parts.openedTabs.handOver(task.job)
        }
      }
      return result
    }
    // Its tabs are closed where they are, once the owner's hands are still.
    if call.name == "tabs" { return Self.pausedWords(await withHands(bringing: nil) { await self.dispatch(call) }) }
    // Research needs no hands: it starts a session of its own (plan 32).
    if call.name == "research" { return await dispatch(call) }
    // Looking needs no hands: accessibility reads the task's app in front or not, and a picture shows only its
    // windows, where they are (plan 34). The computer toolset's calls come back through here.
    if Self.looks.contains(call.name) || call.toolset == ComputerToolset.name {
      return Self.pausedWords(await dispatch(call))
    }
    // A list takes the hands for each of its steps, not for all of them: the owner and the conductor come first
    // between steps too (plan 67).
    // So does one step that may be done behind the owner's app (plan 76).
    if ["do", "finish", "ui_act", "type", "open"].contains(call.name) {
      return Self.pausedWords(await dispatch(call))
    }
    // Every other tool holds the hands with the task's app in front: a point is found in the task's app, and its
    // question is asked only while no other session can ask.
    return Self.pausedWords(await withHands(bringing: Self.runningApp(task)) { await self.dispatch(call) })
  }

  /// A task's halt words: the owner's input pauses its step, and the next step waits until they are idle again.
  static func pausedWords(_ result: ToolResult) -> ToolResult {
    guard result.endsBatch, !result.isError, result.content == [.text(StopController.Halt.userTookOver.words)] else {
      return result
    }
    return .notDone(Self.taskPaused)
  }

  /// Why a list of steps was cut short.
  func haltWords() -> String {
    switch parts.stop.halted {
    case .userTookOver? where task != nil: Self.taskPaused
    case let halt?: halt.words
    case nil: Self.superseded
    }
  }

  static let taskPaused =
    "paused: the user used the mouse or keyboard, so this step didn't finish. Sosia waits until they're idle before "
    + "your next step; look again, then carry on"

  private func dispatch(_ call: ToolCall) async -> ToolResult {
    if call.toolset == ComputerToolset.name {
      // The provider's computer toolset: translated into Sosia's own call, which then takes the usual path.
      switch ComputerToolset.translate(call) {
      // Through `call` again, so a task's own tool list holds for the translated call too.
      case .call(let sosia): return await self.call(sosia)
      case .refuse(let words): return .error(words)
      case .wait(let duration):
        try? await Task.sleep(for: duration)
        guard let halt = parts.stop.halted else { return .text("OK") }
        // It never goes through `call` as Sosia's own, so the owner's pause and the words of a look are seen to here.
        let own = ToolCall(id: call.id, name: "wait", arguments: call.arguments)
        return HowTo.disarmed(await afterPause(.notDone(halt.words), of: own))
      }
    }
    guard let names = ToolSchemas.argumentNames[call.name] else { return .error("unknown_tool: \(call.name)") }
    do {
      let args = try ToolArgs(Self.withoutStraySay(call.arguments, known: names), known: names)
      if !Self.readOnly.contains(call.name), !(await parts.turnConfirmed()) {
        if let halt = parts.stop.halted { return .notDone(halt.words) }
        await parts.log.write(ActionLogEntry(kind: "superseded", tool: call.name, result: "superseded"))
        return .notDone(Self.superseded)
      }
      // After Stop nothing new appears, and the transcript setting isn't changed.
      if Self.marks.contains(call.name), call.name != "clear_marks", let halt = parts.stop.halted {
        return .notDone(halt.words)
      }
      // A task's step may be done behind: the gate makes room for one that isn't.
      if task == nil, Self.needsRoom.contains(call.name), parts.stop.halted == nil { _ = await parts.screen.makeRoom() }
      if TurnTiming.isSeen(call.name) { parts.turnSeen() }
      // A step may change the screen, so the map made before it no longer holds.
      // So may the owner's, when it is their turn.
      let changesScreen = !Self.readOnly.contains(call.name) || call.name == Self.waitTool || Self.opensHelp(call)
      if changesScreen { screenChanged() }
      defer { if changesScreen { readyReplySoon() } }
      switch call.name {
      case "ui_snapshot": return try await snapshot(args)
      case "screenshot": return try await screenshot(args)
      case "point": return try await point(args)
      case "highlight": return try await highlight(args)
      case "draw": return try await draw(args)
      case "write": return try await write(args)
      case "note": return try await note(args)
      case "change_marks": return try await changeMarks(args)
      case "transcript":
        guard let show = try args.bool("show") else { throw Failure("bad_args: show is required") }
        await parts.screen.transcript(show)
        return .text(show ? "ok: the transcript is showing" : "ok: the transcript is hidden")
      case "clear_marks":
        forgetPicture()
        await parts.screen.clearMarks()
        await parts.screen.clearWidgets()
        return .text("ok")
      case "card_size": return try await cardSize(args)
      case "news": return try await news(args)
      case "watch": return try await watch(args)
      case "plan": return try await plan(args)
      case "replies":
        let mode = try args.required("mode", of: ReplyMode.self)
        // After Stop, the setting isn't changed.
        if let halt = parts.stop.halted { return .notDone(halt.words) }
        parts.replies.set(mode)
        return .text(mode.toolResult)
      case "call": return try setCalling(args)
      case "remember": return try await remember(args)
      case "shortcut", "planner", "find_files", "script", "connector", "home":
        return withNotes(try await door(call.name, args))
      case "finish": return try await finish(args)
      case "routine": return withNotes(try await routine(args))
      case "undo": return withNotes(try await undo(args))
      case "tabs": return withNotes(try await tabs(args))
      case "when": return withNotes(try await standing(args))
      case "reply": return withNotes(try await reply(args))
      case "history": return try history(args)
      case "help": return try await help(args)
      case "review": return try await review(args)
      case "present":
        if Self.setsGoing(try args.required("action", of: PresentAction.self)), !(await parts.turnConfirmed()) {
          return .notDone(parts.stop.halted?.words ?? Self.superseded)
        }
        return try await present(args)
      case "agents": return try await agents(args)
      case "hand_over": return try await handOver(args)
      case "voice":
        let choice = try args.required("voice", of: VoiceChoice.self)
        // After Stop, the setting isn't changed.
        if let halt = parts.stop.halted { return .notDone(halt.words) }
        let result = await parts.voice.ask(choice)
        return .text(
          parts.replies.current == .spoken
            ? result : result + ". Replies are shown on screen now, so it isn't heard yet")
      case "pace":
        let pace = try args.required("pace", of: Pace.self)
        parts.pace.change(.to(pace), tell: false)
        return .text("ok: \(pace.note)")
      case "ask_confirm": return try await askConfirm(args)
      case "wait_for_user": return try await waitForUser(args)
      case "diagram": return try await diagram(args)
      case "sketch": return try await sketch(args)
      case "screens": return try await screens(args)
      case "task": return try await task(args)
      case "research": return try await research(args)
      case "do": return withNotes(try await doSteps(args))
      default:
        // A step that couldn't be built still says where the plan is, so the model keeps its place.
        do {
          return withNotes(await perform(try await step(call.name, args), approved: false))
        } catch {
          await logRefusal(call, error)
          return withNotes(.error(Failure.words(error)))
        }
      }
    } catch {
      await logRefusal(call, error)
      return .error(Failure.words(error))
    }
  }

  /// A call that never became a step, in the log (plan 100): its kind of fault, and for a wrong argument which one. Not the rest
  /// of the words, nor what the argument held: that may be the screen's or the owner's.
  private func logRefusal(_ call: ToolCall, _ error: any Error) async {
    let kind = { (words: String) in String(words.prefix { $0 != ":" }.prefix(30)) }
    let reason = (error as? ToolArgs.Bad).map { $0.logged ?? String($0.words.prefix(80)) } ?? kind(Failure.words(error))
    await parts.log.write(ActionLogEntry(kind: "refused", tool: call.name, result: reason))
  }

  static let sayLeftOut =
    "say was left out, as this tool has none: the user didn't hear it. Say it yourself if it matters"

  /// A story's pieces each take `say`, and the model may give one to the page turn between them too. It is left out: better a
  /// sentence lost than the story (plan 100).
  static func withoutStraySay(_ arguments: JSONValue, known: Set<String>) -> JSONValue {
    guard !known.contains("say"), var fields = arguments.object, fields["say"] != nil else { return arguments }
    fields["say"] = nil
    return .object(fields)
  }

  func summary(for call: ToolCall) -> String {
    if call.toolset == ComputerToolset.name { return ComputerToolset.summary(call) { summary(for: $0) } }
    // The owner's turn, whatever the model calls it (plan 26).
    if call.name == Self.waitTool { return Self.yourTurn(call.arguments) }
    let args = call.arguments
    // The model's own words for what it is doing come first (plan 24), but only for tools that change no app: a step
    // that clicks, types or opens is named for what it does, so the owner watches the real action.
    if Self.readOnly.contains(call.name),
      let doing = args["doing"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !doing.isEmpty
    {
      return String(doing.prefix(ToolSchemas.doingLimit))
    }
    switch call.name {
    case "ui_snapshot", "screenshot": return "Looking"
    case "ui_act":
      if args["action"]?.string == "menu" {
        return "Choosing " + (args["path"]?.array?.compactMap(\.string).joined(separator: " → ") ?? "a menu item")
      }
      let label = args["id"]?.string.flatMap(ElementID.init(parsing:)).flatMap { id in
        state.withLock { $0.latest?.node(id)?.label }
      }
      return label.map { "Pressing “\(String($0.prefix(30)))”" } ?? "Pressing"
    case "do": return "Doing \(args["steps"]?.array?.count ?? 1) steps"
    case "open": return "Opening " + (args["app"]?.string ?? "the link")
    case "click": return "Clicking"
    case "type": return "Typing"
    case "key":
      return args["sequence"]?.array == nil ? "Pressing " + (args["keys"]?.string ?? "a key") : "Pressing keys"
    case "scroll": return "Scrolling"
    case "point", "highlight", "draw", "write": return "Showing you"
    case "note": return "Writing a note"
    case "diagram", "sketch": return "Drawing"
    case "change_marks": return "Changing it"
    case "clear_marks": return "Clearing"
    case "card_size": return "Resizing"
    case "news": return args["action"]?.string == "read" ? "Reading the headlines" : "Opening the story"
    case "watch":
      switch args["action"]?.string {
      case "start": return "Watching with you"
      case "finish": return "Ending the note"
      default: return "Going back over it"
      }
    case "media":
      switch args["action"]?.string {
      case "play": return "Playing"
      case "pause": return "Pausing"
      case "next", "previous": return "Skipping"
      default: return "Checking the music"
      }
    case "transcript": return args["show"]?.bool == false ? "Closing the transcript" : "Opening the transcript"
    case "ask_confirm": return "Waiting for you"
    case "plan": return "Planning"
    case "pace": return "Changing pace"
    case "task":
      switch args["action"]?.string {
      case "look", "ask": return "Asking how it is going"
      case "show": return "Finding a picture"
      default: return "Updating tasks"
      }
    case "research": return "Researching"
    case "replies": return args["mode"]?.string.flatMap(ReplyMode.init(rawValue:))?.stepSummary ?? "Changing replies"
    case "call":
      switch args["by_name"]?.bool {
      case true?: return "Answering by name"
      case false?: return "Answering everything"
      case nil: return "Taking a new name"
      }
    case "voice": return "Changing voice"
    case "shortcut": return "Running a Shortcut"
    case "planner": return args["action"]?.string == "day" ? "Reading your calendar" : "Adding it"
    case "find_files": return "Finding files"
    case "script": return "Running a script"
    case "undo": return "Putting things back"
    case "tabs": return args["action"]?.string == "keep" ? "Keeping it open" : "Closing tabs"
    case "when": return "Checking your standing orders"
    case "reply": return args["to"]?.string.map { "Answering \($0.prefix(30))" } ?? "Answering"
    case "connector":
      return args["name"]?.string.map { "Using \($0.prefix(30))" } ?? "Using a connector"
    case "home":
      switch args["action"]?.string {
      case "look": return "Looking round your home"
      case "show": return "Asking the camera"
      case "hide": return "Taking the camera away"
      default: return "Doing it at home"
      }
    case "remember": return args["forget"] == nil ? "Remembering" : "Forgetting"
    case "finish": return "Checking"
    case "history": return "Looking back"
    case "help": return args["show"] == nil ? "Looking it up" : "Showing you where"
    case "present": return Self.presentSummary(args["action"]?.string)
    case "review": return args["action"]?.string == "start" ? "Getting ready" : "Writing it down"
    case "agents": return "Checking on your agents"
    case "hand_over": return "Handing it over"
    case "routine":
      let name = args["name"]?.string.map { String($0.prefix(30)) } ?? "a routine"
      return args["action"]?.string == "run" ? "Doing \(name)" : "Keeping \(name)"
    default: return call.name
    }
  }

  // MARK: - Helpers

  func frontApp() throws -> AppInfo {
    if let task {
      // A task works in its own app, in front or not.
      guard let app = Self.runningApp(task) else {
        throw Failure("not_found: \(task.app) isn't open; open it first")
      }
      return app
    }
    guard let app = Apps.front() else { throw Failure("not_found: no app is in front") }
    return app
  }

  /// A task's app while it runs: by bundle id, or by name.
  static func runningApp(_ task: TaskRole) -> AppInfo? {
    task.bundleID.flatMap(Apps.running(named:)) ?? Apps.running(named: task.app)
  }

  /// Whether `app` is the task's own app.
  static func isOwnApp(_ app: AppInfo, of task: TaskRole) -> Bool {
    task.foregroundApp.matches(app)
  }

  /// Display `number`, or (0) the one last looked at, or the main display. While the owner has limited Sosia to one
  /// screen (plan 28), 0 is that screen and any other number is refused.
  func display(_ number: Int) throws -> DisplayInfo {
    let displays = parts.displays()
    if let fence = parts.fence.current { return try fence.resolve(number, in: displays) }
    if number > 0 {
      guard let display = Geometry.display(number: number, in: displays) else {
        throw Failure("bad_args: there is no display \(number)")
      }
      return display
    }
    let last = state.withLock { $0.lastDisplay }
    guard let display = displays.first(where: { $0.id == last }) ?? displays.first else {
      throw Failure("not_found: no display")
    }
    return display
  }

  /// Asks for a permission once a session; the overlay says why.
  func need(_ need: Need) async {
    let first = state.withLock { $0.asked.insert(need).inserted }
    if first { await parts.screen.needs(need) }
  }

  static func declined(_ answer: ConfirmAnswer) -> String {
    switch answer {
    case .confirmed: "confirmed"
    case .cancelled: "cancelled_by_user: the user didn't approve it, so nothing was done; don't try again unless asked"
    case .timedOut: "timed_out: no answer in 60 s, so nothing was done"
    }
  }
}

nonisolated extension SosiaToolHost: SessionHost {
  var hasSavedGuide: Bool { task?.research?.saved == true }
  func end() async {
    // One that ended without a word leaves its tabs to the conductor.
    if let task, !parts.openedTabs.isTidying(task.job) { parts.openedTabs.handOver(task.job) }
    await sleep()
  }
}
