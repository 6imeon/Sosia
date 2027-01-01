# Installing Claude Code and Codex from inside Sosia

1 January 2027. Somebody new to Sosia had only the Claude desktop app. Settings sent them to a web page, then to Terminal.
Can Sosia do both steps at a click? Yes. Everything here was tried in empty, pretend home folders.

## Claude Code

| Question | Answer |
|---|---|
| Is the desktop app enough? | No. Its documentation doesn't say that it installs the CLI or shares its sign-in. It keeps a copy of its own in its support folder, but nothing documents that, so Sosia doesn't use it |
| The installer | `https://claude.ai/install.sh`, the documented one. There is no `.pkg` or `.dmg` |
| Does it need a terminal? | No. With no terminal, no input and a bare environment it ends well, in 8 seconds here |
| What it does | Downloads about 340 MB to `~/.claude/downloads`, checks it against its maker's checksum, and puts it at `~/.local/bin/claude`. It changes no shell settings. Sosia looks in that folder already |
| Who signed it | Anthropic (team `Q6L2SF6YDW`), notarised by Apple |
| Updates | It updates itself. Running the installer again brings the newest |
| Signing in | `claude auth login` needs no terminal either. It opens the browser itself, hears from the page on a local port, and ends. Sosia sees neither the address nor the login |
| Which plans | Pro, Max, Ultra, Team, Enterprise or a Console account. The free plan doesn't include Claude Code |
| May another app do this? | Nothing was found that forbids it. The program is unmodified and keeps its own login |

## Codex

| Question | Answer |
|---|---|
| Is the ChatGPT app enough? | Yes, it holds a copy of `codex`. Without the app, the installer is the shorter way |
| The installer | `https://chatgpt.com/codex/install.sh`, with `CODEX_NON_INTERACTIVE=1` so that it asks nothing |
| What it does | Downloads about 180 MB, which is 436 MB on disk, and puts it at `~/.local/bin/codex`. It adds that folder to the path in `~/.zprofile` |
| Who signed it | OpenAI (team `2DC432GLL2`) |
| Signing in | In the browser, through its own app server, as before (plan 47) |

Sources: the setup, authentication and CLI reference pages at [code.claude.com](https://code.claude.com/docs/en/setup), and the
two installers, read whole.
