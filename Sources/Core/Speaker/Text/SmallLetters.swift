/// Words Phonon says rightly in small letters and wrongly with a capital: "Paused" as "powzed", "Disabled" as
/// "dissabled". They open a sentence, or name a button ("Click Restart"). Only the voice is given the small letter.
///
/// A capital is right for most words, and for names ("Nathaniel"), so a word is here only after it has been heard to be
/// better without one in each of Sosia's Phonon voices (docs/research/custom-voice.md).
enum SmallLetters {
  static let words: Set<String> = [
    "acres", "afford", "align", "alive", "amateur", "appearance", "appearances", "argue", "argued", "arjun",
    "arrogant", "ashamed", "availability", "ballet", "barrier", "bias", "blessed", "blower", "blown", "bulk",
    "buses", "cache", "call", "calls", "capabilities", "capture", "cares", "casting", "ceiling", "centimetre",
    "centimetres", "charisma", "chesapeake", "cholesterol", "choral", "chord", "closet", "colony", "colour",
    "colours", "columns", "conscience", "conscientious", "consecutive", "controversial", "convert", "countries",
    "coyote", "creativity", "cupboard", "customise", "customised", "customising", "dealt", "debut", "defer",
    "delicate", "denial", "denies", "deny", "denying", "deselect", "designated", "diagonal", "diameter", "diaphragm",
    "disable", "disabled", "divides", "drought", "duo", "duration", "during", "educational", "effort", "effortless",
    "efforts", "egg", "eggs", "eject", "emphasis", "enable", "enabled", "enabling", "enhance", "envelope",
    "epilogue", "fascism", "fatigue", "fatigued", "favourite", "favourites", "fever", "finale", "genes", "genre",
    "gesture", "giraffe", "granola", "grew", "grown", "guarantee", "guaranteed", "harassment", "hashed", "highlight",
    "highlights", "housing", "hunger", "identities", "ill", "inquiry", "issued", "jae", "jean", "jobless",
    "johannes", "johannesburg", "journalists", "judged", "kaleidoscope", "kilometre", "laugh", "laughed", "laughing",
    "laughs", "laughter", "linear", "longest", "longitude", "loses", "losing", "luxury", "magi", "mature", "matured",
    "matures", "menus", "meter", "meters", "migraine", "mild", "mocha", "mouth", "mouths", "multi", "muscat",
    "muslim", "muslims", "name", "named", "nastier", "ninth", "null", "odds", "oily", "opera", "opposite",
    "original", "originally", "outdated", "oven", "parachute", "paused", "pedagogy", "penis", "pints", "pleased",
    "ploughed", "poems", "portrait", "premises", "profitable", "promising", "psychiatrist", "pulling", "puts",
    "questioned", "questions", "quoted", "ranging", "raped", "rationale", "rearrange", "rebuild", "rebuilding",
    "rebuilt", "recalculate", "reconnect", "reconnected", "reconnecting", "reconnection", "regime", "regimes",
    "reinstall", "reinstalled", "reminder", "reopen", "reopened", "reorder", "reschedule", "rescheduled", "restart",
    "restarted", "restarting", "restore", "retry", "retrying", "reuse", "revoke", "said", "scientists", "secret",
    "shoulder", "shoulders", "signature", "smaller", "social", "sour", "species", "staring", "stated", "streak",
    "strongest",
    "submit", "sugar", "sycamore", "synagogue", "synonym", "tablet", "taller", "tanzania", "tarot", "teenager",
    "threat", "threatening", "threats", "thrower", "tinier", "tongue", "ubiquitous", "uglier", "uninstall",
    "unusual", "vacant", "valve", "variable", "variations", "verbatim", "versace", "viagra", "video", "walls",
    "wants", "woke", "worried", "wounds", "youngest",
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
