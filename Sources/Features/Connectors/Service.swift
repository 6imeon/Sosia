import Brain
import Foundation

/// A service Sosia is ready for (plan 85): where it is, what to say about it, and which of its tools only look. The words are
/// what the window shows.
nonisolated struct Service: Equatable, Sendable, Identifiable {
  /// What one of its tools does, by Sosia's own list. A service's own word for it isn't trusted.
  enum Doing: Equatable, Sendable {
    case look
    case change
    /// Deletes, shares, or isn't on the list: always asks.
    case other
  }

  /// A row of the window: what, and in a few words how.
  struct May: Equatable, Sendable {
    var title: String
    var detail: String
  }

  /// How the owner lets Sosia in.
  enum Way: Equatable, Sendable {
    /// In the browser, back to this Mac. Sosia registers itself there on the spot.
    case browser
    /// A code typed on the service's page, for one that takes only apps it knows.
    case code(client: String, start: URL, token: URL, scope: String)
  }

  var id: String
  var name: String
  var line: String
  var says: [String]
  var looks: May
  var changes: May
  var others: May
  /// What the owner should know before connecting.
  var need: String
  var url: URL
  var way: Way
  var privacy: URL
  /// Where on the service's side the owner sees Sosia, and can end it.
  var leave: String
  /// Names, with * for the rest of one: only where the first word says that it looks.
  var lookTools: [String]
  /// Names in full: one the service adds later asks.
  var changeTools: [String]
  /// These first: they ask whatever the other two lists say.
  var otherTools: [String]
  /// The one of its looks that says what the thing with an `id` is called.
  var nameTool: String?

  func doing(_ tool: String, with sent: JSONValue = [:]) -> Doing {
    func has(_ list: [String]) -> Bool { list.contains { Self.fits(tool, $0) } }
    if has(otherTools) { return .other }
    if has(lookTools) { return .look }
    return has(changeTools) && !Self.goesFurther(sent) ? .change : .other
  }

  /// A change can also give something to somebody, share it or take it away, by what is sent with it.
  static func goesFurther(_ sent: JSONValue, named name: String = "") -> Bool {
    if let object = sent.object { return object.contains { goesFurther($0.value, named: $0.key) } }
    if let list = sent.array { return list.contains { goesFurther($0, named: name) } }
    // Empty, or a plain "no": nothing of the kind is asked for.
    let isGiven = sent.bool ?? sent.string.map { !$0.isEmpty } ?? (sent != .null)
    let isFurther = name.contains(
      /(?i)assign|responsible|delegat|share|sharing|invit|attendee|member|collaborat|reviewer|subscri|permission|public|trash|archiv|delet|remov|replace_?content/
    )
    let isOrder =
      name.contains(/(?i)^(command|action|method|operation|type|mode)$/)
      && sent.string?.contains(/(?i)delet|trash|archiv|remov|replace_content$|share|invit|merge/) == true
    return isGiven && isFurther || isOrder
  }

  private static func fits(_ tool: String, _ pattern: String) -> Bool {
    pattern.hasSuffix("*") ? tool.hasPrefix(pattern.dropLast()) : tool == pattern
  }

  static func with(_ id: String?) -> Service? { all.first { $0.id == id } }
  static func named(_ name: String) -> Service? { all.first { isSame($0.name, name) } }

  /// Two names that sound the same.
  static func isSame(_ one: String, _ other: String) -> Bool {
    one.compare(other, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
  }

  /// In the window's order.
  static let all: [Service] = [notion, todoist, linear, github, granola, evernote]

  /// An address written here, so it can't fail to be one.
  private static func page(_ text: StaticString) -> URL { URL(string: "\(text)")! }

  static let notion = Service(
    id: "notion", name: "Notion", line: "Pages, notes and databases",
    says: [
      "Add oat milk to my shopping list", "What did we decide about the office move?", "Start a page for Friday’s trip",
    ],
    looks: May(title: "Look things up", detail: "Search, and read pages and databases"),
    changes: May(title: "Add and change", detail: "Make pages, edit them, comment"),
    others: May(title: "Delete and invite", detail: "Pages to the bin, events with other people"),
    need: "Works on every Notion plan, but not for guests. Sosia can reach what you can in the workspace you pick.",
    url: page("https://mcp.notion.com/mcp"), way: .browser,
    privacy: page("https://www.notion.so/notion/Privacy-Policy-3468d120cf614d4c9014c09f6adc9091"),
    leave: "Notion’s Settings → Connections",
    lookTools: [
      "notion-search", "notion-ai-search", "notion-connector-search", "notion-fetch", "notion-get-*", "notion-list-*",
      "notion-query-*", "notion-calendar-list-*",
    ],
    changeTools: [
      "notion-create-pages", "notion-update-page", "notion-move-pages", "notion-duplicate-page",
      "notion-create-database", "notion-update-data-source", "notion-create-view", "notion-update-view",
      "notion-create-comment",
    ], otherTools: ["notion-delete-*"], nameTool: "notion-fetch")

  static let todoist = Service(
    id: "todoist", name: "Todoist", line: "Tasks, projects and reminders",
    says: ["What’s due today?", "Remind me to call the dentist on Tuesday", "Tick off the gym"],
    looks: May(title: "Look things up", detail: "Read tasks, projects and what you’ve finished"),
    changes: May(title: "Add and change", detail: "Add tasks, move them, tick them off"),
    others: May(title: "Delete and hand over", detail: "Delete, archive, or give a task to somebody"),
    need: "Works on the free plan. You can pick read-only when you sign in.",
    url: page("https://ai.todoist.net/mcp"), way: .browser, privacy: page("https://www.todoist.com/privacy"),
    leave: "Todoist’s Settings → Integrations",
    lookTools: [
      "find-*", "get-*", "search", "fetch", "fetch-object", "user-info", "list-workspaces", "view-attachment",
    ],
    changeTools: [
      "add-tasks", "add-projects", "add-sections", "add-labels", "add-comments", "add-filters", "add-reminders",
      "update-tasks", "update-projects", "update-sections", "update-labels", "update-comments", "update-filters",
      "update-reminders", "complete-tasks", "uncomplete-tasks", "reschedule-tasks", "reorder-objects", "project-move",
    ], otherTools: ["delete-*"])

  static let linear = Service(
    id: "linear", name: "Linear", line: "Issues, projects and cycles",
    says: ["What’s on my plate this week?", "File a bug: the map card won’t drag", "Move the login bug to done"],
    looks: May(title: "Look things up", detail: "Read issues, projects and comments"),
    changes: May(title: "Add and change", detail: "File issues, update them, comment"),
    others: May(title: "Delete", detail: "Anything Linear lets it remove"),
    need: "You pick the teams when you sign in, and can make it read-only.",
    url: page("https://mcp.linear.app/mcp"), way: .browser, privacy: page("https://linear.app/privacy"),
    leave: "Linear’s Settings → Security & access",
    lookTools: ["list_*", "get_*", "search_*"],
    changeTools: [
      "save_issue", "create_issue", "update_issue", "save_comment", "create_comment", "save_project", "create_project",
      "update_project", "save_document", "create_document", "update_document", "save_milestone", "create_milestone",
      "update_milestone", "create_issue_label",
    ],
    otherTools: ["delete_*"])

  static let granola = Service(
    id: "granola", name: "Granola", line: "Notes from your meetings",
    says: [
      "What did I promise in Monday’s meeting?", "Who was on the call with the designers?",
      "Sum up this week’s meetings",
    ],
    looks: May(title: "Look things up", detail: "Search and read your meeting notes"),
    changes: May(title: "Add and change", detail: "Edit notes and folders, on a paid plan"),
    others: May(title: "Share", detail: "Send a meeting to somebody"),
    need: "Granola’s free plan reaches back 30 days and leaves out transcripts.",
    url: page("https://mcp.granola.ai/mcp"), way: .browser,
    privacy: page("https://docs.granola.ai/help-center/policies/privacy-policy"), leave: "Granola’s settings",
    lookTools: ["search_*", "get_*", "list_*"],
    changeTools: [
      "create_folder", "update_folder", "update_note", "update_meeting_note", "add_note_to_folder",
      "remove_note_from_folder", "generate_summary",
      "create_meeting_note_from_transcript",
    ], otherTools: ["share_*"])

  static let evernote = Service(
    id: "evernote", name: "Evernote", line: "Notes, notebooks and tasks",
    says: ["Find the recipe with the chestnuts", "Make a note of what we just said", "Which tasks are still open?"],
    looks: May(title: "Look things up", detail: "Search and read notes and tasks"),
    changes: May(title: "Add and change", detail: "Write notes, edit them, move them"),
    others: May(title: "Delete", detail: "Notes to the bin, and tasks"),
    need: "Evernote is still trying this out, and it may need a paid plan.",
    url: page("https://mcp.evernote.com/mcp"), way: .browser, privacy: page("https://evernote.com/privacy/policy"),
    leave: "Evernote’s account settings",
    lookTools: ["search_*", "semantic_search", "get_*"],
    changeTools: [
      "create_note", "edit_note", "restore_note", "move_notes", "move_notebook", "update_note_tags", "create_notebook",
      "rename_notebook", "create_tag", "edit_tag", "create_task", "update_task",
    ], otherTools: ["delete_*"])

  static let github = Service(
    id: "github", name: "GitHub", line: "Repositories, issues and pull requests",
    says: [
      "Which pull requests need me?", "Open an issue about the broken link", "What changed in the last release?",
    ],
    looks: May(title: "Look things up", detail: "Read code, issues and pull requests"),
    changes: May(title: "Add and change", detail: "Open issues, comment, start pull requests"),
    others: May(title: "Merge, delete and more", detail: "Merging, files, branches, new repositories"),
    need: "GitHub gives you a short code to type on its page. Sosia can reach the repositories you can. "
      + "Repositories that belong to a company may need its admin to approve Sosia first.",
    url: page("https://api.githubcopilot.com/mcp/"),
    way: .code(
      // The name GitHub knows Sosia by: public, not a secret.
      client: "Ov23li3mdF9NFuD0rVFf", start: page("https://github.com/login/device/code"),
      token: page("https://github.com/login/oauth/access_token"), scope: "repo read:org"),
    privacy: page("https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement"),
    leave: "GitHub’s Settings → Applications",
    lookTools: ["get_*", "list_*", "search_*", "issue_read", "pull_request_read"],
    changeTools: [
      "issue_write", "sub_issue_write", "add_issue_comment", "add_comment_to_pending_review",
      "add_reply_to_pull_request_comment", "create_pull_request", "update_pull_request",
    ],
    otherTools: ["delete_*", "merge_*"])
}
