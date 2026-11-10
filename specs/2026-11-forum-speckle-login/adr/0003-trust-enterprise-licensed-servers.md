# ADR-0003: Trust Enterprise-licensed Speckle servers, verified by their licence

- **Status**: accepted. The licence-proof mechanism is open in [FEA-783](https://linear.app/speckle/issue/FEA-783/let-enterprise-licensed-speckle-servers-sign-people-in-to-the).
- **Date**: 2026-11-10
- **Repos affected**: speckle-community-auth-plugin, speckle-server-internal, speckle-next
- **Amends**: [ADR-0001](0001-verified-speckle-email-as-forum-trust.md) (single trusted server)

## Context

The first version trusts app.speckle.systems only. People on Speckle-run
servers (next.speckle.dev) and on customers' Enterprise-licensed deployments
should be able to sign in too. We don't know the customers' URLs. Open-source
self-hosted servers stay out.

A server's own report about itself proves nothing: an open-source server can
report any flag or version, and can create an app row with any id. A licence
is different. It's an RS256 JWT whose `allowedDomains` names the server's own
canonical URLs, signed with a key whose public half is already public. But no
server exposes its licence today.

## Decision

We will accept sign-in from any Speckle server that proves it holds a valid
Enterprise licence for the host the forum connected to. The forum checks the
signature, `exp`, and that the host matches `allowedDomains`, before it
redirects anyone there. app.speckle.systems stays the default.

- Users pick a server through one "Log in with Speckle" button (defaulting to
  app.speckle.systems), plus a link to use another Speckle server.
- The forum stores the link as server plus Speckle user id. An account belongs
  to one server; the same email can exist on several.
- A verified email from any licensed server links to an existing forum account
  and earns at least TL1, the same as app.speckle.systems. Admin and moderator
  accounts are never linked automatically (ADR-0001).
- Open-source servers can't sign in.

## Consequences

- **Accepted risk.** An Enterprise customer's admin controls "verified" on
  their own server, through workspace SSO, SCIM, or the admin override. They
  could sign in as any non-staff address and land in that person's existing
  forum account. Licensed customers are treated as trusted parties for this.
- Discourse allows one linked account per provider. Someone whose email is on
  two servers swaps the link each time they sign in from the other one
  (FEA-783, open question 4).
- Needs server work: a way for a server to prove its licence, and the forum
  app as a flagged default app that Enterprise deployments can switch on
  through the Helm chart. Both are scoped in FEA-783.
