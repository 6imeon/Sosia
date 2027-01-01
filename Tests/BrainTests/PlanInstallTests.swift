import Foundation
import Synchronization
import Testing

@testable import Brain

/// A plan's program from its maker's installer, and its sign-in, with pretend ones in an empty home folder (plan 124).
@Suite struct PlanInstallTests {
  private let home = FileManager.default.temporaryDirectory.appending(
    path: "sosia-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
  private var parent: [String: String] { ["HOME": home.path, "USER": "me", "ANTHROPIC_API_KEY": "secret"] }

  init() throws { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }

  private func installer(_ environment: [String: String] = [:]) throws -> PlanInstall {
    PlanInstall(
      script: try #require(URL(string: "https://example.com/install.sh")), shell: "/bin/sh", environment: environment,
      arrivesIn: "arriving", about: "")
  }

  private func read(_ name: String) -> String? { try? String(contentsOf: home.appending(path: name), encoding: .utf8) }

  @Test func itRunsWithItsOwnSettingsAndNoKeys() async throws {
    let isDone = try await installer(["QUIET": "1"]).run(
      parent: parent,
      fetch: { _ in
        Data(
          "#!/bin/sh\nread answer\nprintf '%s|%s|%s|%s' \"$QUIET\" \"$USER\" \"$ANTHROPIC_API_KEY\" \"$PATH\" > \"$HOME/out\"\n"
            .utf8)
      }, progress: { _ in })
    #expect(isDone)
    #expect(read("out") == "1|me||/usr/bin:/bin:/usr/sbin:/sbin")
  }

  @Test func oneThatFailsOrIsNoScriptSaysSo() async throws {
    for text in ["#!/bin/sh\nexit 3\n", "<html>Not in your country</html>"] {
      #expect(try await installer().run(parent: parent, fetch: { _ in Data(text.utf8) }, progress: { _ in }) == false)
    }
    #expect(try await installer().run(parent: parent, fetch: { _ in nil }, progress: { _ in }) == false)
  }

  @Test func itTellsHowMuchHasCome() async throws {
    let most = Mutex<Int64>(0)
    let isDone = try await installer().run(
      parent: parent,
      fetch: { _ in
        Data("#!/bin/sh\nmkdir \"$HOME/arriving\"\nhead -c 5000 /dev/zero > \"$HOME/arriving/it\"\nsleep 2\n".utf8)
      }, progress: { size in most.withLock { $0 = max($0, size) } })
    #expect(isDone && most.withLock { $0 } == 5000)
  }

  @Test func givenUpItStopsWithAllItStartedAndLeavesNoHalves() async throws {
    let installer = try installer()
    let folder = home.appending(path: "arriving")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let old = folder.appending(path: "old")
    try Data("theirs".utf8).write(to: old)
    try FileManager.default.setAttributes([.modificationDate: Date() - 60], ofItemAtPath: old.path)
    let task = Task { [parent] in
      await installer.run(
        parent: parent,
        fetch: { _ in
          Data(
            "#!/bin/sh\necho half > \"$HOME/arriving/new\"\ntouch \"$HOME/began\"\n(sleep 2; touch \"$HOME/late\") & wait\n"
              .utf8)
        },
        progress: { _ in })
    }
    while read("began") == nil { try await Task.sleep(for: .milliseconds(10)) }
    task.cancel()
    #expect(await task.value == false)
    try await Task.sleep(for: .milliseconds(2_300))
    #expect(read("late") == nil && read("arriving/new") == nil && read("arriving/old") == "theirs")
  }

  // MARK: Signing in

  /// A `claude` that is signed in once `auth login` has run, unless it fails.
  private func program(fails: Bool = false) throws -> String {
    let file = home.appending(path: "claude")
    try """
    #!/bin/sh
    case "$1 $2" in
      "auth login") echo "$@|$ANTHROPIC_API_KEY" > "$HOME/asked"; \(fails ? "exit 1" : "touch \"$HOME/in\"") ;;
      "auth status") [ -f "$HOME/in" ] && echo '{"loggedIn": true}' || echo '{"loggedIn": false}' ;;
    esac
    """.write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    return file.path
  }

  @Test func theProgramSignsInByItself() async throws {
    #expect(await ClaudeCli.logIn(try program(), parent: parent))
    #expect(read("asked") == "auth login --claudeai|\n")
  }

  @Test func aSignInThatFailsSaysSo() async throws {
    #expect(await ClaudeCli.logIn(try program(fails: true), parent: parent) == false)
    #expect(await ClaudeCli.logIn(nil, parent: parent) == false)
  }

  @Test func eachPlanCanBeInstalledFromItsMaker() {
    for connection in Connections.all where connection.payment == .plan {
      #expect(connection.installer?.script.scheme == "https" && connection.programPage != nil, "\(connection.name)")
    }
  }
}
