# Forum: keep chosen categories out of external search and AI

- **Linear project**: [P-ENG-500](https://linear.app/speckle/project/forum-log-in-with-speckle-f5c371d635ae)
- **Stacks / repos touched**: [`specklesystems/speckle-community-plugin`](https://github.com/specklesystems/speckle-community-plugin) only.
- **Status**: draft, grilled 2026-11-11. Not implemented.

## Problem Statement

The forum holds years of answers about Speckle versions that no longer
behave the same way. That history is still useful to people browsing the
forum. But in Google, Bing and AI answers it competes with current
information and often wins, so people searching outside the forum get
outdated answers.

## Solution

Admins mark categories to keep out of external search engines, AI
crawlers, or both. The content stays fully readable and searchable on the
forum. A category marked **Archived** is hidden from both and flagged as old
inside the forum.

- Admins choose categories in two ways, and either one excludes:
  - site settings listing categories
  - checkboxes on each category's settings page
- A category is excluded if it or any category above it is excluded. A
  subcategory can add an exclusion; it can't undo its parent's.
- To a crawler it applies to, an excluded category behaves as if it were
  private. Every surface Discourse already hides for private categories
  hides it too: topic pages, `.json`, `/raw/`, print, feeds, lists, search,
  user activity, previews and the sitemap.
- On the forum, archived content stays in search results, marked as old.

## Requirements

1. **Switch.** `speckle_indexing_enabled`, off by default. With it off, the
   feature does nothing.
2. **Site settings.**
   - `speckle_indexing_hidden_from_search_categories` (category list)
   - `speckle_indexing_hidden_from_ai_categories` (category list)
   - `speckle_indexing_search_also_hides_ai` (boolean, **on** by default):
     a category hidden from search engines is also hidden from AI crawlers.
   - `speckle_indexing_ai_crawlers` (list of user-agent substrings). The
     defaults cover three groups:
     - training crawlers: GPTBot, ClaudeBot, CCBot, Bytespider, Meta-ExternalAgent
     - AI search crawlers: OAI-SearchBot, Claude-SearchBot, PerplexityBot
     - user-triggered fetchers: ChatGPT-User, Claude-User, Perplexity-User

     A validator refuses search-engine crawlers (e.g. Googlebot, Bingbot).
3. **Category settings.** Three checkboxes: **Archived**, **Hide from search
   engines**, **Hide from AI crawlers**. When an exclusion comes from a
   parent or a site setting, the panel says so. It also points to core's
   **Search priority: Low** as a way to rank archived content below current
   results. The plugin never changes search priority itself.
4. **Resolution.** For each audience (search engines, AI crawlers), a
   category is excluded when it or any ancestor is listed in the site setting
   or has the checkbox ticked. **Archived** counts as both. The link setting
   (requirement 2) adds AI exclusion wherever search exclusion applies.
5. **Search engines**, for categories excluded from search:
   - `X-Robots-Tag: noindex` on the category's pages and its topics
     (`category_noindex` and `topic_noindex` modifiers)
   - private to any request Discourse identifies as a crawler
   - `Disallow` of the category's paths in `robots.txt`
   - left out of `sitemap.xml`
6. **AI crawlers**, for categories excluded from AI:
   - private to requests whose user agent matches `speckle_indexing_ai_crawlers`
   - a per-agent `Disallow` of the category's paths in `robots.txt`
   - AI crawlers get their own page-cache entries
     (`register_anonymous_cache_key`), so a response cached for one kind of
     crawler is never served to the other.
7. **On the forum.** Archived content stays in the forum's search. Results
   from an archived category show an "Archived" badge. Its topic pages show
   a notice that the content may be out of date. Copy and styling are to be
   decided later.

## Testing

Per the use-case honeycomb (ADR-0009): request specs that drive each
surface as a real crawler user agent, a browser and a logged-in member.
Surfaces: topic page, `.json`, `/raw/`, print, category and site feeds,
latest/top lists, search, user activity, sitemap and `robots.txt`. Cover
inheritance and both sources, and confirm that a browser and the forum's
own search still see everything.

## Rollout

1. Ship the feature switched off.
2. Before switching it on, check whether Cloudflare caches the forum's HTML.
   If it does, it must vary on user agent or bypass the cache for crawlers.
3. Tick categories, switch it on, and watch Search Console and Bing
   Webmaster Tools for the drop-out.

## Out of scope

- Stopping scrapers that pretend to be a browser.
- Removal requests in Search Console or Bing Webmaster Tools.
- Copy and styling of the "Archived" badge and notice (requirement 7).

## ADR index

- [ADR-0001](adr/0001-categories-private-to-crawlers.md): keep excluded categories out by treating them as private to the crawlers concerned, plus `noindex` and `robots.txt`.
