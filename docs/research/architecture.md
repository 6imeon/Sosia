# A clean layout for the code

**Date:** 2026-12-25
**Question:** How should the folders be laid out so that anybody can tell what is where, and what would it take without
breaking anything?
**Starting point:** the owner's sketch: `App`, `Features`, `Core`, `Base`, `DevTools`.

**[tried]** means done in a throwaway copy of the repo on this date. **[counted]** means measured by a script that looks for
each type's name in the other files. It misses calls to methods added in extensions, so the compiler has the last word.

## 1. The short answer

- The sketch works. Moving the folders takes 385 file moves and small edits to eight other files. No moved file changes
  **[tried]**.
- Moving folders makes things easy to find. It doesn't untangle them. Inside the app, every folder but
  `Scorecard` hangs in one loop: each reaches all the others in the end **[counted]**.
- Untangling is smaller than it looks: fourteen files in the wrong folder, then eight names to cut **[counted]**.
- The biggest single problem isn't a folder. `SosiaToolHost.swift` is 4,140 lines, and 22 of the last
  40 commits to `Sources` touched it.

## 2. What is there now

| Part | State |
|---|---|
| The 11 libraries (`AudioIO`, `Brain`, `Eyes`…) | Good. Each is its own target, so the compiler stops a wrong import |
| `Sources/` | 18 folders side by side: libraries, the app and development tools mixed |
| `SosiaApp` | 145 files, 33,657 lines: nearly half of `Sources`. One target, so any file can use any other |
| `SosiaApp/Tools` | 25 files, 9,839 lines. Uses ten of the other folders, and eight use it |
| `Tests/SosiaAppTests` | 59 files, no folders |

Some folders are nearly free already. `Setup` and `Coding` use only the log, and `Diagram` uses one type from `Tools`.

## 3. What others say

| Source | What it says | For Sosia |
|---|---|---|
| Robert C. Martin, [The Clean Architecture](https://blog.cleancoder.com/uncle-bob/2012/08/13/the-clean-architecture.html) | "Source code dependencies can only point inwards." Four layers isn't a rule | The arrows matter more than the folder names |
| The same, [Screaming Architecture](https://blog.cleancoder.com/uncle-bob/2011/09/30/Screaming-Architecture.html) | The top folders should tell readers about the system, not its frameworks | `Features/Home`, `Features/Connectors`: yes. `Models`, `Views`, `Helpers`: no |
| Tuist, [The Modular Architecture](https://tuist.dev/docs/guide/scale/tma-architecture) (read on a mirror) | With all the code in one target "it is very easy to build implicit dependencies". A feature is up to five targets | The warning fits. Five targets a feature is for big teams |
| Point-Free, [isowords](https://github.com/pointfreeco/isowords) | 86 modules; features are built without the whole app | Possible, but far more than Sosia needs |
| Apple, [`sources`](https://developer.apple.com/documentation/packagedescription/target/sources) | A target can list several folders under its path | `App/SosiaApp` and `Features` can stay one target **[tried]** |
| Swift, [SE-0386](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0386-package-access-modifier.md) | `package` lets modules of one package see each other's code without `public` | Makes real modules cheaper, if wanted later |
| Ole Begemann, [Git and file renaming](https://oleb.net/2025/git-file-renaming/) | Rename in a commit of its own, apart from edits to the file | Keeps each file's history |

## 4. The layout

The rule: **a folder may use what is below it, never what is above.**

```
Sources/
├── App/          puts everything together
│   ├── Sosia         the program's first line
│   └── SosiaApp      menu, Settings, Setup, Talk, Tools, Scorecard
├── Features/     what Sosia can do, one folder each
│   ├── Coding  Connectors  Diagram  Home  Jobs  Learning  Memory  Widgets
│   ├── Routines      new: routines, standing orders, "tell me when Bob writes"
│   └── Shared        new: the few things that two or more features use
├── Core/         Brain  Eyes  Hands  Listener  Overlay  Speaker
├── Base/         AudioIO  AXKit  Safety  SpeechModels  WidgetFacts
└── DevTools/     sosia-axprobe  sosia-chat  sosia-say  sosia-sim  SpeechBench
```

Where it differs from the sketch, and why:

| Difference | Why |
|---|---|
| `Tools` and `Scorecard` are in `App/SosiaApp` | The sketch leaves them out. `Tools` joins the model to every feature, which is the app's job |
| The `Widgets` library is in `Base`, renamed `WidgetFacts` | There are two things called Widgets: the library with the facts, and the app's folder that shows them. `Overlay` (Core) uses the library, and Core may not look up at Features |
| `Features/Routines` | `Memory` holds three files that aren't memory. They are why `Memory` and `Home` need each other |
| `Features/Shared` | The log, the Keychain, and the Settings rows that Connectors also uses. Only for what two features use |

`Core` and `Base` already follow the rule. `Features` doesn't yet.

## 5. The trial

In a copy, with `Package.swift` edited to match:

| Check | Result |
|---|---|
| Debug build, warnings as errors | Built the first time |
| Tests, before mending any path | 11 of 12 groups passed. One test names folders by path and failed, as it should |
| Tests, after mending the paths | 12 of 12, and lint |
| Release build | Built. The same resource files as in the installed app |
| Git | All 385 moved files seen as renames, 100% alike |

The copy moved `Widgets` to `Base` but didn't rename it, and left the tests' folders alone. No app was packaged, signed or
opened from it.

## 6. What could break without a sound

| Trap | What would happen | What to do |
|---|---|---|
| `.gitignore` and `check-staged.sh` let voices through by path | A new voice would be left out of a commit, or refused | Change both paths |
| `ConnectionTests` lists folders by path | It fails, so it would be seen | Change one line |
| Speech models aren't in Git (`*.onnx`) | On this Mac they move with the folder. In another clone they stay behind in the old one | Run `fetch-models.sh` there |
| `bench_notes.py` reads files **from an old commit** | With new paths it would find nothing | Leave its paths alone |
| `Package.swift` without `exclude` | A warning about 243 files | Name the other folders in `exclude` |
| Old plans name old paths | They are records of their day | Leave them. Change README, SPEC §5 and `CLAUDE.md` |

What can't be affected: permissions, settings and Keychain entries go by the app's identity, which doesn't change.

## 7. The arrows that point the wrong way

Today 24 names from `App` are used by 18 feature files **[counted]**. Moving these files clears most of them:

| File | From | To |
|---|---|---|
| `StandingOrders`, `Routines`, `MessageWatch` | `Memory` | `Routines` |
| `HomeWatch` | `Home` | `Routines` |
| `ChatView` | `Tools` | `Routines` |
| `Connectors` | `Tools` | `Connectors` |
| `BrowserSignIn` | `Connectors` | `Shared` |
| `Log`, `APIKeyStore` | the app's top folder | `Shared` |
| `SettingsParts` | `Settings` | `Shared` |
| `ToolArgs`, `DoneCheck`, `StepList` | `Tools` | `Shared` |
| `ReplyTagReader` | `Talk` | `Shared` |

Eight names are then left, and each needs a small edit:

| Name | Used by | The cut |
|---|---|---|
| `SosiaToolHost` | Seven files | Two helpers for words and dates move to `Shared`. The tool halves of `Connectors` and `StandingOrders` stay in `Tools`. `JobSession` gets a protocol for the few things it asks of the host |
| `ConnectEnd` | The Connectors window | Move it beside the window |
| `Doors`, `SettingsStore`, `SettingsWindow` | The Connectors window | Hand in what it needs when the app makes it |
| `TalkWords` | `WidgetHost` | Hand in the words |
| `TaskPlan`, `ToolSchemas` | `Shared` | Move the part that is needed |

After that the features lean on each other one way: `Learning` on `Jobs`; `Jobs` on `Coding`, `Routines` and `Memory`;
`Widgets` on `Routines` and `Memory`; `Routines` on `Home` and `Memory`; `Connectors` on `Home` and `Memory`; `Home` on
`Memory`.

## 8. Should each feature be its own module?

Not now. For: the compiler would keep the rule. Against: hundreds of declarations would need `package` in front of them, for
no change the owner would notice. A test can keep the rule in the meantime. Once the arrows are clean, a feature can become a
module on its own, starting with `Coding` and `Diagram`.
