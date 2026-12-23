import Testing

@testable import Speaker

@Suite struct ShorthandTests {
  @Test(arguments: [
    ("Press Esc to cancel.", "Press Escape to cancel."), ("Press ESC.", "Press Escape."),
    ("Hit the esc key twice.", "Hit the Escape key twice."), ("Press Ctrl+C.", "Press Control C."),
    ("Press Ctrl C.", "Press Control C."), ("Press Cmd+Shift+4.", "Press Command Shift four."),
    ("Press Cmd-Opt-Esc.", "Press Command Option Escape."), ("Press ⌘S.", "Press Command S."),
    ("Press ⌘ S.", "Press Command S."), ("Press ⌘⇧S to save.", "Press Command Shift S to save."),
    ("Press ⌃Space.", "Press Control Space."), ("Press ⌥⌘Esc.", "Press Option Command Escape."),
    ("Press Command + S.", "Press Command S."), ("Press Option-Return.", "Press Option Return."),
    ("Press Alt+F4.", "Press Alt F4."), ("Press Del.", "Press Delete."), ("Press Fn+F.", "Press Function F."),
    ("Press PgUp or PgDn.", "Press Page Up or Page Down."), ("Press ↩.", "Press Return."),
    ("Press ⌫.", "Press Delete."),
    ("Press ⌘, to open Settings.", "Press Command comma to open Settings."),
    ("Press Cmd+, for settings.", "Press Command comma for settings."), ("Press ⌘/.", "Press Command slash."),
    ("Press ⌘+ to zoom in.", "Press Command plus to zoom in."), ("Shift-click the file.", "Shift click the file."),
    ("Press ↑.", "Press Up Arrow."), ("Press ← or →.", "Press Left Arrow or Right Arrow."),
    ("Press the ↑ key.", "Press the Up Arrow key."), ("Press ⌘←.", "Press Command Left Arrow."),
    ("⌘-click it.", "Command click it."), ("Press ⌘ + S.", "Press Command S."),
    ("Hold ⌘, click the file.", "Hold Command, click the file."), ("Press opt-S.", "Press Option S."),
    ("Use the ↓ arrow.", "Use the Down arrow."), ("Sales ↑ 5%", "Sales up five per cent"),
  ])
  func keysAreSaidByName(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    "Hold Command, then click.", "You can opt in.", "Costa del Sol is sunny.", "Escape the room.", "Run cmd.exe now.",
    "It's a shift in tone.", "Control the volume.", "The describe step.", "Hold Shift.",
    "Install two plug-ins.", "The opt-in email.", "They co-opt it.",
  ])
  func wordsThatOnlyLookLikeKeysAreLeftAlone(text: String) {
    #expect(Speakable.from(text) == text)
  }

  @Test(arguments: [
    ("Go to File > Save.", "Go to File, Save."), ("Go to **File** → **Save As**.", "Go to File, Save As."),
    ("Open System Settings > Privacy & Security.", "Open System Settings, Privacy and Security."),
    ("Choose Insert > Table… > New.", "Choose Insert, Table…, New."), ("It goes A → B.", "It goes A, B."),
    ("Settings > iCloud > Backup", "Settings, iCloud, Backup"), ("x > Y holds.", "x > Y holds."),
    ("when a > b", "when a > b"),
  ])
  func aMenusPathIsSaidWithPauses(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("The U.K. system.", "The UK system."), ("The U.K.'s economy grew.", "The UK's economy grew."),
    ("A U.K.-based firm.", "A UK-based firm."), ("He lives in the U.K.", "He lives in the UK."),
    ("In the U.S. Senate.", "In the US Senate."),
    ("It left the E.U. The rules changed.", "It left the EU. The rules changed."),
    ("I moved to the U.K. Please update it.", "I moved to the UK. Please update it."),
    ("The U.S. Open is on.", "The US Open is on."), ("Is it in the U.K.?", "Is it in the UK?"),
    ("(in the U.K.)", "(in the UK.)"),
    ("The U.S.A. is big.", "The USA is big."),
    ("A Ph.D. student.", "A PhD student."), ("J.K. Rowling wrote it.", "JK Rowling wrote it."),
    ("At 9 A.M. tomorrow.", "At nine A M tomorrow."), ("Ask J. Smith.", "Ask J. Smith."),
  ])
  func dottedInitialsLoseTheirStops(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("Play it in 1080p.", "Play it in ten eighty P."), ("720p or 480p", "seven twenty P or four eighty P"),
    ("It costs 50p.", "It costs fifty pence."), ("A 60 Hz screen.", "A sixty hertz screen."),
    ("3.2GHz", "three point two gigahertz"), ("Add 1 tsp. of salt.", "Add one teaspoon of salt."),
    ("Add 2 tbsp of oil.", "Add two tablespoons of oil."), ("Add 1/2 tsp salt.", "Add one half teaspoon salt."),
    ("It's 5 ft. tall.", "It's five feet tall."), ("Use 200g.", "Use two hundred grams."), ("On 5g.", "On five g."),
    ("30 min. to cook", "thirty minutes to cook"),
    ("It took 30 min. Then we ate.", "It took thirty minutes. Then we ate."),
    ("He is 6 ft. Sarah is 5 ft.", "He is six feet. Sarah is five feet."), ("A 5 ft fence.", "A five foot fence."),
    ("A £10 min spend.", "A ten pounds min spend."), ("It runs at 60fps.", "It runs at sixty frames per second."),
    ("16 px", "sixteen pixels"),
    ("He's 6'2\" tall.", "He's six foot two tall."), ("A 13\" screen.", "A thirteen inch screen."),
    ("A 14.2-inch or 27\" display", "A fourteen point two-inch or twenty-seven inch display"),
    ("She said \"I'm 13\" and left.", "She said \"I'm thirteen\" and left."),
  ])
  func unitsAreSaidInFull(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }

  @Test(arguments: [
    ("It's on Baker St. in London.", "It's on Baker Street in London."), ("See St. James Park.", "See St. James Park."),
    ("Smith Ltd. is here.", "Smith Limited is here."), ("See fig. 3 below.", "See figure three below."),
    ("See p. 12 for more.", "See page twelve for more."), ("See pp. 12-14.", "See pages twelve to fourteen."),
    ("Est. 2 hours left.", "Estimated two hours left."), ("It's a .ie address.", "It's a .ie address."),
    ("Acme Ltd. Sarah replied.", "Acme Limited. Sarah replied."), ("Est. 1990.", "Established nineteen ninety."),
    ("The max. size is 10.", "The maximum size is ten."),
    ("Pick a colour, eg red.", "Pick a colour, for example red."), ("The max is ten.", "The max is ten."),
    ("Ask Max. He knows.", "Ask Max. He knows."), ("Climb Mt. Everest.", "Climb Mount Everest."),
    ("Apple Inc. is here.", "Apple Inc is here."), ("It's from Smith & Co.", "It's from Smith and Company."),
    ("See vol. 2.", "See volume two."), ("The dept. is shut.", "The department is shut."),
    ("Martin Luther King Jr. spoke.", "Martin Luther King Junior spoke."),
  ])
  func abbreviationsAreSaidInFull(text: String, spoken: String) {
    #expect(Speakable.from(text) == spoken)
  }
}
