import ApplicationServices
import Dispatch

/// Owns every `AXUIElement` (docs/research/eyes-hands-safety.md §1.6). Accessibility calls are synchronous IPC that
/// can block for the messaging timeout, so they all run on this actor's own serial queue, never the main thread.
/// `AXUIElement` isn't `Sendable`: elements stay in here, and callers work on them inside `run`.
///
/// It keeps the elements of the latest two snapshots by id. An id from before those is stale.
public actor AXService {
  public struct Entry {
    public let element: AXUIElement
    public let node: UINode
    public let app: AppInfo
  }

  private let queue = DispatchSerialQueue(label: "app.sosia.ax", qos: .userInitiated)
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  private var entries: [Int: Entry] = [:]
  /// Index ranges of the snapshots kept, newest last.
  private var kept: [Range<Int>] = []
  private var nextIndex = 1

  public init() {}

  /// Runs `body` on the accessibility queue, with the service isolated: elements can be used freely inside.
  public func run<T: Sendable, E: Error>(_ body: @Sendable (isolated AXService) throws(E) -> T) throws(E) -> T {
    try body(self)
  }

  // MARK: Snapshots

  /// The first index for a new snapshot's ids.
  public func nextID() -> ElementID { ElementID(nextIndex) }

  /// Keeps one snapshot's elements, whose ids run on from `nextID()`. Drops the snapshot before the previous one.
  public func keep(_ snapshot: [(element: AXUIElement, node: UINode)], app: AppInfo) {
    let start = nextIndex
    for item in snapshot { entries[item.node.id.index] = Entry(element: item.element, node: item.node, app: app) }
    nextIndex = max(nextIndex, (snapshot.map(\.node.id.index).max() ?? start - 1) + 1)
    kept.append(start..<nextIndex)
    while kept.count > 2 {
      for index in kept.removeFirst() { entries[index] = nil }
    }
  }

  /// Forgets the latest snapshot's elements: a walk that is being taken again, so the snapshot before it stays.
  public func discardLatest() {
    guard let latest = kept.popLast() else { return }
    for index in latest { entries[index] = nil }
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

  /// Forgets every element; ids start again from e1. Called when Sosia sleeps.
  public func reset() {
    entries = [:]
    kept = []
    nextIndex = 1
  }
}
