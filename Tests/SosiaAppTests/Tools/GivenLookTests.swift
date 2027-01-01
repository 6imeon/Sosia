import AXKit
import Brain
import CoreGraphics
import Eyes
import Testing

@testable import SosiaApp

/// What a look at the window tells the model, when it has seen it before (plan 100).
@MainActor
@Suite struct GivenLookTests {
  private nonisolated static func look(_ label: String, after time: Duration = .milliseconds(20)) -> UISnapshot {
    let display = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1_000, height: 800))
    return UISnapshot(
      app: AppInfo(pid: 1, bundleID: "com.apple.mail", name: "Mail"), display: display, scope: .window,
      nodes: [UINode(id: ElementID(1), axRole: "AXButton", label: label)], seen: 1, elapsed: time)
  }

  @Test func anUnchangedWindowIsOneLineAfterAStepAndWholeWhenAskedFor() {
    let host = HostRig(answer: .confirmed).host
    #expect(host.tellLook(Self.look("Send"), afterStep: true).contains("Send"))
    // Read in another time, it is still the same window.
    #expect(host.tellLook(Self.look("Send", after: .milliseconds(90)), afterStep: true) == SosiaToolHost.sameLook)
    #expect(host.tellLook(Self.look("Send"), afterStep: false).contains("Send"))
    #expect(host.tellLook(Self.look("Sent"), afterStep: true).contains("Sent"))
  }

  /// The model may never have got the look of a step that was cut, so the next is told whole.
  @Test func aCutReplyMakesTheNextLookWhole() async {
    let host = HostRig(answer: .confirmed).host
    _ = host.tellLook(Self.look("Send"), afterStep: true)
    host.replyCut()
    // The step that was cut ends late.
    _ = host.tellLook(Self.look("Send"), afterStep: true)
    _ = await host.newTurn()
    #expect(host.tellLook(Self.look("Send"), afterStep: true).contains("Send"))
    #expect(host.tellLook(Self.look("Send"), afterStep: true) == SosiaToolHost.sameLook)
  }

  /// A news story the owner opened (plan 114) isn't given with whatever they say next.
  @Test func aStorysPageIsKnownByItsAddress() {
    func page(_ address: String?, in app: String = "com.google.Chrome") -> UISnapshot {
      let display = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1_000, height: 800))
      let bar = UINode(
        id: ElementID(1), axRole: "AXTextField", label: "Address", value: address,
        frame: CGRect(x: 100, y: 10, width: 500, height: 30))
      let web = UINode(
        id: ElementID(2), axRole: "AXWebArea", label: "Otters are back",
        frame: CGRect(x: 0, y: 100, width: 1_000, height: 700))
      return UISnapshot(
        app: AppInfo(pid: 1, bundleID: app, name: "App"), display: display, scope: .window, nodes: [bar, web], seen: 2,
        elapsed: .zero)
    }
    let sites: Set = ["bbc.co.uk", "bbc.com"]
    #expect(SosiaToolHost.isStory(page("bbc.com/news/articles/1"), on: sites))
    #expect(SosiaToolHost.isStory(page("https://www.bbc.co.uk/news"), on: sites))
    #expect(SosiaToolHost.isStory(page(nil), on: sites), "an address that can't be read may be one")
    #expect(!SosiaToolHost.isStory(page("notbbc.com/a"), on: sites))
    #expect(!SosiaToolHost.isStory(page("bbc.com"), on: []))
    #expect(!SosiaToolHost.isStory(page(nil, in: "com.apple.Notes"), on: sites))
  }

  @Test func onlyAStepWithALookAfterItIsFollowed() async {
    let host = HostRig(answer: .confirmed).host
    // A brain that doesn't say what comes keeps every look.
    #expect(await !host.isFollowedByLook())
    let reply = ReplyAhead(calls: [("0", "click"), ("1", "type"), ("2", "plan")])
    let answers = await ReplyAhead.$place.withValue(reply.place("0")) { await host.isFollowedByLook() }
    let last = await ReplyAhead.$place.withValue(reply.place("1")) { await host.isFollowedByLook() }
    #expect(answers && !last)
  }

  /// A story's page turn may carry the story's `say`: it still turns the page, and other strays are still refused.
  @Test func aStraySayIsLeftOut() {
    let given: JSONValue = ["keys": "pagedown", "because": "user", "say": "Once."]
    #expect(
      SosiaToolHost.withoutStraySay(given, known: ["keys", "because"]) == ["keys": "pagedown", "because": "user"])
    #expect(SosiaToolHost.withoutStraySay(given, known: ["say"]) == given)
    #expect(SosiaToolHost.withoutStraySay(["other": 1], known: ["keys"]) == ["other": 1])
  }

  /// The model hears that its `say` wasn't said.
  @Test func aStraySayIsToldToTheModel() async {
    let rig = HostRig(answer: .confirmed)
    let result = await rig.call("task", ["action": "stop", "id": "t9", "say": "Once."])
    #expect(result.content.contains(.text(SosiaToolHost.sayLeftOut)))
  }

  /// The log keeps the kind of fault, never what an argument held.
  @Test func aRefusalInTheLogHoldsNoValue() {
    #expect(throws: ToolArgs.Bad.self) { try ToolArgs(["secret plan": 1], known: ["keys"]) }
    do { _ = try ToolArgs(["secret plan": 1], known: ["keys"]) } catch {
      #expect(error.words.contains("secret plan") && error.logged?.contains("secret") == false)
    }
  }

  private nonisolated static func window(_ value: String) -> UISnapshot {
    var look = look("Send")
    look.nodes = (1...40).map {
      UINode(id: ElementID($0), axRole: "AXButton", label: "Button \($0)", value: $0 == 7 ? value : nil)
    }
    return look
  }

  /// A step that changes little is told in a few lines, and the whole window comes again before long.
  @Test func onlyWhatChangedIsToldAfterAStepAndTheWholeNowAndThen() {
    let host = HostRig(answer: .confirmed).host
    #expect(host.tellLook(Self.window("0"), afterStep: true).contains("Button 40"))
    for step in 1...SosiaToolHost.mostChanges {
      let told = host.tellLook(Self.window("\(step)"), afterStep: true)
      #expect(told.hasPrefix(SosiaToolHost.changedLook) && told.contains("e7 button \"Button 7\" =\(step)"))
      #expect(!told.contains("Button 40"))
    }
    #expect(host.tellLook(Self.window("a"), afterStep: true).contains("Button 40"))
    #expect(!host.tellLook(Self.window("b"), afterStep: true).contains("Button 40"))
    // Asked for, it is whole.
    #expect(host.tellLook(Self.window("c"), afterStep: false).contains("Button 40"))
    // The model never got the last one.
    host.replyCut()
    #expect(host.tellLook(Self.window("d"), afterStep: true).contains("Button 40"))
  }

  /// `do` explains the steps; `routine` takes the same ones, and says nothing twice.
  @Test func routineTakesTheStepsOfDoWithoutTellingThemAgain() throws {
    func steps(_ tool: String) throws -> JSONValue {
      try #require(ToolSchemas.all.first { $0.name == tool }?.inputSchema["properties"]?["steps"]?["items"])
    }
    let (told, bare) = (try steps("do"), try steps("routine"))
    #expect(told["properties"]?.object?.keys.sorted() == bare["properties"]?.object?.keys.sorted())
    #expect(told["required"] == bare["required"])
    #expect(bare["properties"]?["do"]?["enum"] == told["properties"]?["do"]?["enum"])
    #expect(told.line.contains("description") && !bare.line.contains("description"))
  }
}
