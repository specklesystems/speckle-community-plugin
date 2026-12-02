# ADR-0002: PKCE only, with a session-bound verifier as the anti-forgery check

- **Status**: accepted. The canonical text lives in the Speckle atlas; this file is the in-repo pointer.
- **Canonical ADR**:
  [`atlas/specs/2026-11-forum-speckle-login/adr/0002-pkce-only-session-bound-verifier.md`](../../../../atlas/specs/2026-11-forum-speckle-login/adr/0002-pkce-only-session-bound-verifier.md)
- **Spec**:
  [`atlas/specs/2026-11-forum-speckle-login/spec.md`](../../../../atlas/specs/2026-11-forum-speckle-login/spec.md)
- **Repos affected**: speckle-community-plugin, speckle-server-internal

## Decision (summary; the atlas ADR is authoritative)

Sign-in runs through the plugin's own OmniAuth strategy, which exchanges the
access code at `/oauth/token` with a PKCE verifier (S256) and has no fallback
to the legacy `/auth/token`. The verifier is generated per sign-in, kept in the
Discourse session, used once and cleared after the callback. A callback with no
matching verifier in the session is rejected.

## What this binds in this module

- `OmniAuth::Strategies::Speckle#request_phase` generates the verifier and
  stores it in the session under `VERIFIER_SESSION_KEY`.
- `#callback_phase` takes the verifier out of the session before anything else,
  and fails with `csrf_detected` when there is none.
- `#exchange_code` posts to `/oauth/token` only.
