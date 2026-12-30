import AXKit
import CoreGraphics
import Testing

@testable import Eyes

/// A tree in memory, standing in for an app.
final class FakeNode {
  var raw: RawNode
  var children: [FakeNode]
  var titleText: String?
  var total: Int?

  init(_ raw: RawNode, _ children: [FakeNode] = [], titleText: String? = nil, total: Int? = nil) {
    self.raw = raw
    self.children = children
    self.titleText = titleText
    self.total = total
  }
}

struct FakeSource: NodeSource {
  func read(_ node: FakeNode) -> RawNode { node.raw }
  func children(of node: FakeNode, raw: RawNode, limit: Int) -> (nodes: [FakeNode], total: Int?) {
    (Array(node.children.prefix(limit)), node.total ?? (node.children.count > limit ? node.children.count : nil))
  }
  func titleElementText(of node: FakeNode) -> String? { node.titleText }
}

private func node(
  _ role: String, _ title: String? = nil, frame: CGRect = CGRect(x: 10, y: 10, width: 50, height: 20),
  subrole: String? = nil, value: String? = nil, identifier: String? = nil, focused: Bool? = nil,
  enabled: Bool? = nil, hidden: Bool? = nil, children: [FakeNode] = []
) -> FakeNode {
  FakeNode(
    RawNode(
      axRole: role, axSubrole: subrole, title: title, value: value, identifier: identifier, frame: frame,
      enabled: enabled, focused: focused, hidden: hidden), children)
}

private let window = CGRect(x: 0, y: 0, width: 800, height: 600)

private func walk(_ root: FakeNode, limits: SnapshotLimits = SnapshotLimits(), first: Int = 1) -> WalkResult<FakeNode> {
  var walker = SnapshotWalker(source: FakeSource(), firstID: ElementID(first), clip: window)
  walker.limits = limits
  walker.isRisky = { $0.label == "Delete" }
  return walker.walk(root)
}

private let display = DisplayInfo(number: 1, id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))

private func render(_ result: WalkResult<FakeNode>) -> [String] {
  result.nodes.map { SnapshotFormatter.line($0, display: display) }
}

/// No password field may be missed: not sure is as good as no (plan 106).
@Suite struct SecretSearchTests {
  private let secret = CGRect(x: 100, y: 200, width: 200, height: 30)

  private func field(_ frame: CGRect) -> FakeNode { node("AXTextField", frame: frame, subrole: "AXSecureTextField") }
  private func search(_ root: FakeNode, nodes: Int = 6_000, children: Int = 1_000) -> SecretSearch<FakeSource>.Found? {
    SecretSearch(source: FakeSource(), nodes: nodes, children: children, time: .seconds(5)).all(in: root, seen: window)
  }

  @Test func itFindsThoseThatShow() {
    let below = CGRect(x: 0, y: 900, width: 800, height: 400)
    let page = node(
      "AXWebArea", frame: CGRect(x: 0, y: 0, width: 800, height: 3_000),
      children: [
        node("AXGroup", frame: .zero, children: [field(secret)]),
        node("AXGroup", frame: below, children: (0..<50).map { _ in field(below) }),
      ])
    let found = search(node("AXWindow", frame: window, children: [page]), nodes: 10)
    #expect(found == .init(frames: [secret], hasPage: true))
  }

  @Test func whenItCantBeSureItSaysSo() {
    let many = node("AXWindow", frame: window, children: (0..<40).map { _ in node("AXButton") })
    #expect(search(many) == .init())
    #expect(search(many, nodes: 20) == nil)
    #expect(search(many, children: 20) == nil)
    let nowhere = FakeNode(RawNode(axRole: "AXTextField", axSubrole: "AXSecureTextField"))
    #expect(search(node("AXWindow", frame: window, children: [nowhere])) == nil)
  }
}

@Suite struct PageFrameTests {
  private let page = CGRect(x: 0, y: 120, width: 1_200, height: 700)

  @Test func whatTheBrowserDrawsOverAPageIsLeftOut() {
    // Above it, touching: as it is.
    let tabs = CGRect(x: 0, y: 0, width: 1_200, height: 120)
    #expect(PageFrame.clear(page, of: [tabs]) == page)
    // The page goes on under the bars, and under a list at the side.
    let under = CGRect(x: 0, y: 0, width: 1_200, height: 820)
    let bookmark = CGRect(x: 40, y: 90, width: 80, height: 24)
    #expect(PageFrame.clear(under, of: [CGRect(x: 0, y: 0, width: 1_200, height: 88), bookmark])?.minY == 114)
    #expect(PageFrame.clear(under, of: [CGRect(x: 0, y: 0, width: 240, height: 820)])?.minX == 240)
    #expect(PageFrame.clear(under, of: [CGRect(x: 960, y: 0, width: 240, height: 820)])?.maxX == 960)
    // Whole points, never a part of one more. A screen to the left of or above the main one counts below zero.
    let half = CGRect(x: -1_920.5, y: -300.5, width: 1_200, height: 700)
    #expect(PageFrame.clear(half, of: []) == CGRect(x: -1_920, y: -300, width: 1_199, height: 699))
    // Something far down isn't a bar, and what holds the page isn't over it.
    #expect(PageFrame.clear(page, of: [CGRect(x: 500, y: 500, width: 90, height: 30), under]) == page)
    #expect(PageFrame.clear(CGRect(x: 0, y: 0, width: 150, height: 700), of: []) == nil)
  }

  @Test func aBrowsersOwnPageIsntOfTheWeb() {
    for own in ["chrome://bookmarks-side-panel.top-chrome/", "devtools://devtools/x.html", nil] {
      #expect(!PageFrame.isOnTheWeb(own))
    }
    for page in ["https://tide.app/", "http://localhost:5173/", "file:///a.html"] {
      #expect(PageFrame.isOnTheWeb(page))
    }
  }

  @Test func pagesAndControlsAreFoundWithoutGoingIntoAPage() throws {
    let inside = node("AXButton", "On the page", frame: CGRect(x: 0, y: 200, width: 50, height: 20))
    let window = node(
      "AXWindow",
      children: [
        node("AXToolbar", frame: CGRect(x: 0, y: 40, width: 900, height: 40)),
        node("AXGroup", children: [node("AXWebArea", "A page", children: [inside])]),
      ])
    let found = try #require(PageLook(source: FakeSource()).all(in: window))
    #expect(found.pages.count == 1 && found.bars == [CGRect(x: 0, y: 40, width: 900, height: 40)])
    #expect(PageLook(source: FakeSource(), nodes: 2).all(in: window) == nil)
  }
}

@Suite struct PageSearchTests {
  /// A browser full of tabs, and a page whose zoom is on its last button.
  private func browser(tabs: Int) -> FakeNode {
    node(
      "AXWindow", frame: window,
      children: [
        node(
          "AXGroup",
          children: stride(from: 0, to: tabs, by: 40).map { first in
            node("AXTabGroup", children: (first..<first + 40).map { node("AXRadioButton", "Tab \($0)") })
          }),
        node(
          "AXGroup",
          children: [
            node(
              "AXWebArea",
              children: (0..<30).map { node("AXButton", "Tool \($0)") } + [
                node("AXStaticText", value: "50%"), node("AXGroup", children: [node("AXPopUpButton", "Zoom: 90%")]),
                node("AXButton", "Help"), node("AXTextField", subrole: "AXSecureTextField", value: "12%"),
              ])
          ]),
      ])
  }

  @Test func thePagesLastLabelIsFoundPastAnyNumberOfTabs() throws {
    let root = browser(tabs: 400)
    let look = walk(root)
    #expect(look.cut && !look.nodes.contains { $0.label == "Zoom: 90%" })
    let search = PageSearch(source: FakeSource())
    let page = try #require(search.page(in: root))
    #expect(search.last(in: page) { $0.hasSuffix("%") } == "Zoom: 90%")
    #expect(search.last(in: page) { $0 == "Tab 3" } == nil)
  }

  @Test func aWindowWithNoPageHasNone() {
    #expect(PageSearch(source: FakeSource()).page(in: node("AXWindow", children: [node("AXButton", "OK")])) == nil)
  }
}

struct SnapshotWalkerTests {
  @Test func emptyContainersAreFlattened() {
    let tree = node(
      "AXWindow", "Mail", frame: window,
      children: [
        node(
          "AXGroup", frame: window,
          children: [node("AXScrollArea", frame: window, children: [node("AXButton", "Reply")])])
      ])
    #expect(render(walk(tree)) == ["e1 window \"Mail\" [0,0,800,600]", " e2 button \"Reply\" [10,10,50,20]"])
  }

  @Test func labelledGroupsStay() {
    let tree = node(
      "AXWindow", "W", frame: window, children: [node("AXGroup", "Toolbar", children: [node("AXButton", "Reply")])])
    #expect(render(walk(tree)).count == 3)
  }

  @Test func hiddenZeroSizedAndOffWindowElementsAreSkipped() {
    let tree = node(
      "AXWindow", "W", frame: window,
      children: [
        node("AXButton", "Hidden", hidden: true),
        node("AXButton", "Zero", frame: CGRect(x: 10, y: 10, width: 0, height: 20)),
        node("AXButton", "Outside", frame: CGRect(x: 900, y: 10, width: 50, height: 20)),
        node("AXButton", "Shown"),
      ])
    #expect(walk(tree).nodes.map(\.label) == ["W", "Shown"])
  }

  @Test func decorationAndWindowButtonsAreDropped() {
    let tree = node(
      "AXWindow", "W", frame: window,
      children: [
        node("AXScrollBar"), node("AXSplitter"), node("AXImage"), node("AXImage", "Avatar"),
        node("AXButton", subrole: "AXCloseButton"), node("AXButton", "Send"),
      ])
    #expect(walk(tree).nodes.map(\.label) == ["W", "Avatar", "Send"])
  }

  @Test func staticTextRepeatingItsParentsLabelIsDropped() {
    let tree = node(
      "AXWindow", "W", frame: window,
      children: [
        node("AXButton", "Reply", children: [node("AXStaticText", value: "Reply")]),
        node("AXStaticText", value: "Hello"),
      ])
    #expect(
      render(walk(tree)) == [
        "e1 window \"W\" [0,0,800,600]", " e2 button \"Reply\" [10,10,50,20]", " e3 text \"Hello\" [10,10,50,20]",
      ])
  }

  @Test func fieldsShowTheirValueAndFlags() {
    let tree = node(
      "AXWindow", "W", frame: window,
      children: [
        node("AXTextField", "Search", subrole: "AXSearchField", value: "", focused: true),
        node("AXCheckBox", "Remember me", value: "1"),
        node("AXButton", "Delete", identifier: "fx.delete"),
        node("AXButton", "Later", enabled: false),
        node("AXTextField", "Password", subrole: "AXSecureTextField", value: "hunter2"),
      ])
    #expect(
      render(walk(tree)).dropFirst() == [
        " e2 textfield/search \"Search\" =\"\" [10,10,50,20] focused",
        " e3 checkbox \"Remember me\" =on [10,10,50,20]",
        " e4 button \"Delete\" [10,10,50,20] risk",
        " e5 button \"Later\" [10,10,50,20] disabled",
        " e6 textfield/secure \"Password\" =<secure> [10,10,50,20] secure",
      ])
  }

  @Test func aSecureFieldsValueIsNeverShown() {
    let tree = node("AXWindow", "W", frame: window, children: [node("AXSecureTextField", "PIN", value: "1234")])
    let result = walk(tree)
    #expect(result.nodes[1].value == nil)
    #expect(!render(result).joined().contains("1234"))
  }

  @Test func aFieldWithoutALabelBorrowsItsTitleElements() {
    let field = FakeNode(
      RawNode(axRole: "AXTextField", value: "Sam", frame: CGRect(x: 1, y: 1, width: 9, height: 9)), titleText: "To:")
    let tree = node("AXWindow", "W", frame: window, children: [field])
    #expect(walk(tree).nodes[1].label == "To:")
  }

  @Test func longTextIsCutWithACount() {
    let long = String(repeating: "a", count: 75)
    let tree = node("AXWindow", "W", frame: window, children: [node("AXTextArea", "Body", value: long)])
    #expect(walk(tree).nodes[1].value == String(repeating: "a", count: 60) + "…(+15)")
  }

  @Test func aFieldsValueCantStartALineOfItsOwn() {
    let value = "a\rb\u{2028}c\u{2029}d\r\ne\nf"
    let tree = node("AXWindow", "W", frame: window, children: [node("AXTextArea", "Body", value: value)])
    #expect(walk(tree).nodes[1].value == "a b c d e f")
  }

  @Test func bigListsShowTheirSize() {
    let rows = (0..<60).map { node("AXRow", "Row \($0)") }
    let table = FakeNode(RawNode(axRole: "AXTable", title: "Messages", frame: window), rows, total: 1834)
    let tree = node("AXWindow", "W", frame: window, children: [table])
    let result = walk(tree)
    #expect(result.nodes[1].note == "rows=1834 shown=50")
    #expect(result.hasUnread)
    #expect(result.nodes.count == 52)
  }

  /// Words out of view, or cut short, may still be there (plan 70).
  @Test func whatWasntReadIsKnown() {
    let out = CGRect(x: window.maxX + 50, y: window.minY, width: 80, height: 20)
    #expect(!walk(node("AXWindow", "W", frame: window, children: [node("AXButton", "Send")])).hasUnread)
    #expect(walk(node("AXWindow", "W", frame: window, children: [node("AXButton", "Send", frame: out)])).hasUnread)
    let long = node("AXButton", String(repeating: "word ", count: 40))
    #expect(walk(node("AXWindow", "W", frame: window, children: [long])).hasUnread)
  }

  @Test func theLineCapCutsTheWalk() {
    var limits = SnapshotLimits()
    limits.lines = 5
    let tree = node("AXWindow", "W", frame: window, children: (0..<20).map { node("AXButton", "B\($0)") })
    let result = walk(tree, limits: limits)
    #expect(result.nodes.count == 5)
    #expect(result.cut)
  }

  @Test func aPanelAtTheEndOfALongPageIsFoundByAStep() {
    let rows = (0..<60).map { row in
      node("AXGroup", "Row \(row)", children: (0..<6).map { node("AXButton", "Shift \(row).\($0)") })
    }
    let panel = node("AXButton", "Assign Maya")
    let page = node("AXWindow", "W", frame: window, children: rows + [panel])
    #expect(walk(page).cut)
    let whole = walk(page, limits: .whole)
    #expect(!whole.cut && !whole.partial)
    #expect(whole.nodes.last?.label == "Assign Maya")
  }

  @Test func theNodeCapMarksItPartial() {
    var limits = SnapshotLimits()
    limits.nodes = 10
    let tree = node("AXWindow", "W", frame: window, children: (0..<20).map { node("AXButton", "B\($0)") })
    let result = walk(tree, limits: limits)
    #expect(result.partial)
    #expect(result.seen == 11)
  }

  @Test func theDepthCapStopsDeepTrees() {
    var limits = SnapshotLimits()
    limits.depth = 3
    var leaf = node("AXButton", "Deep")
    for level in 0..<6 { leaf = node("AXGroup", "G\(level)", children: [leaf]) }
    let result = walk(node("AXWindow", "W", frame: window, children: [leaf]), limits: limits)
    #expect(result.nodes.count == 4)
  }

  @Test func idsCarryOnFromTheFirst() {
    let tree = node("AXWindow", "W", frame: window, children: [node("AXButton", "A")])
    let result = walk(tree, first: 40)
    #expect(result.nodes.map(\.id) == [ElementID(40), ElementID(41)])
    #expect(result.elements.count == 2)
  }
}

struct SnapshotFormatterTests {
  @Test func theHeaderNamesTheAppDisplayAndCounts() {
    let snapshot = UISnapshot(
      app: AppInfo(pid: 1, bundleID: "com.apple.mail", name: "Mail"), display: display, scope: .window,
      nodes: [
        UINode(
          id: ElementID(1), axRole: "AXWindow", label: "Inbox", frame: CGRect(x: 0, y: 33, width: 1512, height: 949))
      ],
      seen: 412, elapsed: .milliseconds(41))
    let lines = snapshot.render().split(separator: "\n")
    #expect(lines[0] == "app Mail (com.apple.mail) · window · display 1 1512x982 @1.0 · 412 seen, 1 shown")
    #expect(lines[1] == "e1 window \"Inbox\" [0,33,1512,949]")
  }

  @Test func framesAreInModelSpace() {
    let wide = DisplayInfo(number: 2, id: 2, frame: CGRect(x: -2560, y: -1440, width: 2560, height: 1440))
    let line = SnapshotFormatter.line(
      UINode(
        id: ElementID(3), axRole: "AXButton", label: "OK", frame: CGRect(x: -1280, y: -720, width: 100, height: 50)),
      display: wide)
    #expect(line == "e3 button \"OK\" [784,441,61,31]")
  }

  @Test func quotesAreEscaped() {
    #expect(SnapshotFormatter.quote(#"Say "hi" \ bye"#) == #""Say \"hi\" \\ bye""#)
  }

  @Test func aClickLandsOnTheSmallestElementUnderIt() {
    let nodes = [
      UINode(id: ElementID(1), axRole: "AXWindow", frame: CGRect(x: 0, y: 0, width: 800, height: 600)),
      UINode(id: ElementID(2), axRole: "AXGroup", frame: CGRect(x: 100, y: 100, width: 300, height: 200), depth: 1),
      UINode(id: ElementID(3), axRole: "AXButton", frame: CGRect(x: 120, y: 120, width: 80, height: 30), depth: 2),
      UINode(id: ElementID(4), axRole: "AXButton", depth: 2),
    ]
    let snapshot = UISnapshot(
      app: AppInfo(pid: 1, bundleID: nil, name: "App"), display: display, scope: .window, nodes: nodes, seen: 4)
    #expect(snapshot.innermostNode(at: CGPoint(x: 150, y: 130))?.id == ElementID(3))
    #expect(snapshot.innermostNode(at: CGPoint(x: 350, y: 250))?.id == ElementID(2))
    #expect(snapshot.innermostNode(at: CGPoint(x: 700, y: 500))?.id == ElementID(1))
    #expect(snapshot.innermostNode(at: CGPoint(x: 900, y: 500)) == nil)
  }

  @Test func onATieTheDeeperElementWins() {
    let frame = CGRect(x: 10, y: 10, width: 50, height: 20)
    let nodes = [
      UINode(id: ElementID(1), axRole: "AXGroup", frame: frame, depth: 1),
      UINode(id: ElementID(2), axRole: "AXButton", frame: frame, depth: 2),
    ]
    let snapshot = UISnapshot(
      app: AppInfo(pid: 1, bundleID: nil, name: "App"), display: display, scope: .window, nodes: nodes, seen: 2)
    #expect(snapshot.innermostNode(at: CGPoint(x: 20, y: 20))?.id == ElementID(2))
  }

  @Test func rolesAreNamedTheSameFromRawRoles() {
    #expect(SnapshotFormatter.role("AXCheckBox", subrole: nil) == "checkbox")
    #expect(SnapshotFormatter.role("AXTextField", subrole: "AXSearchField") == "textfield/search")
    #expect(SnapshotFormatter.role("AXSecureTextField", subrole: nil) == "textfield/secure")
    #expect(SnapshotFormatter.role("AXButton", subrole: "AXUnknown") == "button")
  }

  @Test func aThinTreeAsksForAFrame() {
    let app = AppInfo(pid: 1, bundleID: nil, name: "Game")
    let thin = UISnapshot(app: app, display: display, scope: .window, nodes: [], seen: 3)
    #expect(thin.isThin)
    #expect(thin.render().contains("nothing readable"))
  }
}
