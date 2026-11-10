# ADR-0002: PKCE only, with a session-bound verifier as the anti-forgery check

- **Status**: accepted
- **Date**: 2026-11-10
- **Repos affected**: speckle-community-auth-plugin, speckle-server-internal

## Context

Speckle's app auth isn't standard OAuth2:

- The redirect to the app's fixed URL carries only `access_code`. There is
  no `state` parameter, so forged callbacks can't be caught the usual way.
- The app secret isn't checked when a code is exchanged.
- The forum is a trusted app, so any site can start a silent sign-in for it.

The server does tie each code to its S256 challenge and rejects legacy-flow
exchanges of PKCE codes. Discourse's bundled oauth2-basic can't speak this
flow.

## Decision

We will write a custom OmniAuth strategy that uses only `/oauth/token` with
a PKCE verifier. The verifier is generated per sign-in, kept in the
Discourse session, used once, and cleared after the callback. A callback
whose code wasn't issued against this session's verifier fails the exchange
and is rejected. There is no fallback to `/auth/token`.

## Consequences

- Forged callbacks fail without a `state` parameter.
- The plugin owns a small strategy instead of configuring oauth2-basic.
- If Speckle adds `state` or standard OAuth2 later, the strategy can adopt
  it. Until then, this ADR is the only protection, so keep it.
