import Testing

@testable import Hands

/// The one part of a page of text that is changed back (plan 77).
struct PutBackTests {
  @Test(arguments: [
    ("Dear Sam, hello.", "Dear Sam.", 8, 7, ""), ("one", "one", 3, 0, ""), ("", "old", 0, 0, "old"),
    ("aXa", "aa", 1, 1, ""), ("aaa", "aa", 2, 1, ""), ("👍🏽 yes", "👍 yes", 0, 4, "👍"), ("new", "", 0, 3, ""),
  ])
  func onlyWhatDiffersIsChanged(_ from: String, _ to: String, _ at: Int, _ length: Int, _ with: String) {
    let change = TextChange(from: from, to: to)
    #expect(change.at == at && change.length == length && change.with == with)
    // Done as accessibility does it, it gives the old text.
    var units = Array(from.utf16)
    units.replaceSubrange(change.at..<(change.at + change.length), with: Array(change.with.utf16))
    #expect(String(decoding: units, as: UTF16.self) == to)
  }
}
