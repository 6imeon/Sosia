import CryptoKit
import Foundation
import Network
import SystemConfiguration

/// Where the owner's Home Assistant is (plan 82).
nonisolated enum HomeAddress {
  static let port = 8123

  /// "192.168.1.5", "homeassistant.local:8123" or a whole address, made into one Sosia may use. Plain http only at home.
  static func url(_ typed: String) -> URL? {
    var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
    let hasScheme = text.contains("://")
    if !hasScheme { text = "http://" + text }
    guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
      ["http", "https"].contains(scheme), let host = parts.host?.lowercased(), !host.isEmpty, parts.user == nil,
      parts.password == nil
    else { return nil }
    if !hasScheme, !isAtHome(host) { parts.scheme = "https" } else { parts.scheme = scheme }
    if !hasScheme, parts.port == nil, isAtHome(host) { parts.port = port }
    guard parts.scheme == "https" || isAtHome(host) else { return nil }
    (parts.host, parts.path, parts.query, parts.fragment) = (host, "", nil, nil)
    return parts.url
  }

  static func isThisMac(_ host: String) -> Bool { host == "localhost" || host.hasPrefix("127.") || host == "::1" }

  /// This Mac, a name only the home network knows, or an address kept for home networks.
  static func isAtHome(_ host: String) -> Bool {
    let host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
    if host == "localhost" || host.hasSuffix(".local") { return true }
    if let four = IPv4Address(host) {
      let bytes = [UInt8](four.rawValue)
      return switch (bytes[0], bytes[1]) {
      case (127, _), (10, _), (192, 168), (169, 254): true
      case (172, 16...31): true
      default: false
      }
    }
    if let six = IPv6Address(host) {
      let bytes = [UInt8](six.rawValue)
      return six.isLoopback || six.isLinkLocal || bytes[0] & 0xFE == 0xFC
    }
    return !host.contains(".") && !host.contains(":")
  }
}

/// Which network the Mac is on: macOS's own mark for its router. Only a hash of it is kept, and it is never sent.
nonisolated enum HomeNetwork {
  static func marks() -> Set<String> {
    let store = SCDynamicStoreCreate(nil, "app.sosia" as CFString, nil, nil)
    let all = SCDynamicStoreCopyMultiple(store, nil, ["State:/Network/Service/[^/]+/IPv4"] as CFArray)
    return marks(of: (all as? [String: [String: Any]] ?? [:]).values.compactMap { $0["NetworkSignature"] as? String })
  }

  /// One without the router's own number says nothing: many networks have the same address for theirs.
  static func marks(of signatures: [String]) -> Set<String> {
    Set(
      signatures.filter { $0.contains("RouterHardwareAddress=") }.map { signature in
        SHA256.hash(data: Data(signature.utf8)).prefix(12).map { String($0, radix: 16) }.joined(separator: ".")
      })
  }
}

/// Looks for a Home Assistant on the home network, which tells of itself there. macOS asks the owner first.
@MainActor
final class HomeFinder {
  struct Found: Equatable, Identifiable {
    var name: String
    var url: URL
    var id: String { url.absoluteString }
  }

  private var browser: NWBrowser?

  func start(_ found: @escaping @MainActor ([Found]) -> Void) {
    stop()
    let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_home-assistant._tcp", domain: nil), using: .tcp)
    browser.browseResultsChangedHandler = { results, _ in
      let all = results.compactMap(Self.read).sorted { $0.name < $1.name }
      Task { @MainActor in found(all) }
    }
    browser.start(queue: .main)
    self.browser = browser
  }

  func stop() {
    browser?.cancel()
    browser = nil
  }

  private nonisolated static func read(_ result: NWBrowser.Result) -> Found? {
    guard case .bonjour(let record) = result.metadata, case .service(let service, _, _, _) = result.endpoint else {
      return nil
    }
    return found(record.dictionary, named: service)
  }

  /// Only one at home: what a stranger on the network says of itself must not send the owner elsewhere.
  nonisolated static func found(_ record: [String: String], named service: String) -> Found? {
    let said = [record["internal_url"], record["base_url"]].compactMap { $0 }.first { !$0.isEmpty }
    guard let url = said.flatMap(HomeAddress.url), let host = url.host(), HomeAddress.isAtHome(host) else { return nil }
    return Found(name: HomeThing.plain(record["location_name"] ?? service), url: url)
  }
}
