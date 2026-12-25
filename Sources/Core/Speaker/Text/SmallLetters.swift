/// Words Phonon says rightly in small letters and wrongly with a capital: "Paused" as "powzed", "Disabled" as
/// "dissabled". They open a sentence, or name a button ("Click Restart"). Only the voice is given the small letter.
///
/// A capital is right for most words, and for names ("Nathaniel"), so a word is here only after it has been heard to be
/// better without one in each of Sosia's Phonon voices (docs/research/custom-voice.md).
enum SmallLetters {
  static let words: Set<String> = [
    "acres", "afford", "align", "amateur", "appearance", "appearances", "argue", "argued", "arjun", "ashamed",
    "availability", "ballet", "barrier", "bias", "blessed", "blown", "bulk", "buses", "cache", "capabilities",
    "capture", "cares", "casting", "ceiling", "centimetre", "centimetres", "charisma", "chesapeake", "cholesterol",
    "choral", "chord", "closet", "colony", "colour", "colours", "conscience", "conscientious", "consecutive",
    "controversial", "convert", "countries", "coyote", "creativity", "cupboard", "customise", "customised",
    "customising", "dealt", "delicate", "deny", "deselect", "designated", "diagonal", "diameter", "diaphragm",
    "disable", "disabled", "drought", "duo", "duration", "during", "educational", "effort", "efforts", "eject",
    "emphasis", "enable", "enabled", "enabling", "epilogue", "fascism", "favourite", "favourites", "fever", "finale",
    "genes", "genre", "gesture", "giraffe", "granola", "grew", "grown", "guarantee", "guaranteed", "harassment",
    "hashed", "highlight", "highlights", "housing", "hunger", "identities", "ill", "inquiry", "issued", "jae",
    "jean", "johannes", "johannesburg", "journalists", "kaleidoscope", "kilometre", "laugh", "laughed", "laughing",
    "laughs", "laughter", "linear", "longest", "longitude", "loses", "losing", "luxury", "magi", "mature", "meter",
    "meters", "migraine", "mild", "mocha", "mouth", "multi", "muscat", "muslim", "muslims", "name", "named",
    "opposite", "original", "originally", "outdated", "oven", "parachute", "paused", "pedagogy", "penis", "pleased",
    "ploughed", "poems", "portrait", "premises", "profitable", "promising", "psychiatrist", "pulling", "questioned",
    "questions", "quoted", "ranging", "raped", "rationale", "rearrange", "rebuild", "rebuilding", "rebuilt",
    "recalculate", "reconnect", "reconnected", "reconnecting", "reconnection", "regime", "reinstall", "reinstalled",
    "reminder", "reopen", "reopened", "reorder", "reschedule", "rescheduled", "restart", "restarted", "restarting",
    "restore", "retry", "retrying", "reuse", "revoke", "said", "scientists", "secret", "shoulder", "shoulders",
    "signature", "social", "species", "staring", "stated", "streak", "strongest", "submit", "sugar", "sycamore",
    "synagogue", "synonym", "tablet", "tanzania", "tarot", "teenager", "threat", "threatening", "threats", "tongue",
    "ubiquitous", "uninstall", "unusual", "valve", "variable", "variations", "verbatim", "versace", "viagra",
    "video", "woke", "worried", "wounds", "youngest",
  ]

  static func respell(_ text: String) -> String {
    let small = capitalised.replace(text) { m in
      words.contains(m.value.lowercased()) ? m.value.lowercased() : m.value
    }
    // Phonon puts a capital on whatever comes first, unless it is a mark. The comma adds no pause.
    let isFirst = opening.isMatch(text) && !opening.isMatch(small)
    return isFirst ? ", " + small : small
  }

  private static let capitalised = Pattern(#"(?<![\w.'’-])\p{Lu}\p{Ll}+(?![\w-])"#)
  private static let opening = Pattern(#"^[\s"“‘'(]*\p{Lu}"#)
}
