import Foundation

/// The models the owner's API key offers, from `GET /v1/models` (docs/research/model-list.md §2).
public enum ModelList {
  /// Fetches one page: the URL to get, with the key. Returns the status and the body.
  public typealias Get = @Sendable (_ url: URL, _ key: String) async throws -> (status: Int, body: Data)

  /// More pages than this means something is wrong: the API returns up to 1000 models a page.
  static let pageLimit = 5

  public struct Failure: Error, Equatable {
    public let status: Int
  }

  /// Every model the key offers that Sosia's request can use, newest first as the API lists them. Throws on a
  /// network failure or an HTTP error.
  public static func fetch(key: String, get: Get = live) async throws -> [PlanModel] {
    var models: [PlanModel] = []
    var after: String?
    for _ in 0..<pageLimit {
      guard let url = url(after: after) else { throw URLError(.badURL) }
      let (status, body) = try await get(url, key)
      guard (200..<300).contains(status) else { throw Failure(status: status) }
      guard let page = JSONValue.parse(String(decoding: body, as: UTF8.self)) else {
        throw URLError(.cannotParseResponse)
      }
      models += parse(page["data"]?.array ?? [])
      guard page["has_more"]?.bool == true, let last = page["last_id"]?.string else { break }
      after = last
    }
    return models
  }

  static func url(after: String?) -> URL? {
    var components = URLComponents(string: "https://api.anthropic.com/v1/models")
    components?.queryItems =
      [URLQueryItem(name: "limit", value: "1000")] + (after.map { [URLQueryItem(name: "after_id", value: $0)] } ?? [])
    return components?.url
  }

  /// The models Sosia's request can use: Sosia sends screenshots and adaptive thinking, so a model needs both.
  /// Efforts come from `capabilities.effort`; a deprecated model says when it retires.
  static func parse(_ rows: [JSONValue]) -> [PlanModel] {
    var out: [PlanModel] = []
    for row in rows {
      guard let id = row["id"]?.string, ClaudeCli.isFullModelID(id), !out.contains(where: { $0.value == id }),
        row["lifecycle"]?.string != "retired"
      else { continue }
      let capabilities = row["capabilities"]
      guard capabilities?["image_input"]?["supported"]?.bool == true,
        capabilities?["thinking"]?["types"]?["adaptive"]?["supported"]?.bool == true
      else { continue }
      let effort = capabilities?["effort"]
      let efforts =
        effort?["supported"]?.bool == true
        ? ClaudeCli.Effort.allCases.filter { effort?[$0.rawValue]?["supported"]?.bool == true } : []
      let name = row["display_name"]?.string ?? ""
      var label = name.isEmpty ? id : name
      if row["lifecycle"]?.string == "deprecated" { label += retiring(row["retires_at"]?.string) }
      out.append(PlanModel(value: id, label: label, efforts: efforts))
    }
    return out
  }

  /// ", retires 22 Jan 2027", or ", retiring" when the date is missing or unreadable.
  static func retiring(_ date: String?) -> String {
    guard let date, let when = ISO8601DateFormatter().date(from: date) ?? dayFormatter.date(from: date) else {
      return ", retiring"
    }
    return ", retires " + shownFormatter.string(from: when)
  }

  /// Both in UTC, so a retirement at midnight shows on its own day wherever the Mac is.
  private static let dayFormatter = utcFormatter("yyyy-MM-dd", locale: "en_US_POSIX")
  private static let shownFormatter = utcFormatter("d MMM yyyy", locale: "en_GB")

  private static func utcFormatter(_ format: String, locale: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: locale)
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = format
    return formatter
  }

  /// The real fetch, over the brain's ephemeral session settings: no cache, no cookies.
  public static let live: Get = { url, key in
    var request = URLRequest(url: url)
    request.setValue(MessagesRequest.apiVersion, forHTTPHeaderField: "anthropic-version")
    request.setValue(key, forHTTPHeaderField: "x-api-key")
    let (data, response) = try await session.data(for: request)
    return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
  }

  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.timeoutIntervalForRequest = 20
    return URLSession(configuration: configuration)
  }()
}
