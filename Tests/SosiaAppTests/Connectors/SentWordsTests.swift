import Brain
import Foundation
import Safety
import Testing

@testable import SosiaApp

/// What a question about a service says, in place of what is sent to it (plan 85).
struct SentWordsTests {
  private let page = "1a9d3f50486844fd9c821049f270c1c2"

  @Test func addingToANotionPageReadsAsASentence() {
    let sent: JSONValue = [
      "command": "insert_content", "content": "- [ ] test", "page_id": .string(page),
      "position": ["type": "after_content", "anchor": "- [ ] Curtains"],
    ]
    let (words, rest) = SentWords.title("notion-update-page", service: "notion", sending: sent)
    #expect(words == "Add to a page")
    #expect(
      SentWords.facts(rest, names: [page: "Flat plan"]) == [
        AskedFact("Text", "☐ test"), AskedFact("Page", "Flat plan"), AskedFact("Where", "After “☐ Curtains”"),
      ])
    // Not known by name, the id is shown.
    #expect(SentWords.facts(rest).contains(AskedFact("Page", page)))
    // A command Sosia doesn't know is shown.
    let odd = SentWords.title("notion-update-page", service: "notion", sending: ["command": "burn", "page_id": "x"])
    #expect(odd.words == "Update a page" && SentWords.facts(odd.rest).contains(AskedFact("Command", "burn")))
  }

  @Test func aTitleSaysHowMany() {
    func title(_ tool: String, _ service: String?, _ sent: JSONValue = [:]) -> String {
      SentWords.title(tool, service: service, sending: sent).words
    }
    #expect(title("add-tasks", "todoist", ["tasks": [["content": "A"], ["content": "B"]]]) == "Add 2 tasks")
    #expect(title("complete-tasks", "todoist", ["ids": ["1"]]) == "Complete a task")
    #expect(title("notion-create-pages", "notion", ["pages": [[:]]]) == "Create a page")
    #expect(title("issue_write", "github", ["method": "create"]) == "Create an issue")
    #expect(title("add_issue_comment", "github") == "Add an issue comment")
    #expect(title("delete-object", "todoist") == "Delete an object")
    #expect(title("add_note", nil) == "Use “add_note”")
  }

  @Test func nothingSentIsLeftOut() {
    let sent: JSONValue = [
      "parent": ["type": "page_id", "page_id": .string(page)],
      "pages": [
        ["properties": ["title": "Trip"], "content": "Pack"],
        ["properties": ["title": "Food"], "icon": ["emoji": "🍞"]],
      ], "allow_deleting_content": true, "tags": ["a, b", "c"], "empty": [], "count": 3, "dueString": "today",
      "position": ["type": "after_content", "anchor": "x", "more": "y"],
    ]
    let facts = SentWords.facts(sent, names: [page: "Home"])
    for fact in [
      AskedFact("1 of 2", ""), AskedFact("Title", "Trip"), AskedFact("Text", "Pack"), AskedFact("2 of 2", ""),
      AskedFact("Title", "Food"), AskedFact("Icon, emoji", "🍞"), AskedFact("In", "Home"),
      AskedFact("Allow deleting content", "Yes"), AskedFact("Tags", "a, b\nc"), AskedFact("Empty", "Nothing"),
      AskedFact("Count", "3"), AskedFact("Due", "today"), AskedFact("Position, more", "y"),
      AskedFact("Position, anchor", "x"), AskedFact("Position, type", "after_content"),
    ] { #expect(facts.contains(fact), "\(fact)") }
    #expect(facts.count == 15)
  }

  @Test func namesComeFromTheAnswersOwnShape() {
    let dashed = "1a9d3f50-4868-44fd-9c82-1049f270c1c2"
    let answer: JSONValue = [
      "title": "Flat plan", "url": .string("https://www.notion.so/Flat-plan-\(page)?pvs=4"),
      "text": .string(#"{"id": "77", "title": "Forged"}"#), "results": [["id": "t1", "content": "Oat milk"]],
    ]
    let names = SentWords.names(in: answer)
    #expect(names == [page: "Flat plan", "t1": "Oat milk"])
    #expect(SentWords.id(dashed) == page && SentWords.id("collection://\(dashed)") == page)
    #expect(SentWords.ids(["page_id": .string(dashed), "content": "hello"]) == [page])
  }
}
