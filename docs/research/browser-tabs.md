# Browser tabs: knowing which are Sosia's, and closing them

**Date:** 2026-12-28. **For:** plan 109.

The owner: "it opens tabs and when it no longer needs them it doesn't get rid of them."

## How it was

Sosia's own logs show 140 links opened and no tab closed as such. Nothing told the model to tidy up, and Sosia didn't know which
tabs were its own. ⌘W was the only way: it closes whatever is showing, which may be the owner's.

## What a browser says of its tabs

Read from Chrome through accessibility, with an empty profile of its own, on 28 December 2026.

| Question | Found |
|---|---|
| Is every tab listed? | Yes, in one row, with its title and whether it is showing. 28 of 28 when they are narrow |
| Can one be closed that isn't showing? | Yes. Each has its own Close button, and pressing it needs no focus |
| Does Chrome come forward? | No |
| How long does it take? | 3 to 6 ms to read three tabs, 9 to 13 ms for 28. About 0.23 s to close one |
| Does a tab keep its identity? | Yes, for as long as it is open. A new one appears 0.12 to 0.19 s after the link is opened |
| The page's address? | Only for the tab that is showing |

**Not measured:** Safari. It was in use on this Mac, and there is no way to run a second one with an empty profile. It shows no row
of tabs for one page, so there Sosia finds no tab to close: a page that is alone in its window stays. Letting the window stand
for the page was tried and taken out: when a second tab closes, the owner's own window would look new.

## Ways considered

| Way | For | Against |
|---|---|---|
| **Accessibility (chosen)** | Works with the permission Sosia has, in any browser that lists its tabs | Each browser's tree is a little different |
| AppleScript | Chrome gives each tab a number | macOS asks the owner again for each browser. Firefox has none |
| ⌘W | Works everywhere | Closes whatever is showing |
| An extension | Knows everything | Something to install in each browser |

## When is a tab no longer needed?

Only the model knows why it opened a page, and it knows as it opens it. So it says so then (`just_look`), and Sosia does the closing
itself. Asking the model to close it at the end would cost another round of 1 to 2 seconds in every such turn, and it would
sometimes forget.
