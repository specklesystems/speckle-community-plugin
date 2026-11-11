# ADR-0001: Keep excluded categories out by treating them as private to the crawlers concerned

- **Status**: accepted
- **Date**: 2026-11-11
- **Repos affected**: speckle-community-plugin

## Context

Archived categories should stay readable and searchable on the forum but
disappear from external search engines and AI. Discourse lets a plugin send
`noindex` per topic and per category list, and add `robots.txt` rules.
Neither reaches every surface on its own:

- Most AI crawlers ignore `noindex`.
- Topic URLs carry no category, so `robots.txt` can't single out their
  topics.
- Titles and excerpts also appear on lists, feeds and search results outside
  the category.

## Decision

To a crawler it applies to, an excluded category behaves as if it were
private. Discourse already keeps private categories off every surface, so one
rule covers them all and nothing depends on a list of routes. For search
engines this is layered with `noindex`, a `robots.txt` `Disallow` and sitemap
exclusion. For AI crawlers it's layered with a per-agent `robots.txt`
`Disallow`. AI crawlers get their own page-cache entries.

### How: filter crawler requests at each surface (2026-11-11)

Discourse has no single hook that hides a *public* category from crawlers: every
visibility check reduces to the category's read-restricted flag plus an
allow-list that can only grant access. The categories stay public. The plugin
turns crawler requests away from a hidden topic's own routes and leaves hidden
categories out of lists, feeds, user activity, search and the sitemap through
Discourse's filter hooks. It decides "crawler" exactly as the anonymous page
cache does, so a cached response can't cross between crawlers and people.

**Considered and rejected:** making the categories genuinely read-restricted
and re-granting anonymous non-crawler visitors with one override. It's one
hook point, but people would see lock icons, lose rich link previews of
archived topics (members too), and lose feed-reader and unfurl access. Admins
editing permissions could undo it, and disabling the plugin would hide the
categories from anonymous visitors. "Let the code do the hard work so humans
don't have to."

## Consequences

- **Every crawler Discourse detects is turned away (Q15), not just search
  engines.** Discourse counts link previewers (Slack, Discord, Teams), feed
  readers and scripts as crawlers. So shared links to hidden topics get no
  preview, and feeds leave hidden content out. That's accepted for simplicity:
  it matches the page cache's own crawler split exactly.
- **Surfaces are enumerated, not automatic.** A new Discourse surface could
  slip through until a use-case test covers it. `noindex` and `robots.txt`
  still apply there.

- **Accepted:** for pages search engines have already indexed, `robots.txt`
  can stop a re-crawl seeing `noindex` or the private response. Those URLs
  can linger as "indexed, though blocked by robots.txt", without a snippet.
  New pages are unaffected.
- **Google AI Overviews and Gemini, and Bing Copilot,** answer from their
  search indexes. Only hiding from search engines removes content from them;
  hiding from AI crawlers alone doesn't.
- **Spoofed user agents** aren't stopped. A scraper that claims to be a
  browser still sees everything.
- **Recrawl:** content leaves external indexes as crawlers return, not
  immediately.
- **Resolution cost:** checking a category's ancestors runs on hot paths, so
  per-category flags are loaded once per request or cached, not queried per
  topic.
