import AXKit
import AppKit
import Foundation
import Hands

/// Where what is being reviewed is made (plan 107): the folder of the program that serves a site on this Mac, of a page in a
/// file, or of an app that was built somewhere. Only ever a proposal: the owner sees it before anything is sent there.
nonisolated enum ReviewSource {
  static func folder(of address: String?, app: AppInfo) async -> URL? {
    if let parts = address.flatMap(URLComponents.init(string:)) {
      if parts.scheme?.lowercased() == "file" { return URL(filePath: parts.path).deletingLastPathComponent() }
      guard let port = port(parts) else { return nil }
      return await server(at: port)
    }
    guard let bundle = NSRunningApplication(processIdentifier: app.pid)?.bundleURL else { return nil }
    let folder = bundle.deletingLastPathComponent()
    // One that is installed says nothing of where it was made.
    return ["/Applications", "/System"].contains { folder.path.hasPrefix($0) } ? nil : folder
  }

  /// Of a page this Mac serves to itself.
  static func port(_ parts: URLComponents) -> Int? {
    guard let host = parts.host?.lowercased(), let scheme = parts.scheme?.lowercased(),
      ["localhost", "127.0.0.1", "0.0.0.0", "[::1]", "::1"].contains(host) || host.hasSuffix(".localhost")
    else { return nil }
    return parts.port ?? ["http": 80, "https": 443][scheme]
  }

  /// The folder the program that listens there was started in.
  static func server(at port: Int) async -> URL? {
    guard (1...65_535).contains(port),
      let found = await list(["-a", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fp"], "p").first, let pid = Int(found),
      let folder = await list(["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"], "n").first, folder.hasPrefix("/"),
      folder != "/"
    else { return nil }
    return URL(filePath: folder, directoryHint: .isDirectory)
  }

  /// The fields of one kind that `lsof` gives. It sees the owner's own programs only.
  private static func list(_ words: [String], _ field: Character) async -> [String] {
    let said = try? await ChildRun.run(
      "/usr/sbin/lsof", ["-nP"] + words, limit: .seconds(3), isStopped: { Task.isCancelled })
    return (said?.text ?? "").split(separator: "\n").filter { $0.first == field }.map { String($0.dropFirst()) }
  }

  /// The repository a folder is in, inside the owner's home but never all of it, nor in what programs keep there.
  static func repository(round folder: URL, home: URL = .homeDirectory) -> URL? {
    var here = folder.standardizedFileURL
    let home = home.standardizedFileURL.path
    guard here.path.hasPrefix(home + "/") else { return nil }
    let inside = here.path.dropFirst(home.count + 1).split(separator: "/")
    guard inside.first != "Library", !inside.contains(where: { $0.hasPrefix(".") }) else { return nil }
    while here.path.count > home.count {
      if FileManager.default.fileExists(atPath: here.appending(path: ".git").path) { return here }
      here.deleteLastPathComponent()
      here = here.standardizedFileURL
    }
    return nil
  }

  /// The innermost of these a folder is in, or is.
  static func innermost<T>(_ folder: URL, of all: [T], at place: (T) -> URL) -> T? {
    let path = folder.standardizedFileURL.path + "/"
    return all.filter { path.hasPrefix(place($0).standardizedFileURL.path + "/") }
      .max { place($0).standardizedFileURL.path.count < place($1).standardizedFileURL.path.count }
  }
}
