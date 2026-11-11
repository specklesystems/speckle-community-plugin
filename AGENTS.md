# speckle-community-plugin

Speckle's own Discourse plugin for the community forum (speckle.community). It
holds separate features, each with its own on/off setting and its own spec
folder under `specs/`; there is no plugin-wide switch. The first is "Log in with
Speckle", an onboarding shortcut, not SSO. The plugin follows the Speckle atlas
conventions, but it isn't in the atlas manifest, so no shared config gets synced
here; the rules that apply are linked below.

## Read first

- **Log in with Speckle**: `specs/2026-11-forum-speckle-login/`. Behaviour, numbered
  requirements, rollout, and the decisions every change has to respect:
  - [ADR-0001](specs/2026-11-forum-speckle-login/adr/0001-verified-speckle-email-as-forum-trust.md): Speckle's `verified` flag governs linking and TL1, and staff are never auto-linked
  - [ADR-0002](specs/2026-11-forum-speckle-login/adr/0002-pkce-only-session-bound-verifier.md): PKCE only, with the session-bound verifier as the anti-forgery check
  - [ADR-0003](specs/2026-11-forum-speckle-login/adr/0003-trust-enterprise-licensed-servers.md): Enterprise-licensed servers are trusted too, once the forum verifies their licence (mechanism open in FEA-783)
- **Category indexing**: `specs/2026-11-forum-category-indexing/` and its
  [ADR-0001](specs/2026-11-forum-category-indexing/adr/0001-categories-private-to-crawlers.md).
  Crawler requests are decided by `SpeckleIndexing::CrawlerGate`, a Rack
  middleware that must stay ahead of the anonymous page cache; every surface it
  hides has a crawler-vs-browser spec in `spec/integration/speckle_indexing_spec.rb`.
- **Tickets**: Linear project P-ENG-500 (Engineering). Claim a ticket before
  starting it: In Progress, assigned to you ([ticket workflow](https://github.com/specklesystems/speckle-atlas/blob/main/atlas/agents/instructions/ticket-workflow.md)).

## Running it

Discourse plugins only run inside Discourse core. `mise run test` and
`mise run lint` both run in Discourse's own test image
(`discourse/discourse_test:release`), so no local Ruby, Postgres or Redis is
needed, only Docker. The plugin is mounted at
`plugins/speckle-community-plugin`, and that directory name has to match
the plugin's `# name:` in `plugin.rb`.

To point a dev forum at a local Speckle server, set the hidden settings
`speckle_login_server_url` (API, e.g. `http://localhost:3000`) and
`speckle_login_frontend_url` (web app, e.g. `http://localhost:8081`) from the
rails console. They're hidden on purpose: no admin can repoint production at
another server. The app id (`spklforum`) is fixed and hidden the same way, so
the local server needs `FF_COMMUNITY_FORUM_APP_ENABLED=true`, and its forum
app's redirect pointed at the dev forum, for the sign-in to complete.

## Conventions

- **Tests** follow the [use-case honeycomb](https://github.com/specklesystems/speckle-atlas/blob/main/atlas/adr/0009-tests-follow-the-use-case-honeycomb.md):
  request specs drive `/auth/speckle` and its callback end to end, with WebMock
  standing in for Speckle. Shape any new Speckle payload in `spec/fixtures/speckle/`
  on the real server's response.
- **Code comments** carry the why behind a non-obvious choice, with its
  spec, ADR or ticket ref ([code comments](https://github.com/specklesystems/speckle-atlas/blob/main/atlas/agents/instructions/code-comments.md)).
  Context that only matters at review time goes in the commit message or PR body.
- **Ruby style** is Discourse's: rubocop-discourse plus syntax_tree, as checked
  by `mise run lint` and CI (`discourse/.github` plugin workflow).
