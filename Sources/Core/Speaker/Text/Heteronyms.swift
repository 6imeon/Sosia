/// Words spelt alike and said differently, respelt as they sound where the words around them make it plain, because
/// Phonon guesses: it says "Shall I read it?" as "red". Only the voice sees this; the text on screen keeps its spelling.
///
/// Phonon guesses right more often than not, so a rule speaks only where it is sure; anything else ("I read your
/// message.", "Read the terms.") is left as written.
enum Heteronyms {
  static func respell(_ text: String) -> String {
    readAsItSounds(others(text))
  }

  /// "Resume the video" is said as the French for a CV, and the rest as their commoner readings.
  private static func others(_ text: String) -> String {
    var text = resume.replace(text) { m in m.value.hasPrefix("R") ? "Rizzoom" : "rizzoom" }
    text = duplicate.replace(text) { m in m.value.hasPrefix("D") ? "Duplikate" : "duplikate" }
    text = refuse.replace(text, "$1eff-use")
    text = lead.replace(text, "$1ed")
    return seaBass.replace(text, "$1baass")
  }

  /// Only where it is plainly the verb: "to resume", "you can resume", "Resume the video", "the Resume button". A CV can
  /// follow almost anything else ("your latest resume", "a cover letter and resume").
  private static let resume = Pattern(
    #"(?<=\b(?:to|will|can|could|would|should|must|may|might|you|we|I|they|let's|please|then|not|automatically|press|click|hit|tap|say|choose|pause (?:and|or))\s|['’]ll\s|n['’]t\s|pause/)resume\b(?!\.\w)"#
      + #"|\bresume(?=\s(?:button|key|control|command|option|the|it|this|that|these|those|your|my|from|where|playback|playing|play)\b)|^resume(?=[.!]?$)"#,
    ignoreCase: true)
  /// A button's name, or the word by itself. "Duplicate it" is said right, and "a duplicate" is the noun.
  private static let duplicate = Pattern(
    #"(?<=\b(?:press|click|hit|tap|say|choose)\s)duplicate(?=\s*(?:$|[.,;:!?”"'’]|(?:to|and|or|button)\b))|^duplicate(?=[.!]?$)"#,
    ignoreCase: true)
  /// Not "you can refuse collection".
  private static let refuse = Pattern(
    #"(?<!\b(?:to|can|could|will|would|may|might|must|should|not|I|you|we|they)\s|['’]ll\s|n['’]t\s)\b(r)efuse(?=\s(?:bins?|bags?|sacks?|collections?|collectors?|lorry|lorries|tips?|disposal)\b)"#,
    ignoreCase: true)
  /// Not "their lead shot up", but "lead-shot".
  private static let lead = Pattern(
    #"\b(l)ead(?=(?:\s|-)(?:pipes?|piping|paint|poisoning|acid|weights?)\b|-(?:shot|free|based|lined)\b)"#,
    ignoreCase: true)
  private static let seaBass = Pattern(#"\b(sea\s)bass\b"#, ignoreCase: true)

  private static func readAsItSounds(_ text: String) -> String {
    // Most chunks haven't the word at all.
    if !anyRead.isMatch(text) { return text }
    // Each rule sees only what those before it left. The present goes before the past, so "have to read" and "all you
    // have to do is read it" are settled before "have" and "is" are looked at.
    var text = readAccess.replace(text, "reed")
    text = readReceipt.replace(text, "red")
    text = asRead.replace(text, "$1red")
    text = afterHelperVerb.replace(text, "$1reed")
    text = laterInRequest.replace(text, "$1reed")
    text = beforeObject.replace(text, "$1reed")
    text = afterHaveOrBe.replace(text, "$1red")
    return simplePast.replace(text, "$1$2red")
  }

  // MARK: - Parts

  /// "read" alone: not "reads", and not joined to another word by a slash, an apostrophe or a hyphen of any kind.
  private static let word = #"read(?![\w'’/‐‑–\-])"#
  private static let adverbs =
    #"(?:\s+(?:not|also|just|then|now|always|never|still|even|ever|first|yet|both|all|only|\w+ly|already)){0,2}\s+"#
  /// What may stand between the verb before and "read": "can you quickly read", "I've not yet read".
  private static let between = #"(?:\s+(?:I|you|we|they|he|she|it|Sosia))?"# + adverbs
  /// The start of what is read, and not of when or how: "is read the same way", "was read this morning".
  private static let object =
    #"(?=\s+(?:it|them|the|your|my|our|their|his|her|its|this|that|these|those|what|each|every|an?)\b)(?!\s+(?:the\s+same|(?:this|that|each|every)\s+(?:way|time|morning|afternoon|evening|day|week|month|year))\b)"#
  private static let helperVerb =
    #"(?:will|would|can|could|shall|should|may|might|must|do|does|did|cannot|\w+['’]ll|(?:do|does|did|ca|wo|could|would|should|might|must|sha)n['’]t)"#

  // MARK: - Patterns

  private static let anyRead = Pattern(#"\bread\b"#, ignoreCase: true)

  /// What a disk or file allows: "read-only", "read/write", "read access". "read only" with a space must end its clause,
  /// as "I've read only two" is another thing.
  private static let readAccess = Pattern(
    #"\bread(?=\s?[‐‑–/\-]\s?(?:only|write|through)\b|\s+(?:access|permissions?|speeds?|(?:and|or)\s+write)\b|\s+only\s*(?:[.,;:!?)]|$))"#,
    ignoreCase: true)

  /// "read receipts", "read and unread", "from unread to read".
  private static let readReceipt = Pattern(
    #"\bread(?=\s+(?:receipts?|(?:and|or)\s+unread)\b)|(?<=\bunread to )"# + word, ignoreCase: true)

  /// "mark it as read."; not "such as read and write" or "as well as read files".
  private static let asRead = Pattern(
    #"\b(as\s+)"# + word + #"(?=\s*(?:[.,;:!?)"”]|$)|\s+(?:when|once|if|now|too|again|automatically)\b)"#,
    ignoreCase: true)

  /// "Shall I read", "I'll quickly read", "to read", "let me read".
  private static let afterHelperVerb = Pattern(
    #"\b((?:"# + helperVerb + between
      + #"|(?:to|please|rather|better|let['’]s|(?:let|help|helps|hear|make|makes)\s+(?:me|you|us|them|him|her|it))"#
      + adverbs + "))" + word, ignoreCase: true)

  /// "Shall I open it and read it to you?": a second verb after the helper's first. Not past a "have" or a "but", which
  /// start something else: "I can see you have opened it and read it."
  private static let laterInRequest = Pattern(
    #"\b((?:"# + helperVerb + #"|(?:want|like|need|going|able|try|ready)\s+to|let['’]s|let\s+me)\b"#
      + #"(?:(?!\b(?:have|has|had|was|were|but|\w+['’]ve)\b)[^.!?;:]){1,80}\b(?:and|then|or)\s+)"# + word + object,
    ignoreCase: true)

  /// "All you have to do is read the terms.", "I can have it read the page.": with an object, not the passive.
  private static let beforeObject = Pattern(
    #"\b((?:is|was|have\s+(?:it|him|her|them|me|us))\s+)"# + word + object, ignoreCase: true)

  private static let afterHaveOrBe = Pattern(
    #"\b((?:have|has|had|having|is|are|was|were|be|been|being|get|gets|got|already|\w+['’]ve|(?:he|she|it|that)['’]s|(?:have|has|had|is|are|was|were)n['’]t)"#
      + between + ")" + word, ignoreCase: true)

  /// "She read it.", as the present would be "reads"; "I read it last night."
  private static let simplePast = Pattern(
    #"\b((?:he|she)"# + adverbs + ")" + word + #"|\b((?:I|we|they)\s+)"# + word
      + #"(?=\s+(?:it|them|this|that)\s+(?:yesterday|last\s+(?:night|week|month|year)|\w+\s+\w+\s+ago)\b)"#,
    ignoreCase: true)
}
