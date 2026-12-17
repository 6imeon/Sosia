// Ported from Spark: backend/tests/Spark.App.Tests/Voice/SpeakableTests.cs. The names in Spark's examples are replaced
// with neutral ones that exercise the same rules: "Rising Sun" still ends in a day name, "NHS" is still an acronym.
import Testing

@testable import Speaker

@Suite struct SpeakableTests {
  @Test(arguments: [
    (
      "Your next meeting with Blue Harbour is at 15:30 on Thursday 23 October.",
      "Your next meeting with Blue Harbour is at half past three on Thursday the twenty-third of October."
    ),
    ("The fee is £1,250.50.", "The fee is one thousand two hundred and fifty pounds and fifty pence."),
    ("Call Sam on 07700 900123.", "Call Sam on zero seven seven zero zero, nine zero zero one two three."),
    ("Email sam.smith@blue-harbour.com.", "Email sam dot smith at blue dash harbour dot com."),
    (
      "You're free from 10:00-12:00 on Thu 23 Oct.",
      "You're free from ten o'clock to midday on Thursday the twenty-third of October."
    ),
    ("Meet on 23 Oct. Then lunch.", "Meet on the twenty-third of October. Then lunch."),
    ("Lunch with Rising Sun 23 October", "Lunch with Rising Sun the twenty-third of October"),
  ])
  func aCalendarAndMailReplyReadsTheBritishWay(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("15:30", "half past three"), ("09:15", "quarter past nine"), ("14:45", "quarter to three"),
    ("10:00", "ten o'clock"), ("10:05", "five past ten"), ("10:20", "twenty past ten"),
    ("10:25", "twenty-five past ten"), ("10:35", "twenty-five to eleven"), ("10:40", "twenty to eleven"),
    ("10:55", "five to eleven"), ("10:37", "ten thirty-seven"), ("10:29", "ten twenty-nine"),
    ("10:31", "ten thirty-one"), ("10:07", "ten oh seven"), ("00:00", "midnight"), ("12:00", "midday"),
    ("00:15", "quarter past twelve"), ("12:30", "half past twelve"), ("23:45", "quarter to twelve"),
    ("9:05", "five past nine"), ("09:15:00", "quarter past nine"), ("15:30-16:00", "half past three to four o'clock"),
    ("15:30 – 16:15", "half past three to quarter past four"),
  ])
  func a24HourTimeIsReadAsTheClockSaysIt(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("3pm", "three P M"), ("3 PM", "three P M"), ("12pm", "twelve P M"), ("3:30 pm", "three thirty P M"),
    ("10:05am", "ten oh five A M"), ("3.30pm", "three thirty P M"), ("10am-12pm", "ten A M to twelve P M"),
    ("It starts at 11 a.m.", "It starts at eleven A M."), ("at 3 p.m. Then we eat.", "at three P M. Then we eat."),
    ("at 3 p.m. and then", "at three P M and then"),
  ])
  func a12HourTimeKeepsTheWritersAmOrPm(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("on 2026-10-22", "on the twenty-second of October twenty twenty-six"),
    ("2026-10-22T15:30", "the twenty-second of October twenty twenty-six at half past three"),
    ("on 22/10/2026", "on the twenty-second of October twenty twenty-six"),
    ("on 03/04/2026", "on the third of April twenty twenty-six"),
    ("on 22/10/26", "on the twenty-second of October twenty twenty-six"),
    ("1st of May, 20 October", "the first of May, the twentieth of October"),
    ("23rd Oct", "the twenty-third of October"),
    ("23 October 2026", "the twenty-third of October twenty twenty-six"),
    ("October 23", "October the twenty-third"),
    ("on Sun 25 Oct", "on Sunday the twenty-fifth of October"),
    ("May 5,000 people", "May five thousand people"),
    ("in May 2026", "in May twenty twenty-six"),
  ])
  func datesAreDayFirstAndSaidInWords(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("020 7946 0958", "zero two zero, seven nine four six, zero nine five eight"),
    ("07700900123", "zero seven seven zero zero, nine zero zero one two three"),
    ("+44 7700 900123", "plus four four, seven seven zero zero, nine zero zero one two three"),
    ("+44 (0)20 7946 0958", "plus four four, two zero, seven nine four six, zero nine five eight"),
  ])
  func aUKPhoneNumberIsReadDigitByDigitInItsGroups(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("£12.50", "twelve pounds and fifty pence"), ("£12.5", "twelve pounds and fifty pence"), ("£1", "one pound"),
    ("£1.01", "one pound and one penny"), ("£0.99", "ninety-nine pence"), ("50p", "fifty pence"),
    ("£5m", "five million pounds"), ("£1.5bn", "one point five billion pounds"), ("£10k", "ten thousand pounds"),
    ("£2 million", "two million pounds"), ("£2,000,005", "two million and five pounds"),
    ("$3 or €1,200", "three dollars or one thousand two hundred euros"), ("-£5", "minus five pounds"),
    ("£5–£10", "five pounds to ten pounds"), ("£5 more", "five pounds more"),
  ])
  func moneyIsSaidWithItsUnitsAndMagnitudes(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("15% off", "fifteen per cent off"), ("2.5% APR", "two point five per cent APR"),
    ("-5% and +3%", "minus five per cent and plus three per cent"), ("1,000%", "one thousand per cent"),
  ])
  func percentagesArePerCent(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("1,234 users", "one thousand two hundred and thirty-four users"), ("1,000,000", "one million"),
    ("1234567", "one million two hundred and thirty-four thousand five hundred and sixty-seven"),
    ("Room 42", "Room forty-two"), ("3.14 and 0.5", "three point one four and zero point five"),
    ("2-3 days", "two to three days"), ("2 - 3 days", "two to three days"),
    ("7th, 1st, 21st", "seventh, first, twenty-first"), ("in 2026", "in twenty twenty-six"),
    ("in 2005", "in two thousand and five"), ("the 1990s and 80s", "the nineteen nineties and eighties"),
    ("3/4 and 1/2 and 2/3", "three quarters and one half and two thirds"), ("24/7", "twenty-four seven"),
    ("version 1.12.0", "version one point twelve point zero"), ("agent 007", "agent zero zero seven"),
    ("5G and 3D", "five G and three D"), ("10k steps", "ten k steps"), ("MP3 and B2B", "MP3 and B2B"),
    ("COVID-19", "COVID-nineteen"), ("5km, 3kg, 30 mph", "five kilometres, three kilograms, thirty miles per hour"),
    ("1 hr, 2 hrs, 30 mins", "one hour, two hours, thirty minutes"),
  ])
  func numbersAreWords(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("e.g. this, i.e. that", "for example this, that is that"), ("E.g. this", "For example this"),
    ("Dr. Smith vs. Mr Jones", "Doctor Smith versus Mister Jones"),
    ("Mrs Patel and Ms Lee and Prof. Khan", "Missus Patel and Miz Lee and Professor Khan"),
    ("MS and DR", "MS and DR"), ("tea, coffee, etc.", "tea, coffee, et cetera."),
    ("etc., and more", "et cetera, and more"), ("approx. 5 min", "approximately five minutes"),
    ("w/ milk, w/o sugar", "with milk, without sugar"), ("R&D and Q&A", "R and D and Q and A"),
    ("Fees &amp; costs", "Fees and costs"), ("2+2=4", "two plus two equals four"),
    ("#1 and No. 5", "number one and number five"), ("~5 people", "about five people"),
    ("21°C", "twenty-one degrees Celsius"), ("C++", "C++"), ("and/or", "and or"),
    ("NHS, API and OK", "NHS, API and OK"),
  ])
  func abbreviationsAndSymbolsAreSaidAndAcronymsLeftAsWritten(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("sam@blueharbour.com", "sam at blueharbour dot com"),
    ("jo_bloggs+news@example.co.uk", "jo underscore bloggs plus news at example dot co dot uk"),
    ("See bbc.co.uk for more.", "See bbc dot co dot uk for more."),
    ("It's on gov.uk/guidance/tax.", "It's on gov dot uk."),
    ("Go to https://www.example.co.uk/path?q=1.", "Go to example dot co dot uk."),
    ("Open Fee model.xlsx and Sosia.App", "Open Fee model.xlsx and Sosia.App"),
    ("See [link removed] now.", "See now."),
  ])
  func emailsAreSpeltOutAndAddressesReadByTheirDomain(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("**Bold** and *italic* and _under_ and `code`.", "Bold and italic and under and code."),
    (
      "## Your week\n- Blue Harbour at 10:00\n- Maple Wood at 14:30",
      "Your week. Blue Harbour at ten o'clock. Maple Wood at half past two"
    ),
    ("* star one\n* star two", "star one. star two"), ("Steps:\n1. Draft\n2) Send", "Steps: Draft. Send"),
    ("- [x] Done\n- [ ] To do", "Done. To do"),
    ("> A quote\n---\n~~gone~~ ***both*** __double__", "A quote. gone both double"),
    ("First line\nSecond line", "First line. Second line"), ("A note (see below)\nNext", "A note (see below). Next"),
    ("**Half-finished bold", "Half-finished bold"), ("snake_case_name stays", "snake_case_name stays"),
    ("Great job 🎉 done ✅", "Great job done"), ("👍🏽 Done", "Done"), ("Name | Price", "Name, Price"),
    ("Windows\r\nline endings", "Windows. line endings"),
  ])
  func markdownIsStrippedAndALineBreakEndsASentence(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("Here it is:\n```python\nprint(1)\n```\nThat's all.", "Here it is: There's a code block on screen. That's all."),
    ("Before\n```js\nlet x = 1;", "Before. There's a code block on screen."),
    ("~~~\ncode\n~~~", "There's a code block on screen."),
    (
      "Your fees:\n| Item | Fee |\n|---|---|\n| Brief | £1,250 |\n\nThat's it.",
      "Your fees: There's a table on screen. That's it."
    ),
    ("Item | Fee\n--- | ---\nBrief | £5", "There's a table on screen."),
    ("| a | b |\n| c | d |", "There's a table on screen."),
  ])
  func aCodeBlockOrTableIsSaidToBeOnScreen(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: ["", "   \n ", "---"])
  func nothingToSayIsEmpty(text: String) {
    #expect(Speakable.from(text) == "")
  }

  @Test func speechysPitfallsDontRecur() {
    // num2words's commas, which a voice reads as pauses; US date order; "OK" spelt "O K".
    #expect(!Speakable.from("1234567 and 2,000,000").contains(","))
    #expect(Speakable.from("10/11/2026") == "the tenth of November twenty twenty-six")
    #expect(Speakable.from("OK, NHS.") == "OK, NHS.")
  }

  // Sosia's own: the HTML entities its decoder knows, and one it doesn't, which is read as written.
  @Test func htmlEntitiesAreDecoded() {
    #expect(Speakable.from("Tea &#38; cake &#x26; jam &pound;5") == "Tea and cake and jam five pounds")
    #expect(Speakable.from("a &unknown; b") == "a and unknown; b")
  }
}
