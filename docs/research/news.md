# News on a card

**Date:** 2026-12-31
**Question:** "What's the latest news?" shows the top headlines on a card. The Financial Times for those who subscribe, and
something free. Nothing is stored. By an API, by feeds, or from recorded web traffic (HAR)?
**Designs:** `docs/design/news.html`. The owner chose B, the BBC with NPR beside it, and the myFT link as an option.

**[checked]** means tried on this date. **[second-hand]** means read about, not at its source: the FT, the BBC, the Guardian and
Sky refuse the page reader used here, so their own terms were **not read**. Somebody should read them before this is released.

## 1. The short answer

- Use the feeds (RSS) the publishers offer. They give the headline, a line about it, the time, the link and sometimes a
  picture.
- **The headlines never go to the model.** Sosia fetches them, draws the card, and opens or reads out the one asked for. The FT
  says its content may not be used for AI at all (§2). The calendar card works this way already.
- The subscription is checked by the FT, not by Sosia: a story opens in the owner's browser, where they are signed in.
- A subscriber can add their own myFT link, and get the topics they follow.
- Free: BBC News first, then NPR, and any other feed the owner adds.

## 2. The Financial Times

| Finding | How sure |
|---|---|
| `ft.com/rss/home/international` and `/rss/home/uk` answer with no sign-in: 10 stories, with pictures | **[checked]** |
| Any section works as a feed: `ft.com/markets?format=rss`, `ft.com/world?format=rss`. 25 stories, no pictures | **[checked]** |
| The feed asks not to be fetched more than every 15 minutes (`ttl`) | **[checked]** |
| `robots.txt` begins: "We expressly prohibit any use of our content or data for any machine learning or artificial intelligence purposes" and turns Anthropic's reader away by name | **[checked]** |
| myFT has a feed of the topics a reader follows. It is turned on under Contact preferences, which gives a link. The FT says anyone with the link can read it, and that it holds nothing personal | [second-hand] |
| Whether the myFT feed needs a paid subscription, or a free account is enough | Not found |
| An official FT connector for AI apps, for a reader's own subscription | None found. Bigdata.com sells FT content to companies |

### Why not the other ways

| Way | Why not |
|---|---|
| HAR: record what the FT's site asks for, and ask the same | It needs the owner's sign-in cookie, which Sosia must never take. It breaks when the site changes. Whole articles would reach the model, which the FT forbids. Sosia is public, so everybody's copy would do it |
| The FT's own API | Sold to companies, by contract |
| Sosia signs in to the FT | It would handle a password |
| Ask "do you subscribe?" | It proves nothing. The FT's own door does |

## 3. Free ones

| Source | Feed | Terms |
|---|---|---|
| BBC News | 42 stories, with pictures, no key **[checked]** | Personal use, credit, no logo. Its feed section is said to bar using the feed for AI summaries [second-hand] |
| NPR | 10 stories, no key; the feed says "For Personal Use Only" **[checked]** | Personal, non-commercial. No use to build or train AI [second-hand, its own words quoted] |
| Al Jazeera | 25 stories, no key **[checked]** | "Personal, non-commercial use"; no mining or scraping; links must be direct **[checked]** |
| Sky News | 10 stories, with pictures **[checked]** | Not read |
| The Guardian | Its feed refused a plain request **[checked]**. It has an API with a free key | Non-commercial; AI and text mining need a paid key [second-hand] |
| Wikipedia, "In the news" | 4 stories, no key **[checked]** | CC BY-SA. The only one here the model could read. Slow, and few |

Every one limits AI or says nothing of it, so the rule in §1 holds for all of them. Then no source needs a rule of its own.

## 4. What the owner gives up

As the model doesn't know the headlines:

| Asked | What happens |
|---|---|
| "What's in the news?", "FT headlines", "BBC news" | The card |
| "News about oil", "markets news" | Sosia looks for the word itself, or uses the FT's section |
| "Open the second one" | It opens in the browser |
| "Read them to me" | Sosia's own voice, on this Mac |
| "What do you think of the second one?" | The model can't say. It offers to open it |

**One thing to know:** the window in front goes to the model with whatever the owner says next. So a page of a site they opened a
story on is left out, until they ask about it. Then it goes, as any page does. It is the owner's own act, but the FT asks for it not to be
done.

## 5. Nothing stored

- Fetched when asked, held only while its card shows. No cookies and no cache: `WebFetch` works like this already.
- Not in the log, the diary, the notebook or the conversation.
- What is saved: which sources are on; the name and domain of a site the owner adds; and, in the Keychain, that site's address and
  the myFT link, as either can hold a private code.
- What leaves the Mac: a request for the feed, with the name "Sosia". The publisher sees the Mac's internet address, as with any
  visit, and with a myFT link, which one.

## 6. Care with what comes back

A feed is somebody else's text. It is shown, never followed as an instruction. At most 2 MB; no outside entities; plain words
only; links only over `https` to the publisher's own site. A feed the owner adds is held to the same.

## Sources

- [FT robots.txt](https://www.ft.com/robots.txt), [FT feed](https://www.ft.com/rss/home/international)
- [What is myFT RSS Feed?](https://financialtimes.my.site.com/article/what-is-myft-rss-feed) (seen in search results only)
- [Bigdata.com on FT content](https://bigdata.com/sources/financial-times)
- [A project's reading of the BBC's terms](https://github.com/JustinGOrefice/NoNews/issues/389) (seen in search results only)
- [NPR rights and permissions](https://npr.org/about-npr/179881519/rights-and-permissions-information)
- [Al Jazeera terms](https://www.aljazeera.com/terms-and-conditions/)
- [Reusing Wikimedia content](https://www.mediawiki.org/wiki/Wikimedia_APIs/Content_reuse)
