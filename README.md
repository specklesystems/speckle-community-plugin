# Speckle community auth plugin

A Discourse plugin that adds **Log in with Speckle** to [speckle.community](https://speckle.community).

- A verified Speckle email starts the forum account at Basic User (TL1).
- Unverified Speckle users can still join. They start at New User and confirm their email through the forum's normal activation email.

Behaviour and decisions are in [`specs/2026-11-forum-speckle-login/`](specs/2026-11-forum-speckle-login/spec.md).

## Install

Add the repo to the forum's `app.yml` plugin hooks and rebuild. The repo is private, so the clone needs a read-only deploy key. In admin, under **Settings → Authenticators**:

1. Set **speckle login app id** to the forum's app id on app.speckle.systems.
2. Tick **speckle login enabled**.

## Develop

Needs Docker and [mise](https://mise.jdx.dev).

```sh
mise run test   # specs, in discourse/discourse_test:release
mise run lint   # rubocop, syntax_tree, locale lint
```
