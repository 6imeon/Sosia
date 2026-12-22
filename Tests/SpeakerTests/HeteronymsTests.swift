import Testing

@testable import Speaker

/// Each sentence is written as it should be spoken; the test puts "read" back and expects the same again.
@Suite struct HeteronymsTests {
  @Test(arguments: [
    "Shall I reed it to you?", "Do you want me to reed your email?", "I'll reed it out now.", "I’ll quickly reed it.",
    "I couldn't reed the file.", "You have to reed it first.", "I can already reed the screen.",
    "Did you reed it yesterday?", "Let me reed that.", "Can Sosia reed it?", "Want to hear me reed it?",
    "I'd rather reed it first.", "Did she reed it?",
    // A second verb after the helper's first.
    "Shall I open it and reed it to you?", "I'll open the page, then reed it.",
    "Shall I open it and reed the one from last night?", "I'll open Mail and reed the message Sam sent yesterday.",
    // "is" and "have" before what is read.
    "All you have to do is reed it and press Return.", "The best thing to do is reed the terms first.",
    "What I can do is reed it aloud.", "I can have it reed the page to you.",
    // Permissions.
    "The file is reed-only.", "The file is reed\u{2011}only.", "The disk is reed only.", "It's reed only, sorry.",
    "The folder is reed/write.", "It is reed–write.", "You have reed access to that folder.",
    "The app has reed and write access.", "It needs permissions such as reed and write.", "It has reed permission.",
  ])
  func thePresentIsReed(spoken: String) {
    #expect(Heteronyms.respell(spoken.replacing("reed", with: "read")) == spoken)
  }

  @Test(arguments: [
    "I have red the whole document.", "I've already red your message.", "Have you red it?", "You should have red it.",
    "I haven't red it yet.", "I've red only two of them.", "The email was red by Sam.", "It was red this morning.",
    "It is red the same way.", "It can be red aloud.", "She red it last night.", "I red it two days ago.",
    "Shall I mark it as red?", "I marked it as red when you opened it.", "Turn off red receipts.",
    "I've changed it from unread to red.", "It shows red and unread messages.",
  ])
  func thePastIsRed(spoken: String) {
    let written = spoken.replacing(#/\bred\b/#, with: "read")
    #expect(Heteronyms.respell(written) == spoken)
  }

  @Test(arguments: [
    "I read your message.", "If you read the email from last week, you'll see it.",
    "Next, read the report from last month.", "Done. Read and archived three emails.", "Status: Read.",
    "Read messages are hidden.", "This lets you open as well as read files.",
    "I can see you have opened it, and read it.", "He reads the news.", "I'm reading it now.",
    "The thread is already ready.", "Bread and butter.", "",
  ])
  func whatIsUnclearOrAnotherWordIsLeftAlone(text: String) {
    #expect(Heteronyms.respell(text) == text)
  }
}
