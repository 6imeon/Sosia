import ApplicationServices
import Dispatch

/// Owns every `AXUIElement` (docs/research/eyes-hands-safety.md §1.6). Accessibility calls are synchronous IPC that
/// can block for the messaging timeout, so they all run on this actor's own serial queue, never the main thread.
/// `AXUIElement` isn't `Sendable`: elements stay in here, and callers work on them inside `run`.
///
/// It keeps the elements of the latest two snapshots by id. An id from before those is stale. A control still there keeps its id
/// from one snapshot to the next, so a window that hasn't changed reads the same (plan 100).
public actor AXService {
  public struct Entry {
    public let element: AXUIElement
    public let node: UINode
    public let app: AppInfo
  }

  private let queue = DispatchSerialQueue(label: "app.sosia.ax", qos: .userInitiated)
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  private var entries: [Int: Entry] = [:]
  /// The ids of the snapshots kept, newest last.
  private var kept: [Set<Int>] = []
  private var nextIndex = 1
  /// Controls held past their snapshot, to be put back as they were (plan 77).
  private var heldElements: [Int: AXUIElement] = [:]
  private var lastHeld = 0

  /// Browsers' tabs, each with a number that no other ever gets (plan 109), by the browser's process.
  private var tabs: [pid_t: [AXUIElement: Int]] = [:]
  public private(set) var newestTab = 0

  public init() {}

  /// Runs `body` on the accessibility queue, with the service isolated: elements can be used freely inside.
  public func run<T: Sendable, E: Error>(_ body: @Sendable (isolated AXService) throws(E) -> T) throws(E) -> T {
    try body(self)
  }

  // MARK: Snapshots

  /// The first index for a new snapshot's ids. `keep` then gives each control the id it had, when it had one.
  public func nextID() -> ElementID { ElementID(nextIndex) }

  /// Keeps one snapshot's elements and gives its nodes with their ids. Drops the snapshot before the previous one. A control
  /// that is in one still kept has the id it had there, unless it now says it is something else, as a list's reused row does.
  @discardableResult
  public func keep(_ snapshot: [(element: AXUIElement, node: UINode)], app: AppInfo) -> [UINode] {
    var known: [Key: Int] = [:]
    for (index, entry) in entries where entry.app.pid == app.pid { known[Key(entry)] = index }
    var used: Set<Int> = []
    let nodes = snapshot.map { item in
      var node = item.node
      let key = Key(element: item.element, role: node.axRole, label: node.label)
      if let index = known[key], !used.contains(index) {
        node.id = ElementID(index)
      } else {
        node.id = ElementID(nextIndex)
        nextIndex += 1
      }
      used.insert(node.id.index)
      return node
    }
    for (item, node) in zip(snapshot, nodes) {
      entries[node.id.index] = Entry(element: item.element, node: node, app: app)
    }
    kept.append(used)
    while kept.count > 2 { forget(kept.removeFirst()) }
    return nodes
  }

  private struct Key: Hashable {
    let element: AXUIElement
    let role: String
    let label: String?
    init(element: AXUIElement, role: String, label: String?) {
      (self.element, self.role, self.label) = (element, role, label)
    }
    init(_ entry: Entry) { self.init(element: entry.element, role: entry.node.axRole, label: entry.node.label) }
  }

  /// Lets go of a snapshot's elements that no other snapshot has.
  private func forget(_ ids: Set<Int>) {
    for index in ids where !kept.contains(where: { $0.contains(index) }) { entries[index] = nil }
  }

  /// Forgets the latest snapshot's elements: a walk that is being taken again, so the snapshot before it stays.
  public func discardLatest() {
    if let latest = kept.popLast() { forget(latest) }
  }

  /// The element for `id`, if it is from the latest two snapshots and still answers.
  public func entry(_ id: ElementID) throws(AXFailure) -> Entry {
    guard let entry = entries[id.index] else { throw .staleID }
    var role: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(entry.element, kAXRoleAttribute as CFString, &role)
    if result == .invalidUIElement { throw .staleID }
    return entry
  }

  /// The latest node kept for `id`, without asking the app.
  public func node(_ id: ElementID) -> UINode? { entries[id.index]?.node }

  /// Holds a control until it is let go. The same control has the same number.
  public func hold(_ element: AXUIElement) -> Int {
    if let key = heldElements.first(where: { CFEqual($0.value, element) })?.key { return key }
    lastHeld += 1
    heldElements[lastHeld] = element
    return lastHeld
  }

  public func held(_ key: Int) -> AXUIElement? { heldElements[key] }
  public func letGo(_ keys: [Int]) { for key in keys { heldElements[key] = nil } }

  /// The tab's number: the same for as long as it is there.
  public func number(ofTab element: AXUIElement, in pid: pid_t) -> Int {
    if let number = tabs[pid]?[element] { return number }
    newestTab += 1
    tabs[pid, default: [:]][element] = newestTab
    return newestTab
  }

  public func tab(_ number: Int, in pid: pid_t) -> AXUIElement? { tabs[pid]?.first { $0.value == number }?.key }

  /// Forgets the tabs that aren't among these and `isGone` says are closed. One that is only missing from this reading keeps
  /// its number, or it would count as new at the next.
  public func forgetTabs(besides present: Set<Int>, in pid: pid_t, isGone: (AXUIElement) -> Bool) {
    tabs[pid] = tabs[pid]?.filter { present.contains($0.value) || !isGone($0.key) }
  }

  /// Forgets every element of the snapshots; ids start again from e1. Called when Sosia sleeps.
  public func reset() {
    entries = [:]
    kept = []
    nextIndex = 1
  }
}
