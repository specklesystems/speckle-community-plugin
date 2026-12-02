# ADR-0001: Trust Speckle's verified email for linking and TL1, except for staff

- **Status**: accepted. The canonical text lives in the Speckle atlas; this file is the in-repo pointer.
- **Canonical ADR**:
  [`atlas/specs/2026-11-forum-speckle-login/adr/0001-verified-speckle-email-as-forum-trust.md`](../../../../atlas/specs/2026-11-forum-speckle-login/adr/0001-verified-speckle-email-as-forum-trust.md)
- **Spec**:
  [`atlas/specs/2026-11-forum-speckle-login/spec.md`](../../../../atlas/specs/2026-11-forum-speckle-login/spec.md)
- **Repos affected**: speckle-community-plugin

## Decision (summary; the atlas ADR is authoritative)

Speckle's `verified` flag decides two things: whether a Speckle sign-in links
to an existing forum account with the same email, and whether the user is
raised to at least Basic User (TL1). Unverified users can create a new account
at New User (TL0), but are never linked. Admin and moderator accounts are never
linked automatically; staff link once from their forum preferences.

## What this binds in this module

- `Auth::SpeckleAuthenticator#primary_email_verified?` returns Speckle's
  `verified` and nothing else.
- `#find_user_by_email` never returns an admin or moderator account.
- `#raise_to_basic_user` is the one place the TL1 rule lives. It only raises,
  and it skips a user whose trust level a moderator locked, and a silenced,
  suspended or staged user.
