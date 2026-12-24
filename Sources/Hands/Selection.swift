import AXKit
import ApplicationServices

extension Hands {
  /// The most of a selection that is read.
  public static let selectionLimit = 2_000

  /// The text the owner has selected in `app` (plan 72), from its focused field or, in a browser, its page. Nil with
  /// nothing selected, in a password field, or when the app doesn't say. Never by ⌘C: the clipboard is the owner's.
  public func selectedText(in app: AppInfo) async -> String? {
    await ax.run { _ in
      guard var element = AXRead.element(AXRead.app(app.pid), kAXFocusedUIElementAttribute) else { return nil }
      // The page is a few levels above what has the focus in it.
      for _ in 0..<8 {
        let values = AXRead.multiple(element, [kAXRoleAttribute, kAXSubroleAttribute, kAXSelectedTextAttribute])
        let role = AXRead.string(values[0])
        if AXRead.isSecure(role: role, subrole: AXRead.string(values[1])) { return nil }
        if let text = AXRead.string(values[2]) ?? Self.markedText(in: element),
          text.contains(where: { !$0.isWhitespace })
        {
          return text.count > Self.selectionLimit
            ? String(text.prefix(Self.selectionLimit)) + "…(+\(text.count - Self.selectionLimit))" : text
        }
        guard role != "AXWindow", role != "AXWebArea", let parent = AXRead.element(element, kAXParentAttribute) else {
          return nil
        }
        element = parent
      }
      return nil
    }
  }

  /// A web page's selection, which WebKit gives by its own pair of attributes.
  private static func markedText(in element: AXUIElement) -> String? {
    guard let range = AXRead.copy(element, "AXSelectedTextMarkerRange") else { return nil }
    var text: CFTypeRef?
    guard
      AXUIElementCopyParameterizedAttributeValue(
        element, "AXStringForTextMarkerRange" as CFString, range, &text) == .success
    else { return nil }
    return AXRead.string(text)
  }
}
