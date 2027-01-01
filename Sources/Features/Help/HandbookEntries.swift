import Brain
import WidgetFacts

/// Sosia's handbook (plan 95): what it can do, where that is and how to ask. How each thing stands now is never written
/// here: `HelpNow` has it. `HandbookTests` fails when something new has no entry.
nonisolated extension Handbook {
  static let entries: [HelpEntry] =
    talking + screen + WidgetKind.allCases.map(entry) + cards + work + things + memory + sosia

  private static let talking: [HelpEntry] = [
    HelpEntry(
      topic: .wake, title: "Waking Sosia",
      what:
        "Press the wake shortcut, or click the orb in the menu bar and choose Wake. Then just talk: no need to hold a key. With \"Answer only to its name\" on, saying its name wakes it too.",
      place: .settings(.mac, .row("Wake or sleep")),
      words: "start open talk chat attention begin activate listen hey wake up"),
    HelpEntry(
      topic: .stop, title: "Stopping Sosia",
      what:
        "Press Esc twice, or Stop on the island: everything stops at once, background tasks too, and Sosia goes to sleep. If a coding agent is at work on a job, a card asks whether to stop that too. Saying \"stop\", or talking over it, ends only what it is saying or doing itself. Moving the mouse or typing pauses it; once you're still, it carries on.",
      say: ["Stop"], place: .settings(.mac, .row("Stop at once")),
      words: "cancel quit halt abort interrupt pause emergency escape shut up take over"),
    HelpEntry(
      topic: .mute, title: "Muting the microphone",
      what: "The mute shortcut turns the microphone off and on while Sosia is awake.",
      place: .settings(.mac, .row("Mute or unmute, while awake")),
      words: "unmute mic deaf silence stop listening hear me"),
    HelpEntry(
      topic: .typing, title: "Typing instead of talking",
      what:
        "Where you can't talk, press the shortcut for \"Type to Sosia\" and write, or choose it under More in the menu. Or hold the talk key and speak softly.",
      place: .settings(.mac, .row("Type to Sosia")), rows: ["Hold to talk"],
      words: "keyboard write text whisper quiet office without speaking push to talk"),
    HelpEntry(
      topic: .name, title: "Sosia's name",
      what:
        "Give Sosia another name, and choose whether it answers only when it hears it. With that on, its name also wakes it, and the microphone stays on while it sleeps.",
      say: ["I'll call you Ada", "Only answer when I say your name"],
      place: .settings(.voice, .row("Answer only to its name")), rows: ["Name"],
      words: "rename call wake word hey nickname different"),
    HelpEntry(
      topic: .voice, title: "Sosia's voice",
      what: "There are several voices. Say which, or press play beside one in Settings to hear it first.",
      say: ["Change your voice", "Use the low calm woman"], place: .settings(.voice),
      words: "sound speak speaker man woman male female accent tone maeve apple deep"),
    HelpEntry(
      topic: .onlyMyVoice, title: "Only my voice",
      what:
        "Sosia ignores other people near your Mac, once you have read it a short passage. It is a filter, not a lock.",
      place: .settings(.voice, .row("Only my voice")),
      rows: ["Teach it your voice", "Your voice", "Two people at once"],
      words: "other people background noise tv family colleagues recognise learn train ignore someone else",
      limits: "Two people talking at once still confuse it."),
    HelpEntry(
      topic: .replies, title: "Spoken or on-screen replies",
      what: "Sosia speaks its answers, or shows them on the screen without a sound.",
      say: ["Stop talking, just show me", "Talk to me again"], place: .settings(.voice, .row("Replies")),
      words: "silent quiet mute speech aloud display write read text answers shut up loud meeting"),
    HelpEntry(
      topic: .captions, title: "Captions of what is said",
      what:
        "A box under the island with the last lines said, yours and Sosia's. Also \"Show Transcript\", under More in the menu.",
      say: ["Show the transcription", "Hide the transcription"], place: .settings(.voice, .row("Show what is said")),
      words: "transcript subtitles text history conversation read what I said"),
    HelpEntry(
      topic: .sleep, title: "When Sosia goes to sleep",
      what:
        "After a quiet spell Sosia sleeps by itself, and the microphone goes off unless it answers to its name. You can choose how long, or never. To put it to sleep now, press the wake shortcut again, or choose Sleep in the menu.",
      place: .settings(.working, .row("Sleep when quiet")),
      words: "timeout turns off itself disappears always on stay awake keep listening switch off close goodbye"),
    HelpEntry(
      topic: .carryOn, title: "Carrying on after sleep",
      what: "Woken within the time you choose, Sosia still knows what you were talking about.", say: ["Carry on"],
      place: .settings(.working, .row("Remember after sleep")),
      words: "resume continue forget forgot conversation memory context last time earlier new chat"),
  ]

  private static let screen: [HelpEntry] = [
    HelpEntry(
      topic: .explain, title: "Asking about what is on the screen",
      what: "Sosia reads the window in front. Put the pointer on something, or select some text, and say \"this\".",
      say: ["What does this do?", "Make this shorter", "What's on my screen?"],
      words: "see look read explain summarise understand page pdf picture what is translate selected",
      limits: "It never reads the apps you hid, or password managers."),
    HelpEntry(
      topic: .operate, title: "Working your apps",
      what:
        "Sosia clicks, types, opens and scrolls in any app while you watch. It asks before steps that can't be undone, unless you let that kind through in Settings, Approvals.",
      say: ["Open my last invoice and rename it", "Fill in this form with my notes"],
      words: "control click press type do for me automate use app website browser safari open window form email send",
      limits: "It never handles passwords or payment details."),
    HelpEntry(
      topic: .point, title: "Pointing, drawing and leaving notes",
      what:
        "Sosia points at things, circles them, and writes notes on the screen in any colour, font or size. Say \"clear the screen\" to take them away.",
      say: ["Show me where the export button is", "Put a note next to this"],
      words: "arrow circle highlight mark sticky note write on screen annotate remove clear where is button"),
    HelpEntry(
      topic: .teach, title: "Teaching you an app",
      what: "Sosia shows one step, waits for you to do it, checks it and shows the next.",
      say: ["Teach me how to cut a clip in this app"],
      words: "tutorial lesson learn guide walk through step by step training"),
    HelpEntry(
      topic: .appGuides, title: "Learning an app from the web",
      what: "Sosia reads up on an app it doesn't know well, and keeps what it learnt as a guide on this Mac.",
      say: ["Research how to do this in Blender"], place: .settings(.guides, .group("App guides")),
      words: "research look up read online documentation learnt knowledge delete web search internet"),
    HelpEntry(
      topic: .diagrams, title: "Drawing diagrams",
      what: "Boxes and arrows, drawn as you talk: in Excalidraw or draw.io when one is in front, else on the screen.",
      say: ["Draw how a login works"], words: "chart flowchart whiteboard sketch map architecture excalidraw"),
    HelpEntry(
      topic: .pictures, title: "Drawing pictures",
      what:
        "A picture with curves and colours: in Excalidraw or draw.io when one is in front, else on your screen. Ask how something works, and it opens Excalidraw and explains it as it draws.",
      say: ["Draw a rabbit on my screen", "Draw me how tides work"],
      words:
        "explain teach show how it works lesson talk through sketch doodle cartoon animal illustration art pencil paint picture logo icon excalidraw"
    ),
    HelpEntry(
      topic: .undo, title: "Taking it back",
      what: "Puts back the fields, switches and text that the last job changed, and says what it can't.",
      say: ["Undo that"],
      words: "revert restore mistake wrong put back reverse", limits: "A message that was sent can't be taken back."),
    HelpEntry(
      topic: .tabs, title: "The tabs it opens",
      what:
        "A page opened only to look something up closes by itself once you have your answer. One you asked to see stays, and so does one you have clicked or scrolled in.",
      say: ["Close the tabs you opened", "Keep that page open"],
      words: "tab browser page website clutter tidy left leave open close many Chrome Safari",
      limits: "It never closes a tab of yours. A page alone in a Safari window stays."),
    HelpEntry(
      topic: .music, title: "Music",
      what: "Plays, pauses and skips in Spotify or Music.", say: ["Pause the music", "Skip this song"],
      words: "song tunes play next spotify apple playlist track volume"),
    HelpEntry(
      topic: .pace, title: "How fast Sosia works",
      what: "How fast it moves and types. What you say lasts until it sleeps; the setting lasts.",
      say: ["Go faster", "Slow down"], place: .settings(.working, .row("Pace")),
      words: "speed quick slow slower typing pointer"),
    HelpEntry(
      topic: .screens, title: "Which screens Sosia uses",
      what: "Every display, or only one.", say: ["Use this screen only", "Use both screens"],
      place: .settings(.working, .row("Screens it may use")), words: "monitor display second external laptop limit"),
    HelpEntry(
      topic: .hiddenApps, title: "Apps Sosia never looks at",
      what:
        "Sosia doesn't read them, leaves them out of its pictures and does nothing in them. Password managers always are.",
      place: .settings(.working, .group("Apps Sosia never looks at")),
      words: "hide private exclude block bank ignore secret not see stop looking"),
  ]

  private static let cards = [
    HelpEntry(
      topic: .cardSize, title: "Size of cards",
      what:
        "Makes the cards bigger or smaller, a camera's picture too: the one on screen by asking, or every one in Settings.",
      say: ["Make it bigger", "Make the camera 60% of my screen", "Always show cards larger"],
      place: .settings(.widgets, .row("Size of cards")),
      words: "widget resize zoom large small full screen enlarge shrink text readable")
  ]

  /// An entry for each kind of widget, by the kind's own title.
  private static func entry(_ kind: WidgetKind) -> HelpEntry {
    let (topic, say, words): (HelpTopic, [String], String) =
      switch kind {
      case .weather: (.weather, ["Will it rain tomorrow?"], "forecast temperature sun brolly cold umbrella widget")
      case .news:
        (
          .news, ["What's in the news?", "FT markets", "Open the second one", "Read them to me"],
          "headlines financial times ft bbc npr paper rss feed stories subscription widget"
        )
      case .money: (.money, ["What's 40 pounds in euros?"], "exchange rate convert dollars euros pounds money widget")
      case .trip:
        (
          .trip, ["How do I get to Brighton by train?", "What leaves King's Cross next?"],
          "train times timetable bus tube walk drive cycle route map travel transport journey widget"
        )
      case .flight: (.flight, ["Is BA117 on time?"], "plane delayed landed flightaware key airport widget")
      case .fares:
        (.fares, ["How much is it to fly to New York in February?"], "cheap plane ticket cost holiday fly widget")
      case .location: (.location, ["What's the weather here?"], "here near me where am I know gps place widget")
      case .written: (.written, ["Show me a table of these prices"], "graph compare plan chart widget card")
      case .timer: (.timer, ["Set a timer for ten minutes"], "alarm countdown stopwatch egg minutes widget")
      case .list: (.list, ["Make me a packing list"], "checklist tick shopping todo widget")
      case .time: (.time, ["What time is it in Tokyo?"], "clock zone abroad widget")
      case .mac: (.mac, ["How much battery is left?"], "storage memory disk space computer battery widget")
      case .day: (.day, ["What's on today?"], "agenda meetings appointments events schedule calendar widget")
      }
    let card = " A small card opens with the answer. Drag it anywhere, or close it with its ×."
    let what =
      switch kind {
      case .location: "Lets the other widgets answer about \"here\"."
      case .day: "Your events for a day. macOS asks you once." + card
      case .news:
        "The headlines on a card, from the papers you turn on: the Financial Times, BBC News, NPR or a site you add. Click one, or say its number, to read it in your browser. Your model never gets them."
      default: kind.detail + "." + card
      }
    return HelpEntry(
      topic: topic, title: kind.title,
      what: what,
      say: say, place: kind == .news ? .connectors("News") : .settings(.widgets, .row(kind.title)), words: words,
      limits: kind.disclosure.map {
        "Turned on, it sends \($0.brief)." + (kind.needsKey ? " It needs your own free key." : "")
      })
  }

  private static let work: [HelpEntry] = [
    HelpEntry(
      topic: .backgroundTasks, title: "Work in the background",
      what:
        "Long work in another app goes on as a task with its own icon by the island, while you do something else. Sosia tells you when it is done or needs you.",
      say: ["Do that in the background", "How's it going?"],
      words: "parallel meanwhile long multitask while I work task icon"),
    HelpEntry(
      topic: .codingAgents, title: "Having an app or website made",
      what:
        "Your own coding agent builds it in a new folder: \(agents). It starts only on Return or a click. A card shows how far it is. One that isn't set up yet gets a card that sets it up. Talk a change through with Sosia, then say to tell it that: you see the list and send it with one press. Ask what it is working on, what is left, or to see it.",
      say: [
        "Make me an app that shows the tide times", "Go back to Tide and add a dark mode", "Tell Claude Code that",
        "What's it working on?", "Show me how it looks",
      ],
      place: .settings(.model, .row("Projects folder")),
      words:
        "build code program website script project develop create agent commit git",
      limits:
        "It uses your plan with that agent, or the model you chose in OpenCode or Hermes. What is in the project goes to that model's maker."
    ),
    HelpEntry(
      topic: .inOtherWords, title: "Saying what's wrong when you don't know the word",
      what:
        "Say what you see or feel: \"the foot slides\", \"it feels cramped\". Sosia finds what the trade calls it and what it could be, and shows them beside your own words. One press sends all of it to the agent. Say \"no, only when it goes uphill\" to put it right.",
      say: ["The foot shouldn't slide", "It feels cramped", "What's that called?"],
      words: "in other words term translate jargon proper name describe explain feedback vague complaint feels off",
      limits: "What it could be is a guess: Sosia sees the screen, not the code."),
    HelpEntry(
      topic: .review, title: "Going through something together",
      what:
        "Say \"review this with me\", then use your site, slides, app or game and say what you notice. Sosia keeps each thing with a picture and its place. \"Finish the review\" shows the list, to change and send to a coding agent. Or say \"you fix it\": the list steps aside while Sosia changes your slides, document or site builder itself, then shows each place before and after. It is kept on this Mac.",
      say: ["Review this with me", "Drop that one", "Finish the review", "You fix it", "Send it to Claude Code"],
      words:
        "feedback fix yourself go through walk through critique check list notes pins remarks website slides deck pause",
      limits:
        "Each remark goes to your model with a picture of that window, in a browser of the page alone without your tabs and bookmarks, and in a game eight moments from the last seconds, which are kept in memory only. A site made of code has to go to a coding agent: in the browser there is nothing to change. Sosia does nothing in your apps while a review is on: pause it first."
    ),
    HelpEntry(
      topic: .presenting, title: "Presenting a deck or a product",
      what:
        "Give Sosia your documents and say \"make a demo of our app for the board\", or \"present this deck\". It writes a script: slides, a live product, or two that work together. Its window, under More, Presentations in the menu, shows what the room sees at each line, to change and approve. Anybody can ask it by name. After the last scene it stays for questions until you press End. For a video, choose Recording.",
      say: [
        "Make a demo of our app for the board", "Present this deck", "Make the second scene shorter",
        "Spend longer on the rota", "Present the deck, then show the app", "Show how the two apps work together",
        "We have five minutes", "Sosia, how do the two work together?", "Sosia, go on",
      ],
      words:
        "presentation demo diagram draw drawing technical slides keynote powerpoint pdf pitch walkthrough board meeting script rehearse talk show questions answers architecture code repo video record live audience tabs two products integration end closing key brief focus emphasis shorter longer change line lock picture closing",
      limits:
        "It shows and touches only the apps and sites in the script; the rest of that screen is dark. With several products each gets its own browser tab, opened before it begins; sign in to them first. What sends, pays or deletes still asks you. A click or a key pauses it. Slides are shown as pages, without their animations. What it reads in your documents and code goes to your model, and everybody there hears the answers; keys and hidden files are left out. Its views on what to do are suggestions. Asked how something works, it draws a diagram as it explains, then goes back. Checking the steps takes a picture at each line, kept beside the script on this Mac; a step that doesn't work it corrects itself, from what the page says, and checks again, for you to keep or undo. If a page doesn't come in front of people, it shows that picture and says so."
    ),
    HelpEntry(
      topic: .watching, title: "Watching a video together",
      what:
        "With a video playing in front, say \"watch this with me\". Sosia listens to that app and looks up what is claimed, soon after it is said. One note beside the video says right, nearly, not right or can't tell, with the source, and rewrites itself as it goes. At the end it lists every claim, until you close it.",
      say: [
        "Watch this with me", "Check what they say", "Sosia, what did they say about batteries?",
        "Stop watching",
      ],
      words:
        "video youtube film fact facts checker true truth claims comment commentary talk lecture podcast stream documentary debate follow listen note summary limit",
      limits:
        "It ends when you say \"stop watching\", close the note or the app, or after ten quiet minutes, and after four hours at most. It hears the whole app, so music in another tab is heard too. It says nothing aloud meanwhile, and answers in writing. While the video plays, say its name first; paused, just talk. If it can't tell you from the video it asks you to say it again. It doesn't go to sleep by itself meanwhile. Each check is a request to your model with a web search, as many as there are claims, so a long video uses more of your plan. The sound becomes words on this Mac; the parts it checks go to your model, which searches the web. Your model must be able to search, or another in Settings that can does it. It can mishear a number, and an answer can be wrong: the source is there to read. Nothing is saved, and the words go when the note does."
    ),
    HelpEntry(
      topic: .agentSessions, title: "What your coding agents are doing",
      what:
        "A card of your open Claude Code sessions, and the last hour's in Codex, Grok Build and OpenCode. Click one to go to it.",
      say: ["What's Claude Code working on?", "Does anything need me?"],
      words: "sessions status busy waiting done list",
      limits: "Only Claude Code says whether it works or waits. Hermes can\'t be listed."
    ),
    HelpEntry(
      topic: .jobsAtOnce, title: "Jobs at once",
      what:
        "How many projects your coding agents may work on at the same time, from one to six. Each project has one agent at a time.",
      say: ["Get Codex to make a timer while Claude Code works"],
      place: .settings(.model, .row("Jobs at once")),
      words: "two both several agents parallel side by side together limit number second job busy",
      limits: "Two jobs with one agent use up its plan sooner."),
    HelpEntry(
      topic: .projectsFolder, title: "The projects folder",
      what: "Where new projects go, and where Sosia finds yours by name.",
      place: .settings(.model, .row("Projects folder")),
      words: "location directory save developer change repositories where are my projects"),
    HelpEntry(
      topic: .codingNotices, title: "Being told when Claude Code needs you",
      what:
        "A card, when one of your own sessions has waited 20 seconds and isn't in front. It needs that app's notices added first, in the same place.",
      place: .settings(.model, .row("Tell me when Claude Code needs me")),
      words: "hook notification notify waiting codex alert permission terminal"),
    HelpEntry(
      topic: .standingOrders, title: "Tell me when",
      what:
        "Sosia watches for something and shows a card when it happens, asleep or awake: an export, a time of day, a message, a machine at home.",
      say: ["When the export finishes, tell me", "Every weekday at nine, tell me to stretch"],
      place: .settings(.guides, .row("Use standing orders")),
      words: "notify alert remind watch schedule repeat automatic finished notification standing order later"),
    HelpEntry(
      topic: .messages, title: "Messages from people",
      what:
        "Sosia tells you when somebody writes, and sends your answer while the app stays behind yours. At first it sends when you clearly asked for it, and asks when unsure. Settings, Approvals can make it always ask.",
      say: ["Tell me if Bob messages me on WhatsApp", "Tell him yep"],
      place: .settings(.guides, .row("Use standing orders")),
      words: "whatsapp chat reply text imessage slack answer notification", limits: "The chat app must be open."),
  ]

  /// The agents a project can be handed to, by name.
  private static let agents = CodeAgent.allCases.map(\.name).formatted(
    .list(type: .or).locale(.init(identifier: "en_GB")))

  private static let things: [HelpEntry] = [
    HelpEntry(
      topic: .home, title: "Your home",
      what:
        "Lights, heating, speakers, blinds, plugs and locks, through your own Home Assistant. Lights and speakers go at once; locks, doors and plugs ask.",
      say: ["Turn the kitchen lights down", "Tell me when the washing is done"], place: .connectors("Home Assistant"),
      words: "smart hue alexa echo sonos lamp thermostat lock heating bulb kitchen bedroom",
      limits: "What Home Assistant doesn't have, Sosia can't reach."),
    HelpEntry(
      topic: .cameras, title: "Your cameras",
      what: "A camera's live picture on a card, once Home Assistant has it. The model never sees it.",
      say: ["Show me the front door"], place: .connectors("Home Assistant"),
      words: "ring doorbell video live see door cctv",
      limits: "Picture only, without sound."),
    HelpEntry(
      topic: .connectors, title: "Your other services",
      what:
        "Press Connect, sign in in your browser, and ask: \(services), or your own connectors. Looking things up doesn't ask; changing things does.",
      say: ["Add oat milk to my shopping list in Todoist", "Show me my connectors"], place: .connectors(),
      words: "integration plugin mcp connect sign in link account app service disconnect"),
    HelpEntry(
      topic: .reminders, title: "Reminders and calendar",
      what: "Adds reminders and events to Apple's own apps without opening them, and reads you a day.",
      say: ["Remind me to call the bank on Friday"], place: .settings(.working, .row("Reminders and calendar")),
      words: "appointment event schedule meeting add to do"),
    HelpEntry(
      topic: .findFiles, title: "Finding files",
      what: "Finds files on this Mac by name, or by the words in them.", say: ["Find the invoice from March"],
      place: .settings(.working, .row("Find files")),
      words: "search spreadsheet document saved folder spotlight lost where is my file pdf"),
    HelpEntry(
      topic: .shortcuts, title: "Your Shortcuts",
      what: "Runs the ones you add from Apple's Shortcuts app. It asks every time.",
      place: .settings(.working, .row("Your Shortcuts")),
      words: "automation apple workflow run"),
    HelpEntry(
      topic: .scripts, title: "Scripts Sosia writes",
      what: "For something quicker done by a short script. You see it whole, and it asks every time.",
      place: .settings(.working, .row("Scripts Sosia writes")),
      words: "applescript run program command terminal shell automate code"),
  ]

  private static let services = Service.all.map(\.name).formatted(
    .list(type: .and).locale(.init(identifier: "en_GB")))

  private static let memory: [HelpEntry] = [
    HelpEntry(
      topic: .notebook, title: "What Sosia remembers",
      what: "What you ask it to remember, in a file on this Mac that you can read, change or delete.",
      say: ["Remember that Priya is my accountant", "Never touch the Finance folder", "Forget that"],
      place: .settings(.guides, .row("Remember what I ask you to")),
      words: "memory notebook know about me preferences facts always never delete forget"),
    HelpEntry(
      topic: .routines, title: "Routines",
      what: "A job Sosia has just done, kept to be done again much faster. Steps that would ask still ask.",
      say: ["Save that as month-end receipts", "Do month-end receipts"],
      place: .settings(.guides, .row("Use routines")),
      words: "repeat macro again workflow save automation same"),
    HelpEntry(
      topic: .diary, title: "What Sosia did",
      what:
        "Ask what it did. With the diary on, it keeps a line for each job in a file on this Mac; off, it knows only what it did since it was opened.",
      say: ["What did you just do?", "What did we do on Tuesday?"],
      place: .settings(.guides, .row("Keep a diary of jobs")),
      words: "history log done today list yesterday earlier record activity past"),
  ]

  private static let sosia: [HelpEntry] = [
    HelpEntry(
      topic: .approvals, title: "What Sosia asks first",
      what:
        "When Sosia asks, only Return or a click answers, never your voice. For each kind of step, such as sending or deleting, choose always ask, ask when risky (it goes ahead if you just asked for that) or, for most, just do it. Paying, installing and permissions always ask.",
      place: .settings(.approvals),
      words:
        "permission confirm approve return stop asking every time annoying trust allow safe safety risky without asking"
    ),
    HelpEntry(
      topic: .setup, title: "Getting Sosia ready",
      what:
        "Hearing and the voice are downloaded once, a plan's program is installed and signed in to at a click, and Sosia should be in the Applications folder. What is left to do is at the top "
        + "of This Mac, and goes from there when it is done.",
      place: .settings(.mac, .group("Get Sosia ready")),
      rows: ["Hearing and voice", "Move Sosia to Applications", "A model to think with", "Or use another"],
      words:
        "set up install program sign in plan download first start new begin speech files applications folder"
    ),
    HelpEntry(
      topic: .permissions, title: "What macOS must allow",
      what:
        "The microphone, to hear you; Accessibility, to read and work apps; Screen Recording, to see the screen; and sometimes Input Monitoring, to notice when you take over. \"Allow everything in one go\" takes you through what is missing.",
      place: .settings(.mac, .group("Permissions")), rows: ["Allow everything in one go"],
      words:
        "access denied microphone accessibility screen recording privacy not working can't hear can't see allow grant fix"
    ),
    HelpEntry(
      topic: .model, title: "The model Sosia thinks with",
      what:
        "Choose how Sosia reaches its model, by a plan or with a key, then the model and its effort. Changes count from the next wake. \"Add another model\" takes most others, on the web or on your Mac.",
      place: .settings(.model), rows: ["Model", "Effort", "API key", "Fast mode"],
      words:
        "install sign in update ai brain llm smarter faster effort key subscription plan switch local opus sonnet gpt "
        + Connections.all.map(\.name).joined(separator: " ")),
    HelpEntry(
      topic: .usage, title: "How much of your plan is used",
      what:
        "Bars under the model in use, when its maker tells Sosia. Sosia itself is free; the model counts on your plan or key.",
      place: .settings(.model),
      words: "limit cost price tokens run out quota billing money free pay expensive charge"),
    HelpEntry(
      topic: .privacy, title: "What leaves this Mac",
      what:
        "Your voice stays here: hearing and speaking both run on this Mac. The words go to the model you chose, with pictures of the screen when it looks. So does what it looks up for you, such as your notebook, your home's device names, files found or a day's events. A widget or service you turned on gets its own question. Nothing goes to Sosia's maker.",
      place: .settings(.widgets),
      words: "privacy data send record recording listen cloud private secure spy store who sees"),
    HelpEntry(
      topic: .colour, title: "Sosia's colour",
      what: "The orb, the light round the screen and the pointer all take the colour you pick.",
      place: .settings(.look),
      words: "color theme look appearance orb edge light pointer blue green pink red change"),
    HelpEntry(
      topic: .startAtLogin, title: "Opening Sosia by itself",
      what: "Sosia can open when you log in to the Mac.", place: .settings(.mac, .row("Start when you log in")),
      rows: ["Allow Sosia in Login Items to finish"], words: "startup launch boot automatically login restart"),
    HelpEntry(
      topic: .hints, title: "Hints for somebody new",
      what:
        "A hello at the first wake, then a line now and then for a week, each once. \"What Can Sosia Do?\", under More in the menu, shows things to say at any time.",
      say: ["What can you do?"], place: .settings(.mac, .row("Hints in the first days")),
      words: "tips suggestions examples ideas new beginner stop turn off annoying"),
    HelpEntry(
      topic: .recordings, title: "Showing Sosia in recordings",
      what:
        "Screen recordings, screenshots and screen sharing leave Sosia's island, cards and marks out, until this is turned on. Then whoever sees them sees what the cards say too.",
      place: .settings(.mac, .row("Show Sosia in recordings")),
      words: "record video film screenshot capture share screen zoom teams quicktime invisible missing hidden demo",
      limits: "Sosia itself never sees its own cards, on or off."),
    HelpEntry(
      topic: .version, title: "This version, and reporting a problem",
      what:
        "Sosia is in beta: expect bugs. \"Report a problem\" opens its page for them. It doesn't update itself: a newer version is downloaded from its releases page.",
      place: .settings(.mac, .row("Sosia is in beta")),
      words: "update upgrade new latest bug broken feedback issue beta version number crash"),
    HelpEntry(
      topic: .hotkeys, title: "Keyboard shortcuts",
      what: "The keys for waking, muting, typing, holding to talk and stopping.",
      place: .settings(.mac, .group("Shortcuts")),
      words: "hotkey key combination keys press control space"),
  ]
}
