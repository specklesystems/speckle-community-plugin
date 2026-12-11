# Forum: create and check partner spaces from inside the forum

- **Linear project**: [P-ENG-500](https://linear.app/speckle/project/forum-log-in-with-speckle-f5c371d635ae)
- **Stacks / repos touched**: [`specklesystems/speckle-community-plugin`](https://github.com/specklesystems/speckle-community-plugin) only.
- **Status**: draft, 2026-12-11. Not implemented.

## Problem Statement

Some organisations that work with Speckle get a private space on the forum:
a category only their own people and Speckle can read. Each space is a
category paired with a group. The group fills itself: anyone who signs in
with an email at the organisation's domain joins it.

Admins build these by hand, across the group and category admin screens,
in an order that matters. A space built this way can look right and still
be wrong. A review of the existing spaces found every kind of slip:

- a space whose own group was never given access, so its members couldn't
  see it
- a group anyone could join, which let anyone read the space behind it
- groups listed publicly, which shows who works with Speckle
- spaces missing Speckle's own team, groups with no space, and groups that
  grant a trust level the rest don't

Nothing on the forum shows these slips. They're found by reading the
database.

## Solution

An admin page, and rake tasks that share its code, create a partner space in
one step and check the existing ones.

- **Create.** An admin gives the organisation's name, its email domains, a
  logo and a colour. The page shows exactly what it will create and who will
  join, then creates the group and the category together.
- **Check.** The page lists every partner space with a health badge. Access
  problems come first. Each has a fix: one click for simple ones, or the
  create form, prefilled, for ones that need input.

What a partner space is, the access contract every space and every fix must
meet, is [ADR-0001](adr/0001-partner-space-access-contract.md).

## Requirements

1. **Switch.** `speckle_partner_spaces_enabled`, off by default. With it off,
   the admin page and the rake tasks do nothing.
2. **Hidden settings**, by ID, never by name, so a rename can't break them:
   - `speckle_partner_spaces_parent_category_ids`: the parent categories a
     space may be created under
   - `speckle_partner_spaces_team_group_id`: Speckle's own team group
3. **Create.** One service creates a space, inside one transaction:
   1. The group, `_Slug`, with full name `Team {Name}` and these settings:
      - `automatic_membership_email_domains` set to the checked domains
        (requirement 4)
      - visible to members, moderators and admins (`visibility_level` 2);
        members list to members (`members_visibility_level` 3)
      - mentionable by members, moderators and admins (4), messageable by
        members (3)
      - no public admission, no public exit, no membership requests
      - `default_notification_level` 3 (watching)
      - `grant_trust_level` unset: trust levels follow the login spec's
        ADR-0001, not group membership
      - the logo as flair
   2. A read-only permission for the group on the chosen parent category.
      It's added to the parent's existing permissions through the Category
      model, so validation and cache invalidation run. The parent's other
      permissions are never replaced. This happens before step 3: core
      refuses a subcategory that grants any group the parent doesn't
      (`Category#permissions_compatibility_validator`), unless the parent
      grants `everyone`.
   3. The category under that parent, read-restricted, with exactly four
      groups at full access: the new group, the team group, `staff` and
      `admins`. It also gets:
      - the colour and the logo
      - Solved enabled (`enable_accepted_answers` true,
        `solved_topics_auto_close_hours` 0, `empty_box_on_unsolved` false,
        `notify_on_staff_accept_solved` false)
      - the description template, which mentions no one:
        > Welcome to the {Name} Partner Support Forum. This private space is
        > designed for discovery, testing, and feedback specific to {Name}'s
        > projects. Use this category for discussions that are not suitable
        > for public forums.
   4. Group owners, optional, by email. An email with no forum account is
      reported as "no account yet", not an error.

   Before anything is created, the service checks its preconditions: the
   hidden settings point at categories and a group that exist, and the team
   group, `staff` and `admins` already have a permission on the parent (or
   the parent grants `everyone`). If one fails, it creates nothing and says
   which.

   The service first builds a plan: the list of rows it will create or
   change. The preview (requirement 5) and a dry run show that plan; an
   apply carries out the same plan, so the two can't differ. A dry run saves
   and uploads nothing. Every applied step is logged with
   `StaffActionLogger`. The logo upload isn't covered by the transaction, so
   a failed apply deletes the upload it made.

   Core fills the group itself: saving a group with domains enqueues
   `Jobs::AutomaticGroupMembership` after commit. The plugin doesn't enqueue
   it again.
4. **Domain checks**, before anything is created:
   - Domains are normalised as core does (`Group.get_valid_email_domains`:
     lowercased, trimmed, deduplicated).
   - Free-mail providers and Speckle's own domains are refused.
   - Core matches the whole domain after the `@`, case-insensitively, and
     not its subdomains. `acme.com` doesn't match `uk.acme.com`. So a clash
     is the same domain already on another group. The page names that
     group. If it has no space, the page offers "create a space for this
     group" instead of a new one.
5. **Preview.** Before creating, the page shows:
   - the group, the permission rows on the parent and on the new category,
     and the category with its final URL
   - "N people will join", with up to five sample usernames per domain,
     counted as the backfill does: core's `Group.automatic_membership_users`,
     then only users with a confirmed email (`User#email_confirmed?`). Core's
     own admin count skips that second filter, so it can be higher. A count
     of 0 is highlighted, since it usually means a mistyped domain.

   The slug comes from the name, and the group name from the slug unless the
   admin unlinks them. Length and uniqueness are checked as the admin types.
6. **Result.** After creating, the page states when people join (requirement
   9) and gives a message to copy and send to the organisation.
7. **Audit.** The page lists every partner space with a health badge, in two
   tiers.

   What counts is decided without looking at the properties being checked,
   so a broken space can't drop out of the list:
   - **A partner space** is any subcategory of a configured parent, unless an
     admin has marked it "not a partner space".
   - **A partner group** is any group with automatic-membership domains, or
     any group with a permission on a configured parent or one of its
     subcategories. The team group, `staff`, `admins` and core's automatic
     groups (`everyone`, trust levels) are never partner groups.

   - **Access** (shown first; each one lets the wrong people in or keeps the
     right people out):
     - a space that isn't read-restricted
     - a space with any group beyond its partner group, the team group,
       `staff` and `admins`
     - a space without its partner group, or without the team group
     - a partner group without read access on the parent
     - a partner group with no space
     - a partner group that is listed publicly, or that people can join,
       leave or ask to join
     - members with no email, primary or secondary, at any of the group's
       domains (core never removes them; requirement 9). Group owners and
       members of the team group are left out; anyone else added by hand
       is listed, and an admin accepts them one by one.
   - **Convention:**
     - a space without `staff`
     - a partner group without the logo as flair
     - a partner group that grants a trust level
     - Solved off, topic voting on, a search priority other than normal
     - a description off the template, or one that mentions people
     - a group full name not in the `Team {Name}` form, or with stray
       spaces; domains with mixed case or duplicates
8. **Fixes.**
   - A simple finding has a one-click fix that shows a one-row diff first.
     It changes only that row. A fix that adds a category permission goes
     through the Category model, like requirement 3.2.
   - A finding that needs input opens the create form, prefilled.
   - An admin can mark a finding "accepted, with a reason" or mark a category
     "not a partner space". Both are kept and shown.
   - Turning off public admission doesn't remove people who joined through
     it. The fix lists them, so an admin can review them.
   - Removing a trust-level grant doesn't lower anyone's trust level. The
     fix says so.
9. **Who joins, and when** (core behaviour, stated on the result page and
   relied on by the tests):
   - **New accounts** join when their email is confirmed, matched on the
     primary email only. A Log in with Speckle account whose Speckle email
     isn't verified doesn't join until it confirms its email
     (`lib/auth/speckle_authenticator.rb` sets `email_valid` from Speckle's
     `verified` flag).
   - **Existing accounts** join through the backfill when the group is
     saved. It matches any of a user's emails, primary or secondary, and
     only active, non-staged users with a confirmed email.
   - **No one is removed** when a domain is taken off the group or a user
     changes their email.
10. **Rake tasks.** `speckle:partner_spaces:audit`, `speckle:partner_spaces:create`
    and `speckle:partner_spaces:fix` call the same services as the page and
    respect the switch. `create` and `fix` dry-run unless told to apply.

## Testing

Per the use-case honeycomb (ADR-0009): request specs that drive the admin
page's endpoints and the rake tasks end to end.

- create, dry run (nothing saved or uploaded), a failed apply (its upload
  is deleted), audit, each fix, and the guard rails (switch off, parent not configured, refused and
  clashing domains, missing parent permissions for the fixed groups, hidden
  settings pointing at a deleted category or group, non-admin)
- **the core property:** after a space is created for organisation B, a user
  from organisation A, and a user whose email matches no domain, can't see
  B's category or its topics
- a matching existing user joins through the backfill and can then see the
  space
- a Log in with Speckle account with an unverified email doesn't join until
  it confirms (this also proves that path creates an email token; a user
  with none counts as confirmed in core)
- a space someone made public, and a space with an extra group, both show
  as access findings
- adding the parent permission leaves every other group's permission on the
  parent unchanged

## Rollout

1. Ship switched off. Set the hidden settings from the rails console.
2. Switch on and run the audit. Fix the access tier first.
3. Create the next new space through the page.

## Out of scope

- Renaming, archiving or deleting a space.
- Seeding domains from a Speckle workspace's verified domains. That belongs
  with the login spec's ADR-0003 work.
- Removing members whose domain no longer matches. The audit reports them;
  an admin decides.

## ADR index

- [ADR-0001](adr/0001-partner-space-access-contract.md): what a partner space is, and the access every space must have.
