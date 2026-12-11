# Speckle community plugin

Speckle's own Discourse plugin for [speckle.community](https://speckle.community). Each feature has its own switch in admin.

**Log in with Speckle**

- A verified Speckle email starts the forum account at Basic User (TL1).
- Unverified Speckle users can still join. They start at New User and confirm their email through the forum's normal activation email.
- Admin and moderator accounts are never signed in by email. A staff member who tries with a verified Speckle email is told to log in with their password and connect Speckle from **Preferences → Account** instead.
- Links from Speckle's docs and app can open a Speckle-first page: `/login?with=speckle` or `/signup?with=speckle`, optionally with `&origin=/t/some-topic` to land there afterwards. Plain `/login` and `/signup` are unchanged.

**Keeping categories out of search engines**

- Categories listed in **speckle indexing hidden from search categories** (and their subcategories) get `noindex`, `robots.txt` disallows and no sitemap entries.
- Crawlers can't read them: their topics return 404, and lists, feeds, search and user pages leave them out. People on the forum see everything as before.
- Switch on with **speckle indexing enabled**. Before switching it on in production, check whether Cloudflare caches the forum's HTML; if it does, it must vary on user agent or bypass the cache for crawlers.

Behaviour and decisions are in [`specs/2026-11-forum-category-indexing/`](specs/2026-11-forum-category-indexing/spec.md).

## Install

Add the clone line to the plugin hooks in the forum's `app.yml` and rebuild:

```yaml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/specklesystems/speckle-community-plugin.git
```

Then, in admin under **Settings → Authenticators**, tick **speckle login enabled**.

The plugin signs in through the `spklforum` app, which app.speckle.systems registers only once its community forum app flag is on (ENG-11655), so switch on Log in with Speckle after that.

<img width="305" height="246" alt="Screenshot 2026-11-11 at 08 34 20" src="https://github.com/user-attachments/assets/dbaa1414-e4cb-4901-b09e-e1c3ebde2970" />

## Develop

Needs Docker and [mise](https://mise.jdx.dev).

```sh
mise run test   # specs, in discourse/discourse_test:release
mise run lint   # rubocop, syntax_tree, locale lint
mise run lint:frontend   # eslint, stylelint, prettier, tsc
```

Each PR raises `# version:` in `plugin.rb` (x.y.z: y for anything people notice, z for fixes); the Version check fails until it's higher than `main`'s.

A push to `main` that changes more than markdown and `specs/` runs that same Upgrade on [speckle.community](https://speckle.community) after CI passes. The API key is the Actions secret `DISCOURSE_API_KEY` on the `forum` environment (only `main` can use it): an admin key that can act as the user named by the Actions variable `DISCOURSE_API_USERNAME`, also on that environment. That user must be a real admin account: Discourse refuses to start an upgrade for `system`, so the job stops before it posts one. Put the key on that environment, not in repository secrets. A pull request cannot read it. Optional Actions variable: `DISCOURSE_URL` (default `https://speckle.community`). The job does not install the plugin; the forum still needs the clone in `app.yml`.

## Licence

[Apache-2.0](LICENSE).
