# Connectors people can use

**Date:** 2026-12-25
**Question:** How can connectors feel finished: a logo, what you will be able to do, a Connect button, a sign-in in the
browser? Which come ready?
**Builds on:** plan 74 (a connector is a program on this Mac: name, command, secret).
**Designs:** `docs/design/connectors.html`. The owner likes C, a window of its own (25 December).

**[checked]** means tried or read at its source on this date. **[not confirmed]** means it still needs a real sign-in.

## 1. What is wrong now

| Fault | Effect |
|---|---|
| The owner needs a command and a secret from a developer page | Most people stop there |
| The list of what a connector can do is cut at 14,000 characters | Notion's own program has 24 tools; the model hears of about 8 **[checked]** |
| An answer is cut at 4,000 characters | A long page loses its end |
| "Check and add" passes with a wrong secret | The first request fails instead **[checked]** |
| Every call asks, even a search | Three questions to read one page |
| Only programs on this Mac | Notion no longer looks after its program and points to its online one |

## 2. The short answer

- Connect to each maker's own online server, with a sign-in in the owner's browser. No command, no secret, no program to
  install.
- Ready-made: **Notion, Todoist, Linear, Granola, Evernote** and **GitHub**. GitHub needs an app registered once by the owner
  of Sosia: done on 25 December.
- The program way stays, under "Something else…".
- Looking things up needs no question once connected. Adding and changing asks, until the owner says otherwise. Deleting and
  sharing always ask.

## 3. Which services let Sosia in

Each address was asked, without signing in, how an app may connect. "Open" means an app may register itself, with no
arrangement and no secret. It was tried once with a neutral name and an answer sent back to this Mac.

| Service | Address | Open | Notes |
|---|---|---|---|
| Notion | `mcp.notion.com/mcp` | Yes **[checked]** | Every plan, not guests. The owner picks a workspace, not pages |
| Todoist | `ai.todoist.net/mcp` | Yes **[checked]** | Free plan. Read-only can be chosen at sign-in |
| Linear | `mcp.linear.app/mcp` | Yes **[checked]** | Read-only and chosen teams at sign-in. No full list of tools published |
| Granola | `mcp.granola.ai/mcp` | Yes **[checked]** | Free plan: 30 days, no transcripts |
| Evernote | `mcp.evernote.com/mcp` | Yes **[checked]** | Beta. Paid plans, says its FAQ |
| Dropbox | `mcp.dropbox.com/mcp` | Answers yes | Its help page keeps it to a trusted few. Left out |
| Canva | `mcp.canva.com/mcp` | Answers yes | Its docs ask for a reviewed app. Left out |
| Atlassian | `mcp.atlassian.com` | Yes, but gave an error for a second port | Later |
| GitHub | `api.githubcopilot.com/mcp/` | No | A registered app and a code the owner types. No secret in Sosia |
| Slack | `mcp.slack.com/mcp` | No | Only apps in its marketplace or made by the workspace |
| Google Calendar, Gmail | `calendarmcp.googleapis.com`, `gmailmcp.googleapis.com` | No | 100 people at most until Google has reviewed the app. Sosia reads this Mac's calendar already |

An app that registers itself today could be refused tomorrow. Each service must be able to fail in plain words.

## 4. Signing in

What the 2026-07-28 edition of the protocol asks of an app:

1. Ask the server. It answers 401 and says where its sign-in is.
2. Read that sign-in's details. Its name must match, and it must support PKCE with S256.
3. Get an identity. Best is a small public file on Sosia's own site; next is registering on the spot. The second is being
   retired, but not before July 2027 at the earliest.
4. Open the browser. The answer comes to `127.0.0.1`, on a port open only while signing in.
5. Check the answer's mark and who sent it. Swap it for a key.
6. Send the key with each request, only to that server.

| Decision | Choice | Why |
|---|---|---|
| Identity | Register on the spot first; the public file later | It works today with nothing published |
| Way back | `127.0.0.1`, any free port | The protocol asks for it. Plan 82 has it working for Home Assistant |
| Keys | The Keychain, one entry per service | As every other key |
| Renewing | One at a time, and the new key saved before use | Notion ends the connection if an old key is used twice |
| Disconnect | Tell the service to forget the key, then delete it here | GitHub offers no way to tell it: say where to do it |
| Old and new protocol | New first, then the old greeting. Built the other way round (plan 85): a new server answers the old greeting with a plain no at once | Servers are part-way through moving |
| The code | Written here, for a fixed list of services | The official Swift package (1.0.0, 16 December 2026) needs four more packages, and its Keychain part probably fails without a paid Apple certificate **[not confirmed]** |

## 5. How others do it

| App | Worth taking |
|---|---|
| Claude | Logo, maker, a few plain abilities before connecting. Afterwards tools grouped by what they do, each allowed, asked or blocked. "Reconnect" on the row when signed out |
| ChatGPT | Four levels, from always ask to allow all. Money always asks. Offers a connector when a request needs one |
| Raycast | "Connect" when a browser sign-in follows, "Set Up" when a key is needed |
| Linear | A tile says one outcome in one sentence |
| Zapier | A connection carries its account's name |
| Apple, Internet Accounts | "Add Other Account" keeps the hard way out of sight |

What people complain of: being signed out every day, having to remove and add again to fix it, "always allow" forgotten, and
a browser that never comes back to the app.

None of the pages read shows a good waiting state. Sosia's needs three things: what it is waiting for, a way to open the page
again, and Cancel.

## 6. Safety

- What a service sends is data, never an instruction. That covers the descriptions of its tools.
- A service's own word on what is harmless isn't trusted. For the six, Sosia ships its own list of which tools read, change
  and delete. A tool that isn't on the list asks.
- Each tool's description is remembered at connecting. One that changes asks again.
- A service full of other people's words (comments, issues) could try to steer Sosia. So anything that sends outwards keeps
  asking when the step was suggested by what was read.
- A connector on the web needs `https`, and an address inside the home or this Mac is refused, unless the owner typed it.

**This changes plan 74's rule that every call asks.** It is the owner's decision.

## 7. Logos

GitHub and Linear allow their logo to show what an app works with, on conditions: unchanged, no more prominent than Sosia's
own mark, nothing that suggests a partnership. Linear doesn't want its logo joined to other graphics, so each stays on its own plain tile.
Todoist asks for a line saying it didn't make or approve the app. The logos aren't covered by Sosia's MIT licence; the notices
must say so. Notion's page and Todoist's brand page couldn't be read in full, and Granola's rules weren't looked up
**[not confirmed]**: read all three before release.

## 8. Not known until somebody signs in

- Whether each sign-in finishes with Sosia, and which edition of the protocol each server speaks.
- The exact tools of Linear and Granola, and how long the answers are.
- How often each one signs an app out.

## Sources

- Protocol: [2026-07-28 changes](https://modelcontextprotocol.io/specification/2026-07-28/changelog),
  [sign-in](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization),
  [tool notes and trust](https://blog.modelcontextprotocol.io/posts/2026-03-16-tool-annotations/),
  [Swift package](https://github.com/modelcontextprotocol/swift-sdk), [apps and sign-in, RFC 8252](https://www.rfc-editor.org/rfc/rfc8252.txt)
- Notion: [start](https://developers.notion.com/guides/mcp/get-started-with-mcp),
  [tools](https://developers.notion.com/guides/mcp/tools-faqs), [building a client](https://developers.notion.com/guides/mcp/build-mcp-client)
- Todoist: [help](https://www.todoist.com/help/articles/connect-todoist-to-an-ai-assistant-xMSzFfHng),
  [tools](https://github.com/Doist/todoist-ai)
- Linear: [docs](https://linear.app/docs/mcp), [brand](https://linear.app/brand)
- Granola: [docs](https://docs.granola.ai/help-center/sharing/integrations/mcp). Evernote: [FAQ](https://dev.evernote.com/mcp/faq)
- GitHub: [signing in](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps),
  [server](https://github.com/github/github-mcp-server), [logo](https://brand.github.com/foundations/logo)
- Left out: [Dropbox](https://help.dropbox.com/integrations/connect-dropbox-mcp-server),
  [Canva](https://www.canva.dev/docs/apps/mcp/access/), [Slack](https://docs.slack.dev/ai/slack-mcp-server/),
  [Google](https://support.google.com/cloud/answer/7454865)
- Other apps: [Claude](https://claude.com/docs/connectors/getting-started.md),
  [ChatGPT](https://help.openai.com/en/articles/20001495), [Raycast](https://manual.raycast.com/ai/model-context-protocol),
  [Linear](https://linear.app/integrations), [Zapier](https://help.zapier.com/hc/en-us/articles/8496290788109),
  [Apple](https://support.apple.com/guide/mac-help/mh35565/mac)
- Complaints: [signed out daily](https://github.com/anthropics/claude-code/issues/65036),
  [the browser not coming back](https://forum.cursor.com/t/167935)
