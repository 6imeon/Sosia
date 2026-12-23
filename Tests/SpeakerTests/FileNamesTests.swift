import Testing

@testable import Speaker

@Suite struct FileNamesTests {
  @Test(arguments: [
    ("I saved it as photo.png.", "I saved it as photo dot P N G."),
    ("Open notes.txt now.", "Open notes dot T X T now."),
    ("Open Report.DOCX.", "Open Report dot doc X."), ("Read config.json.", "Read config dot Jason."),
    ("Unpack backup.tar.gz.", "Unpack backup dot tar dot G Z."), ("Play song.mp3.", "Play song dot M P 3."),
    ("The .env file.", "The dot env file."), ("The file (copy).pdf", "The file (copy) dot P D F"),
    ("Is it photo.jpg?", "Is it photo dot jay-peg?"),
    ("Edit chart.js and index.html", "Edit chart.js and index dot H T M L"),
  ])
  func aFilesEndingIsSaidWithItsDot(text: String, said: String) {
    #expect(FileNames.respell(text) == said)
  }

  @Test(arguments: [
    "It uses Node.js.", "It's done.Log out.", "Wait... then go.", "The log. App next.", "It costs .5 more.", "",
  ])
  func otherStopsAreLeftAlone(text: String) {
    #expect(FileNames.respell(text) == text)
  }
}
