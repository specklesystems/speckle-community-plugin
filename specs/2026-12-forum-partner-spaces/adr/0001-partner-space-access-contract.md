# ADR-0001: What a partner space is, and the access every space must have

- **Status**: proposed
- **Date**: 2026-12-11
- **Repos affected**: speckle-community-plugin

## Context

Partner spaces were built by hand, one at a time, and drifted apart. Some of
the drift only looks untidy. Some of it lets the wrong people in, or keeps
the right people out. Creating spaces and checking them needs one rule to
create to and check against.

## Decision

A partner space is a read-restricted category under a configured parent,
paired with one group that fills itself by email domain.

- **The category** is read-restricted and gives full access to exactly four
  groups: the partner group, Speckle's team group, `staff` and `admins`. No
  other group.
- **The parent** gives the partner group read-only access, so its members
  see the parent and their own space and nothing else under it.
- **The group** can't be joined or left by its members, takes no membership
  requests, and is visible only to its members, moderators and admins.
- **The group grants no trust level.** Trust levels follow Speckle's verified
  email (the login spec's ADR-0001), not membership.
- **The group's flair is the partner's logo.**

The plugin holds the parent categories and the team group by ID in hidden
settings, so a rename doesn't break them and no admin can point the feature
elsewhere from the settings page.

## Consequences

- **`staff` stays.** `staff` includes moderators, who may not work at
  Speckle. Every moderator can read every partner space. Accepted, to match
  the spaces already running.
- **The flair can show the relationship.** A member's posts in public
  categories carry the partner's logo, which tells any reader that the
  organisation works with Speckle. Accepted.
- **Access depends on core's domain matching.** Core matches the whole
  domain, not subdomains, and never removes a member. A partner with
  several domains needs each listed, and people who leave keep access until
  an admin removes them. The audit reports both.
- **Existing grants aren't undone silently.** Groups that already grant a
  trust level are reported, not changed; removing the grant doesn't lower
  anyone's level.
