# Plan 124: Claude Code and Codex, installed from Settings

A friend of the owner's installed Sosia with only the Claude desktop app on their Mac. "Get Claude Code" opened a web page, and
signing in meant typing in Terminal. Now it is one click. The owner chose to put it into 0.1.7, not a new version. Research: `docs/research/installing-claude-code.md`.

## What it does

1. "Get Sosia ready" (and the Model page) says that the plan needs Claude Code, how big it is, who it comes from, and that the
   free Claude plan won't do. The button is "Install".
2. A click runs the maker's own installer out of sight. The row says how much has come. "Cancel" stops it, and so does closing the window.
3. The sign-in page then opens in the browser by itself. Once the owner has signed in there, the row says Ready.
4. If it fails, the row says so, with "Install" to try again and "Its page" for the maker's page.
5. One that is too old has "Update", which does the same.

Codex gets the same. Its sign-in was in the browser already.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Where does it run? | Out of sight, with its progress in the row | Terminal is what stopped people. Plan 92's card for coding agents still uses Terminal, in sight |
| Which program? | The maker's newest, by the maker's documented script | Sosia brings and pins none: it isn't a dependency of ours |
| By voice? | No, only a click in the window | Installs never start by voice (SPEC §11) |
| What does the script get? | The home folder, the user's name and the system's own programs. No keys | As the brain's own process does |
| Is the program checked? | By its installer, against its maker's checksum. Sosia doesn't check the signature again | Script and program come from the same maker over https, as they do in Terminal |
| The login | Stays in the maker's program. What it prints is let go unread | SPEC §11 |
| How long? | An hour for the installer, for slow connections; ten minutes for the sign-in | |
| The desktop app's own copy of Claude Code | Not used | Nothing documents it |

## Checklist

- [x] The maker's installer on `Connection`, for Claude Code and Codex
- [x] It runs without a terminal, without keys, can be given up, and stops all it started
- [x] How much has come, for Claude Code. Codex's installer uses a folder with no fixed name, so its row says only that it can take
      a few minutes
- [x] Claude Code signs in through the browser, without Terminal
- [x] One click goes on from installing to signing in, and then the plan is in use
- [x] "Install", "Update", "Sign in" and "Cancel" in "Get Sosia ready" too, with "Or use another"
- [x] What Sosia says aloud points to Settings, not to Terminal
- [x] Both real installers run through this code in empty home folders: 9 seconds and 5 seconds, and both programs start
- [x] README, SPEC §7.2 and §11, the handbook, what's new
- [x] Full check
- [x] Reviewed
- [ ] Tried on a Mac or an account without Claude Code: install, sign in, talk
- [ ] The set-up steps on the site

## Code review — 1 January 2027, against 919acff

### Fixes
- [x] [Correctness] Another model chosen during an install was overridden once the sign-in ended. The choice stands now
- [x] [Correctness] Quitting Sosia or closing the window left an install or a sign-in running. Both stop it now
- [x] [Correctness] Installing a second plan stopped the first without a word. The other buttons wait until one is done
- [x] [Correctness] Giving up left half a program behind, and the next try counted it. It is removed, and only new files count
- [x] [Correctness] A Claude Code that was slow to answer was called "not installed". It is "didn't start in time" now
- [x] [Correctness] An install that ended well, with a program slow to answer, was called a failure. It goes on to the sign-in
- [x] [Correctness] A cancelled sign-in left its words at the foot of the window
- [x] [Spec] "Update" didn't say what comes, how big it is and from whom
- [x] [Standards] One way to run a program to its end, `ChildProcess.finish(within:)`, in place of two. Clearer names, and a
      README line and the handbook put right
- [x] [Standards] One button, not two, for a model that needs a key

### Not fixing
- A Mac that reaches the web only through a proxy: the installer's own download fails there, as proxy settings aren't passed on. The
  row then offers the maker's page
- The installers' addresses are in `AgentSetup` too: a feature that may not use the plans' own types. Two lines
- A sign-in that fails says so at the foot of the window, as Codex's did, not in the row: "Sign in" is still there to press
