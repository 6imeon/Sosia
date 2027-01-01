import WidgetFacts

/// One thing Sosia can do, as its handbook has it (plan 95). Its name is how the model asks to see it.
nonisolated enum HelpTopic: String, CaseIterable, Sendable {
  // Talking
  case wake, stop, mute, typing, name, voice, onlyMyVoice = "only_my_voice", replies, captions, sleep, carryOn =
    "carry_on"
  // Your screen and apps
  case explain, operate, point, teach, appGuides = "app_guides", diagrams, pictures, undo, tabs, music, pace, screens,
    hiddenApps =
    "hidden_apps"
  // Quick answers: a topic for each kind of widget
  case weather, news, money, trip, flight, fares, location, written, timer, list, time, mac, day, cardSize = "card_size"
  // While you work
  case backgroundTasks = "background_tasks", codingAgents = "coding_agents", agentSessions = "agent_sessions",
    inOtherWords = "in_other_words", review, presenting, watching,
    projectsFolder = "projects_folder", jobsAtOnce = "jobs_at_once", codingNotices = "coding_notices", standingOrders =
    "standing_orders", messages
  // Your things
  case home, cameras, connectors, reminders, findFiles = "find_files", shortcuts, scripts
  // Memory
  case notebook, routines, diary
  // Sosia itself
  case approvals, setup, permissions, model, usage, privacy, colour, startAtLogin = "start_at_login", hints, recordings,
    version,
    hotkeys
}

nonisolated extension HelpTopic {
  /// The kind of widget it is about. They share their names.
  var widget: WidgetKind? { WidgetKind(rawValue: rawValue) }

  var group: HelpGroup {
    switch self {
    case .wake, .stop, .mute, .typing, .name, .voice, .onlyMyVoice, .replies, .captions, .sleep, .carryOn: .talking
    case .explain, .operate, .point, .teach, .appGuides, .diagrams, .pictures, .undo, .tabs, .music, .pace, .screens,
      .hiddenApps:
      .screen
    case .weather, .news, .money, .trip, .flight, .fares, .location, .written, .timer, .list, .time, .mac, .day,
      .cardSize:
      .answers
    case .backgroundTasks, .codingAgents, .agentSessions, .inOtherWords, .review, .presenting, .watching,
      .projectsFolder, .jobsAtOnce,
      .codingNotices,
      .standingOrders,
      .messages:
      .work
    case .home, .cameras, .connectors, .reminders, .findFiles, .shortcuts, .scripts: .things
    case .notebook, .routines, .diary: .memory
    case .approvals, .setup, .permissions, .model, .usage, .privacy, .colour, .startAtLogin, .hints, .recordings,
      .version,
      .hotkeys:
      .sosia
    }
  }
}

nonisolated enum HelpGroup: String, CaseIterable, Sendable {
  case talking = "Talking"
  case screen = "Your screen and apps"
  case answers = "Quick answers"
  case work = "While you work"
  case things = "Your things"
  case memory = "Memory"
  case sosia = "Sosia itself"
}

nonisolated struct HelpEntry: Sendable {
  let topic: HelpTopic
  let title: String
  /// What it is, and how to do it, in a sentence or two.
  let what: String
  /// Things to say to get it.
  var say: [String] = []
  var place: HelpPlace?
  /// Other rows of that tab it speaks for, by their names there. Each can be shown too.
  var rows: [String] = []
  /// Other words people use for it, for finding it only.
  var words = ""
  var limits: String?

  var group: HelpGroup { topic.group }

  /// The place of one of its rows, or its own.
  func place(ofRow name: String?) -> HelpPlace? {
    guard let name, let row = rows.first(where: { $0.lowercased() == name.lowercased() }) else { return place }
    guard case .settings(let tab, _) = place else { return place }
    return .settings(tab, .row(row))
  }
}
