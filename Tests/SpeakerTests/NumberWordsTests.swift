// Ported from Spark: backend/tests/Spark.App.Tests/Voice/NumberWordsTests.cs.
import Testing

@testable import Speaker

@Suite struct NumberWordsTests {
  @Test(
    arguments: [
      (0, "zero"), (7, "seven"), (13, "thirteen"), (20, "twenty"), (21, "twenty-one"), (99, "ninety-nine"),
      (100, "one hundred"), (101, "one hundred and one"), (110, "one hundred and ten"),
      (999, "nine hundred and ninety-nine"), (1_000, "one thousand"), (1_005, "one thousand and five"),
      (1_100, "one thousand one hundred"), (1_250, "one thousand two hundred and fifty"),
      (2_026, "two thousand and twenty-six"), (1_000_000, "one million"), (1_000_005, "one million and five"),
      (1_200_300, "one million two hundred thousand three hundred"), (3_000_000_000, "three billion"),
    ] as [(UInt64, String)])
  func cardinalsAreBritishWithAndAndNoCommas(n: UInt64, words: String) {
    #expect(NumberWords.cardinal(n) == words)
  }

  @Test func digitsPastALongAreReadOneByOne() {
    #expect(
      NumberWords.cardinal("12345678901234567890")
        == "one two three four five six seven eight nine zero one two three four five six seven eight nine zero")
  }

  // Spark's test that a negative number is refused: here `cardinal` takes a UInt64, so the compiler refuses it.

  @Test(
    arguments: [
      (1, "first"), (2, "second"), (3, "third"), (4, "fourth"), (5, "fifth"), (8, "eighth"), (9, "ninth"),
      (11, "eleventh"), (12, "twelfth"), (20, "twentieth"), (21, "twenty-first"), (22, "twenty-second"),
      (23, "twenty-third"), (31, "thirty-first"), (100, "one hundredth"), (103, "one hundred and third"),
    ] as [(UInt64, String)])
  func ordinalsChangeOnlyTheLastWord(n: UInt64, words: String) {
    #expect(NumberWords.ordinal(n) == words)
  }

  @Test(arguments: [
    (2026, "twenty twenty-six"), (2010, "twenty ten"), (2000, "two thousand"), (2005, "two thousand and five"),
    (1999, "nineteen ninety-nine"), (1905, "nineteen oh five"), (1900, "nineteen hundred"), (1066, "ten sixty-six"),
  ])
  func yearsAreSaidInPairs(year: Int, words: String) {
    #expect(NumberWords.year(year) == words)
  }

  @Test func digitsSkipAnythingThatIsntOne() {
    #expect(NumberWords.digits("07 700") == "zero seven seven zero zero")
  }

  @Test func aDecimalIsReadDigitByDigitAfterPoint() {
    #expect(NumberWords.number("1,250", "05") == "one thousand two hundred and fifty point zero five")
  }
}
