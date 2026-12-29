# Plan 109: Leave no tabs behind

**Date:** 2026-12-28
**Goal:** A page Sosia opened only to find something out closes once it has answered. Never one of the owner's.
**Based on:** `docs/research/browser-tabs.md`. **Needs:** nothing. **State:** Built on 28 December 2026. To be tried by the owner.

## What it does

| What happens | The tab |
|---|---|
| "What time does the museum open?" Sosia looks on its site and answers | Closes as the answer ends. The app you were in comes back to the front |
| "Open the BBC" | Stays |
| Sosia asks you something at the end | Stays until that is settled |
| You click, type or scroll in it | It is yours now: it stays |
| It paid, sent or booked something there that you were asked about | Stays, and so does the receipt it opens |
| "Close the tabs you opened" | All of Sosia's go, and only those. Ones you used or kept stay, unless you name them |
| "Keep that page open" | Stays |
| Esc twice | Nothing more is closed by itself, now or later |

## Decisions

| Question | Decision | Why |
|---|---|---|
| Who says a page is only to look at? | The model, as it opens it: `open` with `just_look` | It costs no extra round, and can't be forgotten later |
| When does it go? | When the reply has been heard to its end. A task's: when it reports that it is done. Else when Sosia sleeps. With the browser in front, once your hands have been still for a second | Then it is no longer needed, and nothing vanishes later while you read |
| How is a tab known to be Sosia's? | The browser's tabs are read before a step and after it. One that is new is Sosia's | A tab can't be told by its title or address |
| Is it the page that was opened? | Its address says so. Only a lone new tab, with nothing done by the owner, may have another: sites send you on | The owner, or another program, may open one at that moment |
| And if it can't be told? | It is left | Better a tab too many than one of yours lost |
| A tab opened by a link | If the link was in a page to look at, and the model has been told that it will go, it goes too. Else it stays until asked | "Find a good one and open it": the last page is what you wanted |
| Whose list is it? | One for Sosia and its tasks. A task's are its own while it works, and Sosia's after | "Close the tabs you opened" means a task's too |
| How is it closed? | Its own Close button, in front or not. With none: it is shown, and the menu's ⌘W is pressed once it is certain it is the one | ⌘W alone closes whatever is showing |
| The page asks "Leave site?" | Left to the owner. It isn't tried again | It may hold something they wrote |
| A browser that was closed | It brings its old tabs back, so only a tab that shows the very site opened is Sosia's | The rest are the owner's |

**Left out:** closing the owner's tabs, tidying apps and Finder windows, remembering tabs after Sosia is quit, browsers that don't list
their tabs, and a page alone in a Safari window.

## Where

| Part | File |
|---|---|
| Reading and closing tabs | `Core/Hands/BrowserTabs.swift` |
| A number for each tab, never used twice | `Base/AXKit/AXService.swift` |
| The list of Sosia's | `App/SosiaApp/Tools/OpenedTabs.swift` |
| Finding them, tidying, the `tabs` tool | `App/SosiaApp/Tools/Host/TabTool.swift` |
| Which app the owner used, and when | `App/SosiaApp/Tools/AppUse.swift` |
| Trying it on a Chrome of its own | `scripts/measure/tabs.sh` |

## Checklist

- [x] A browser's tabs read, each with a number that stays its own
- [x] A tab closed by its own button, without coming forward, and looked that it went
- [x] What a step opened found: by a link, a click or keys; from a browser that was closed
- [x] `open` takes `just_look`; what such a page opens is for looking too
- [x] Tidying when the reply is over, a task is done, or Sosia sleeps. Not after Stop
- [x] What the owner uses, or was asked about, stays
- [x] The owner's own app back in front
- [x] The `tabs` tool, for the conductor and for tasks, and the note of what is still open
- [x] The handbook, SPEC, README
- [x] Tests with a browser that isn't there; a real Chrome with `scripts/measure/tabs.sh`
- [ ] Safari, with the owner
- [ ] Tried by the owner

## Code review — 2026-12-28, against 59c4d81

One reviewer over correctness, spec and standards, told that the worst outcome is closing a tab of the owner's.

### Fixes
- [x] [Correctness] In Safari, a tab that closed made the owner's window look new, and it would have been closed. Windows no longer
  stand for pages
- [x] [Correctness] "Close all of yours" took tabs the owner had used, kept or paid in. Those now go only by name
- [x] [Correctness] A page a link opened could go as Sosia said "here it is". It stays unless the model was told of it
- [x] [Correctness] A receipt opened by a step the owner approved took the old page's mark, and went. It stays
- [x] [Correctness] A click in one window counted for a page shown in another. Only the front window counts
- [x] [Correctness] The owner's use was forgotten at Sosia's next step, or once they went to another app. Each browser's use is
  noted as it happens
- [x] [Correctness] A tab the owner had, or opened at that moment, could be taken for Sosia's. The address has to match, all of it
  when the owner's may be among them, and a browser that is starting has to have settled
- [x] [Correctness] Moving the mouse stopped the tidying for good. It waits for still hands instead
- [x] [Spec] A task's tabs couldn't be reached, nor were they closed when it failed. One list, handed over at the end
- [x] [Correctness] A browser that didn't answer read as having no tabs. Now that reading is dropped
- [x] [Correctness] After two pages the owner's app didn't come back to the front
- [x] [Spec] Pages from before Stop went after a later reply. Stop leaves them for good
- [x] [Correctness] The turn's note of tabs could be lost to a newer turn, and tidying could hold a turn up. It gives way within 0.3 s

### Not fixing
- A tab the owner used and then left within the same moment as Sosia's step may not be noticed as used. Clicks, keys and scrolls
  are noted by app, not by tab.
