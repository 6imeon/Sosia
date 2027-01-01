import Foundation
import os

/// Fetches one small answer from a service a widget uses. Tests pass their own.
public typealias Fetch = @Sendable (URL) async throws -> Data

/// Why a widget couldn't be made. The words are for the owner.
public struct WidgetTrouble: Error, Equatable {
  public let words: String
  public init(_ words: String) { self.words = words }
}

public enum WebFetch {
  /// For one request. The weather takes two the first time, so at most twice this.
  static let limit: TimeInterval = 4
  /// The largest answer any of the services sends is well under this.
  static let sizeLimit = 2_000_000

  /// No cookies, nothing kept on disk, and only Sosia's name (Transitous also gets the version and Sosia's page). A key of
  /// the owner's goes only with the request it is for. Always in English, as macOS would otherwise add the owner's
  /// languages. One session, so the next question to the same service finds the connection open.
  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    configuration.timeoutIntervalForRequest = limit
    configuration.timeoutIntervalForResource = limit
    configuration.httpAdditionalHeaders = [
      "User-Agent": "Sosia", "Accept": "application/json", "Accept-Language": "en",
    ]
    return URLSession(configuration: configuration, delegate: StaysPut(), delegateQueue: nil)
  }()

  private static let log = Logger(subsystem: "app.sosia", category: "widgets")

  public static let live: Fetch = { try await get($0) }

  /// A news feed (plan 114). Whose it is can say what the owner reads, so it isn't logged.
  public static let feed: Fetch = {
    try await get($0, accept: "application/rss+xml, application/xml, text/xml", isPrivate: true)
  }

  /// `key`: the owner's own, for a service that asks for one. `isPrivate`: a failure is logged without whose it was.
  static func get(
    _ url: URL, key: (header: String, value: String)? = nil, accept: String? = nil,
    isPrivate: Bool = false
  ) async throws -> Data {
    guard url.scheme == "https" else { throw URLError(.unsupportedURL) }
    var request = URLRequest(url: url)
    // Its rules ask each app to say how to reach its maker (plan 58). The owner is told so before turning it on.
    if url.host() == Transitous.host { request.setValue(Transitous.agent, forHTTPHeaderField: "User-Agent") }
    if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
    if let key { request.setValue(key.value, forHTTPHeaderField: key.header) }
    let (data, response) = try await session.data(for: request)
    guard let response = response as? HTTPURLResponse, data.count < sizeLimit else {
      throw URLError(.badServerResponse)
    }
    guard response.statusCode == 200 else {
      // Only who and what: the address can hold a place.
      let who = isPrivate ? "a private address" : url.host() ?? ""
      log.error("\(who, privacy: .public) answered \(response.statusCode, privacy: .public)")
      switch response.statusCode {
      case 404: throw URLError(.resourceUnavailable)
      case 401, 403: throw URLError(.userAuthenticationRequired)
      default: throw URLError(.badServerResponse)
      }
    }
    return data
  }

  /// What the owner agreed to send goes to the service named and nowhere else, so a redirect isn't followed.
  private final class StaysPut: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
  }

  /// `base` is always written in the code; `path` may hold numbers and ids.
  static func url(_ base: StaticString, path: String = "", _ items: [(String, String)] = []) throws -> URL {
    var parts = URLComponents(string: "\(base)" + path)
    if !items.isEmpty { parts?.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) } }
    guard let url = parts?.url else { throw URLError(.badURL) }
    return url
  }
}
