# Forum: Log in with Speckle

- **Linear project**: [P-ENG-500](https://linear.app/speckle/project/forum-log-in-with-speckle-f5c371d635ae)
- **Stacks / repos touched**: server (`speckle-server-internal`: the forum as a default app behind a config flag), [`specklesystems/speckle-community-auth-plugin`](https://github.com/specklesystems/speckle-community-auth-plugin) (new, private; follows atlas conventions, not in the atlas manifest), forum ops (the speckle.community droplet's `app.yml`).
- **Related**: [FEA-777](https://linear.app/speckle/issue/FEA-777/speckles-sign-in-and-verified-email-checks-are-weaker-than-apps-assume) covers the server-side auth gaps found while designing this. This feature works around them and doesn't wait on them.
- **Status**: in progress. Plugin requirements 3–9 are implemented (ENG-11654, ENG-11656, ENG-11657). Server requirements 1–2 are in review in speckle-server-internal#3675 (ENG-11653). Rollout hasn't started (ENG-11655, ENG-11658).

## Problem Statement

Joining the community forum is a separate sign-up, even for people who
already have a Speckle account. Every new forum account also starts at New
User (TL0) and its limits, which exist to slow spammers but mostly slow real
Speckle users.

## Solution

A "Log in with Speckle" button on speckle.community. It's an onboarding
shortcut, not SSO: the forum's other logins, sessions and logouts are
unchanged.

- **Existing forum account, verified Speckle email:** the first sign-in
  links it on matching email. After that, the stored Speckle-id link is
  used, so later email changes on either side don't matter.
- **No forum account:** Discourse's normal create-account form, pre-filled
  with name and email. The username is Discourse's default suggestion and
  editable. Name and avatar are copied once, when the account is created.
- **Verified Speckle email:** at least Basic User (TL1).
- **Unverified Speckle email:** can create a new account. It starts at TL0,
  and Discourse sends its own activation email. It never links to an existing
  account. If the email is already taken, Discourse's own flow handles it: the
  same "check your email" screen either way, and the real owner is emailed, so
  sign-in never reveals whether a forum account exists.
- **Admin and moderator accounts:** never linked automatically. They link
  once from their forum preferences, after a password and 2FA login.

## Requirements

### Server (`speckle-server-internal`)

1. The forum is a trusted default app in `modules/auth/defaultApps.ts`, so
   there's no consent screen.
   - Scopes: `profile:read` and `profile:email`.
   - The redirect URL is exactly `https://speckle.community/auth/speckle/callback`.
2. It's registered only when a server config flag is on. The flag is off by
   default and on for app.speckle.systems only, so self-hosted servers don't
   get a trusted app pointing at our forum.

### Plugin (`speckle-community-auth-plugin`)

3. An OmniAuth strategy plus an `Auth::ManagedAuthenticator`, against
   app.speckle.systems only. Neither the server URL nor the app id
   (`spklforum`, the server's fixed default app) is configurable by users.
4. **PKCE only.**
   - The challenge is S256, the token exchange is `POST /oauth/token`, and
     there's never a fallback to the legacy `/auth/token`.
   - The verifier lives in the Discourse session, is used once, and is
     cleared after the callback.
   - A callback without a matching session verifier is rejected. This is the
     anti-forgery check, because Speckle passes back no `state`.
5. Profile from `activeUser { id email verified name avatar }`. The uid is
   Speckle's user id.
6. **Email trust.**
   - `primary_email_verified?` (and with it `email_valid`) returns Speckle's
     `verified`.
   - Matching by email runs only when that's true, and the match includes
     Discourse's confirmed secondary emails (the Discourse default).
   - Matching never attaches to an admin or moderator account.
7. **Trust level.**
   - On every Speckle sign-in (`after_authenticate`) and on account creation
     (`after_create_account`), a verified user below TL1 is raised to TL1
     with `TrustLevelGranter`.
   - One guard clause skips the raise when `manual_locked_trust_level` is
     set, or the user is silenced or suspended.
   - Nobody is lowered, and nothing is locked. The rule lives in one method,
     so it can be tightened later.
8. A plugin `enabled` site setting that is **off** by default. Switching it
   on and off needs no rebuild.
9. Account linking from preferences works for any user, including staff,
   through Discourse's standard associated-accounts page.

## Why a verified email earns TL1

Production blocks about 6,900 personal and disposable email domains at
Speckle sign-up (`noPersonalEmailsEnabled`). So a verified Speckle email is
usually a work address, which is a filter Discourse's activation email
doesn't have. There is no captcha, and the 6-per-hour IP limit doesn't
apply to Google sign-ups. Invited users skip the blocklist. If spam gets
through, tighten requirement 7, for example with a minimum account age.

## Testing

Per the use-case honeycomb (ADR-0009):

- **Use-case tests:** RSpec request specs in Discourse's plugin dev
  container, driving the callback end to end with recorded Speckle
  responses. They cover the four paths: new verified user, new unverified
  user, linking a verified user, and an unverified user matching an existing
  account. They also cover a staff account not being auto-linked, and a
  locked or silenced user not being raised.
- **Adapter test:** the token exchange and `activeUser` query against
  recorded real payloads from a local speckle-server.
- **Manual check:** against a local speckle-server before the first deploy.
  There is no staging forum.

## Rollout

1. Server PR (requirements 1 and 2) released to app.speckle.systems.
2. Whoever has SSH to the forum droplet (Dimitrie or devops) confirms a
   standard `discourse_docker` install, adds the plugin to
   `/var/discourse/containers/app.yml`, and rebuilds. The plugin arrives
   switched off. The repo is private, so the clone needs a read-only
   deploy key on the repo, with its private half on the droplet.
3. At a quiet hour, a forum admin ticks **Enabled**. Someone then runs the
   four paths with a test account. On any failure or unexpected link, untick
   it.

## Out of scope

- SSO behaviour: shared sessions, synced logout, replacing the forum's
  other logins.
- Servers other than app.speckle.systems, in this first version. Enterprise-licensed servers come next (ADR-0003, FEA-783).
- Syncing the profile after the account is created.
- Fixing the server gaps in FEA-777.

## ADR index

- [ADR-0001](adr/0001-verified-speckle-email-as-forum-trust.md): trust Speckle's verified flag for linking and TL1, except for staff accounts.
- [ADR-0002](adr/0002-pkce-only-session-bound-verifier.md): PKCE only, with a session-bound verifier as the anti-forgery check.
- [ADR-0003](adr/0003-trust-enterprise-licensed-servers.md): trust Enterprise-licensed servers, verified by their licence; amends ADR-0001's single server.
