# ADR-0001: Trust Speckle's verified email for linking and TL1, except for staff

- **Status**: accepted; amended by [ADR-0003](0003-trust-enterprise-licensed-servers.md) (Enterprise-licensed servers are trusted too)
- **Date**: 2026-11-10
- **Repos affected**: speckle-community-auth-plugin

## Context

The forum needs one signal to decide two things: whether a Speckle sign-in
may attach to an existing forum account with the same email, and whether
the person skips New User (TL0). Speckle's `activeUser.verified` is the
available signal. It is weaker than "proved they own the mailbox":
external-provider sign-ups are always marked verified, and workspace SSO can
mark any address on a workspace's domain as verified ([FEA-777](https://linear.app/speckle/issue/FEA-777/speckles-sign-in-and-verified-email-checks-are-weaker-than-apps-assume)).
Also, Discourse already turns away users with 2FA from external logins
(`enforce_second_factor_on_external_auth`). So staff auto-linking would only
ever apply to staff without 2FA.

## Decision

We will use Speckle's `verified` flag both to link by email and to raise
users to at least TL1.

- Unverified users may create a new account at TL0, but are never linked.
- Admin and moderator accounts are never linked automatically. Staff link
  once from their forum preferences after a password and 2FA login.
- The TL1 raise skips trust levels that a moderator has locked, and skips
  silenced or suspended users.

## Consequences

- Most users join and link without friction.
- A forged or loosely verified Speckle email can take over at worst a
  regular forum account at the time it links, never one that is already staff.
- **Accepted (2026-11-10):** a link made by email match survives the account
  being made staff later; the existing link wins with no staff check. We
  accept this instead of requiring 2FA for staff or tracking how each link
  was made.
- **Accepted (2026-11-10):** a verified primary email that matches a forum
  account that was never activated links it, activates it, and signs the
  person in (Discourse core resets its password). A never-activated account
  has no history to take over.
- The forum's account security now partly depends on FEA-777 being fixed.
- If spam rises, tighten the TL1 rule (one method).
