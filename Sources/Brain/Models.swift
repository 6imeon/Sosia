import Foundation

// Models, efforts and plan usage, whoever makes the model (plan 47).

/// How long a model thinks before it answers, from least to most.
public enum Effort: String, Sendable, CaseIterable, Codable {
  case low, medium, high, xhigh, max
}

/// A model a connection offers (docs/research/model-list.md).
public struct ModelInfo: Sendable, Equatable, Codable {
  /// A full model id, never an alias.
  public var value: String
  public var label: String
  public var description: String
  /// The efforts the model takes. Empty when it has no effort setting: then none is sent.
  public var efforts: [Effort]

  public init(value: String, label: String, description: String = "", efforts: [Effort] = []) {
    self.value = value
    self.label = label
    self.description = description
    self.efforts = efforts
  }

  /// The effort to send for the saved one: itself if the model takes it, else the model's nearest level, the lower
  /// on a tie. Nil when the model has no effort setting.
  public func effort(nearest saved: Effort) -> Effort? {
    if efforts.contains(saved) { return saved }
    let order = Effort.allCases
    func rank(_ effort: Effort) -> Int { order.firstIndex(of: effort) ?? 0 }
    return efforts.min { a, b in
      let (da, db) = (abs(rank(a) - rank(saved)), abs(rank(b) - rank(saved)))
      return da != db ? da < db : rank(a) < rank(b)
    }
  }
}

/// A model list that didn't load, by its HTTP status.
public struct ModelListFailure: Error, Equatable {
  public let status: Int
  public init(status: Int) { self.status = status }
}

/// How much of one of a plan's limits is used.
public struct UsageWindow: Sendable, Equatable, Codable {
  /// How long the window lasts: 300 for five hours, 10,080 for a week.
  public var minutes: Int
  /// 0–1.
  public var used: Double
  public var resetsAt: Date?

  public init(minutes: Int, used: Double, resetsAt: Date? = nil) {
    self.minutes = minutes
    self.used = used
    self.resetsAt = resetsAt
  }

  /// Its length in a word, for "your weekly limit": "5-hour", "daily", "weekly", "monthly".
  public var name: String {
    let hour = 60
    let day = 24 * hour
    switch minutes {
    case ..<day: return "\(max(1, minutes / hour))-hour"
    case day: return "daily"
    case 7 * day: return "weekly"
    case (28 * day)...(31 * day): return "monthly"
    default: return "\(minutes / day)-day"
    }
  }
}

/// A plan's usage after a request.
public struct PlanUsage: Sendable, Equatable {
  public enum Status: String, Sendable {
    case allowed
    case warning = "allowed_warning"
    case rejected
    case unknown
  }

  public var status: Status
  /// The provider's id for the limit the status is about.
  public var window: String?
  /// That limit's name for a sentence: "session", "weekly".
  public var windowWords: String
  public var resetsAt: Date?
  /// Every limit the provider reported, shortest first.
  public var windows: [UsageWindow]

  public init(
    status: Status, window: String? = nil, words: String = "usage", resetsAt: Date? = nil,
    windows: [UsageWindow] = []
  ) {
    self.status = status
    self.window = window
    self.windowWords = words
    self.resetsAt = resetsAt
    self.windows = windows
  }

  /// The most used of the limits, 0–1.
  public var highest: Double { windows.map(\.used).max() ?? 0 }
}
