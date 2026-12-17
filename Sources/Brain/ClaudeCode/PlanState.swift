// Adapted from Lathe: shell/Sources/LatheCore/ClaudePlanState.swift (`PlanWords`, `PlanSignIn`, `PlanModel`).
// What Claude Code reports about the owner's plan, and what Sosia says about it. Changes from Lathe:
// - usage is read from the CLI's `rate_limit_event` instead of relay headers (docs/research/claude-code-brain.md
//   §5), so `PlanModel.applyLimits` (which needs the relay's per-model limits) is not ported;
// - a sign-in failure is recognised by the `authentication_failed` code only, not by searching the CLI's text;
// - the reset time is spoken as "at 21:30" or "on Sat 26 Sep at 08:00".
import Foundation

/// The plan's usage, from one `rate_limit_event`.
public struct PlanUsage: Sendable, Equatable {
  public enum Status: String, Sendable {
    case allowed
    case warning = "allowed_warning"
    case rejected
    case unknown
  }

  public var status: Status
  /// `five_hour`, `seven_day`, `seven_day_opus`, `seven_day_sonnet` or `overage`.
  public var window: String?
  public var resetsAt: Date?
  /// 0–1, when the CLI reports it.
  public var sessionUtilization: Double?
  public var weeklyUtilization: Double?

  public init(
    status: Status, window: String? = nil, resetsAt: Date? = nil, sessionUtilization: Double? = nil,
    weeklyUtilization: Double? = nil
  ) {
    self.status = status
    self.window = window
    self.resetsAt = resetsAt
    self.sessionUtilization = sessionUtilization
    self.weeklyUtilization = weeklyUtilization
  }

  /// From a `rate_limit_event` line. Nil if it isn't one.
  public init?(event: JSONValue) {
    guard event["type"]?.string == "rate_limit_event", let info = event["rate_limit_info"] else { return nil }
    status = info["status"]?.string.flatMap(Status.init(rawValue:)) ?? .unknown
    window = info["rateLimitType"]?.string
    resetsAt = info["resetsAt"]?.number.map { Date(timeIntervalSince1970: $0) }
    sessionUtilization = info["unifiedWindows"]?["five_hour"]?["utilization"]?.number
    weeklyUtilization = info["unifiedWindows"]?["seven_day"]?["utilization"]?.number
  }

  /// The window's name for a sentence.
  public var windowWords: String {
    switch window {
    case "five_hour": "session"
    case "seven_day": "weekly"
    case "seven_day_opus": "weekly Opus"
    case "seven_day_sonnet": "weekly Sonnet"
    case "overage": "extra usage"
    default: "usage"
    }
  }
}

/// `claude auth status --json`, reduced to signed in or not, and the plan's kind. The email and organisation are
/// never read.
public struct PlanSignIn: Sendable, Equatable {
  public var signedIn: Bool
  public var plan: String?

  /// Anything that isn't the expected JSON reads as signed out.
  public init(statusOutput: String) {
    let json = JSONValue.parse(statusOutput)
    signedIn = json?["loggedIn"]?.bool == true
    plan = json?["subscriptionType"]?.string.flatMap {
      $0.range(of: "^[A-Za-z0-9_-]{1,32}$", options: .regularExpression) != nil ? $0 : nil
    }
  }

  public init(signedIn: Bool, plan: String? = nil) {
    self.signedIn = signedIn
    self.plan = plan
  }
}

/// A model the plan offers, from the `models` rows of the CLI's `initialize` answer.
public struct PlanModel: Sendable, Equatable {
  public var value: String
  public var label: String
  public var description: String
  public var efforts: [ClaudeCli.Effort]

  public init(value: String, label: String, description: String = "", efforts: [ClaudeCli.Effort] = []) {
    self.value = value
    self.label = label
    self.description = description
    self.efforts = efforts
  }

  /// The handshake's rows as a settings list. `default` is dropped when another row resolves to the same model; a
  /// `default` naming a model no other row has is kept under that model's id.
  public static func fromHandshake(_ rows: [JSONValue]) -> [PlanModel] {
    func resolved(_ row: JSONValue) -> String {
      let named = row["resolvedModel"]?.string ?? ""
      return named.isEmpty ? (row["value"]?.string ?? "") : named
    }
    var out: [PlanModel] = []
    for row in rows {
      var value = (row["value"]?.string ?? "").trimmingCharacters(in: .whitespaces)
      guard value.range(of: #"^[A-Za-z0-9._\[\]-]{1,100}$"#, options: .regularExpression) != nil else { continue }
      if value == "default" {
        let target = resolved(row)
        let listed = rows.contains { other in other["value"]?.string != "default" && resolved(other) == target }
        if target.isEmpty || listed { continue }
        value = target
      }
      if out.contains(where: { $0.value == value }) { continue }
      let efforts = (row["supportedEffortLevels"]?.array ?? []).compactMap {
        $0.string.flatMap(ClaudeCli.Effort.init(rawValue:))
      }
      let label = row["displayName"]?.string ?? ""
      out.append(
        PlanModel(
          value: value, label: label.isEmpty ? value : label, description: row["description"]?.string ?? "",
          efforts: efforts))
    }
    return out
  }
}

/// What Sosia says when the brain can't go on. Short, because it is spoken (research §5.2).
public enum PlanWords {
  public static let missing = "I can't reach Claude. Claude Code isn't installed on this Mac."
  public static let signedOut =
    "Claude Code isn't signed in. Open Terminal and run claude auth login, then try again."
  public static let crashed = "Claude stopped unexpectedly. Please say that again and I'll start it afresh."
  public static let notStarting = "Claude didn't start in time. Please try again."
  public static let notAModelID = "The model setting must be a full model name, such as claude-opus-5-5."

  public static func tooOld(_ version: String) -> String {
    "Claude Code \(version) needs an update before I can use it. Run claude update in Terminal."
  }

  /// A used-up plan window. Never retried: the window resets in hours.
  public static func limit(_ usage: PlanUsage?, timeZone: TimeZone = .current) -> String {
    let window = usage?.windowWords ?? "usage"
    guard let reset = usage?.resetsAt else { return "Your Claude plan's \(window) limit is used up." }
    return "Your Claude plan's \(window) limit is used up. It resets \(resetWords(reset, timeZone: timeZone))."
  }

  /// "at 21:30" today, otherwise "on Sat 26 Sep at 08:00".
  static func resetWords(_ date: Date, now: Date = Date(), timeZone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_GB")
    formatter.timeZone = timeZone
    formatter.dateFormat = "HH:mm"
    let time = formatter.string(from: date)
    if calendar.isDate(date, inSameDayAs: now) { return "at \(time)" }
    formatter.dateFormat = "EEE d MMM"
    return "on \(formatter.string(from: date)) at \(time)"
  }

  /// Why a turn failed, from the assistant's `error` code and text. Never echoes the CLI's text at length.
  public static func failure(code: String?, usage: PlanUsage?) -> String {
    switch code {
    case "authentication_failed": return signedOut
    case "rate_limit": return limit(usage)
    case "billing_error": return "Claude Code reported a billing problem with your plan."
    default:
      if usage?.status == .rejected { return limit(usage) }
      return "Claude couldn't answer that. Please try again."
    }
  }
}
