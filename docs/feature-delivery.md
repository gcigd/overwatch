# Rails feature delivery draft

The Rails app is running on Heroku as `lumetral`. This draft inventories the behavior available for implementation in Rails and records the delivery setup to refine before feature work. The source is [`overwatchjs` main at `5f1e7c6`](https://github.com/gcigd/overwatchjs/tree/5f1e7c67ee2f486157468bb2b496b94d98320a5c). The feature IDs retain their original meaning. The table follows those IDs, and the delivery order is open for discussion.

## Feature inventory

| ID | Feature | Behavior to refine for Rails |
| --- | --- | --- |
| FEAT-001 | Access and identity | Email codes for sign-up and sign-in, expiry and resend limits, session handling, private email, permanent public username, and a 16+ declaration. |
| FEAT-002 | Open channels | Public directory and detail, authenticated creation with a unique slug, a two-per-month UTC creation limit, ownership, and direct membership. |
| FEAT-003 | Recent public feed | Latest available publications across the site and within each channel, with deterministic order and empty and error states. |
| FEAT-004 | Direct publication | A channel member publishes a title and description with an optional place. A repeated submission of the same attempt avoids duplicates. |
| FEAT-005 | Public publication detail | Stable URL with author, channel, publication date, optional place, and visibility rules. The public photo belongs to the image increment. |
| FEAT-006 | Author editing | An author can update the allowed fields while preserving the channel and original publication date. Stale edits surface a conflict. Image replacement and removal belong to the image increment. |
| FEAT-007 | Permanent editorial withdrawal | Confirmed channel-owner withdrawal, recorded actor and time, and removal from public reads. |
| FEAT-008 | My publications | Private list of the author's publications, channel, date, publication status, and eligible edit actions. |
| FEAT-009 | Account settings | Permanent public identity, a persistent IANA time zone or UTC, and entry points to account closure and moderation follow-up. |
| FEAT-010 | Private reports | Any signed-in account can report an available public publication with a category and optional description. The server returns a private receipt and handles repeated requests safely. |
| FEAT-011 | Incidents and global restrictions | Admin-only inbox and evidence, audited case status, confirmed restriction, and a generic public notice on the restricted publication's URL. |
| FEAT-012 | Legal documents | Localized terms and privacy notices, explicit versioned acceptance at sign-up, and draft copy for review. Final production copy requires its own approval. |
| FEAT-013 | Interface and languages | English, Spanish, and Brazilian Portuguese, persistent language selection, responsive navigation, keyboard access, and localized states. |
| FEAT-014 | Privacy warnings and image handling | Recognizable contact information triggers a content-bound confirmation. Image validation, normalization, and metadata removal belong to the image increment. |
| FEAT-015 | Places | Territorial hierarchy, searchable directory and archives, optional place selection in the composer, and an INEGI import with separate country activation. |

## Extensions to refine

| Extension | Reference behavior |
| --- | --- |
| Account closure | Mailbox-confirmed closure, immediate session revocation and removal from public reads, retryable deletion, and replay after a backup restore. |
| Channel custody and transfer | Retain third-party publications when an owner leaves, reserve retired slugs, and offer custody transfers that members can accept or decline. |
| Moderation follow-up and age review | Private notices, acknowledgment, appeals, reviewer assignment, recorded decisions, reporter follow-up, and private age clarification. Support uses its mailbox for correspondence. |
| Retention and purge | Operator simulation and confirmed cleanup, separate deadlines for content and case data, expiring evidence holds, and retryable cleanup. |
| Publication photos | Versioned thumbnail and detail variants, lazy loading in a keyboard-accessible viewer, and recovery from interrupted uploads and replacements. Deferred with image work. |
| Web identity and sharing | Localized canonical and social metadata, manifest, theme-aware favicon, and the approved static brand assets. Publication photos and photo previews belong to the image increment. |

Link these extensions to the affected feature IDs when refining their scope. [OverwatchJS feature registry](https://github.com/gcigd/overwatchjs/blob/5f1e7c6/docs/features.md)

## Image deferral

Schedule image work after the other features. It includes user photo upload and replacement, storage and cleanup, normalization and metadata stripping, thumbnails and full-size variants, previews and viewer behavior, guarded image delivery, image evidence, and social previews using publication photos. The web identity increment uses the approved static icons and brand cover. Text-only publications, author edits, privacy warnings, place selection, and moderation rules can be refined separately.

## Planning in Notion

Use the existing [Overwatch project](https://app.notion.com/p/3d9f8d0c1c14815b8f6feaeca5a62111) and its [feature and increment map](https://app.notion.com/p/424f8d0c1c1481be82cdfd2df09e65ea).

- Match the IDs to records in [Features de Overwatch](https://app.notion.com/p/424f8d0c1c14815fa3b4df3189ebd282). The catalog currently has the Places record for `FEAT-015` with its local validation evidence. Add missing records as their scopes are agreed, preserving existing evidence.
- Track Rails work in [Incrementos de features](https://app.notion.com/p/424f8d0c1c1481c7a9cffddb3f191e11) and relate each task to its affected feature records. Include the Rails repository, reference behavior, expected result, acceptance criteria, exclusions, and real dependencies. Use `Propuesto` for drafts. Scope approval and implementation authorization are separate decisions.
- Treat OverwatchJS evidence as evidence for that implementation. Record Rails review and verification on the Rails increment.

## Project delivery compatibility

The installed `project-delivery` skill resolves to the supplied shared version. Its Docker, GitHub, and Notion workflow applies here with the repository details below. End-to-end delivery still needs a rehearsal on an authorized Rails task.

| Area | Current state |
| --- | --- |
| Notion | The feature map and increment database are accessible through the Notion connector. The increment database uses `Propuesto`, `In progress`, `En revisión`, `Blocked`, `Done`, and `Descartada`. Use the live task's own database labels. |
| Git | Start feature work from freshly fetched `origin/main` on `gcigd/overwatch`. The initial Heroku deployment uses application commit `ca02a6f`. Record the full GitHub baseline SHA for each increment. |
| Docker | Compose config parses and the existing `web` and `db` services run. Ruby 3.4.13 and a frozen `bundle check` pass in `web`. Use Docker for focused checks and an isolated database for full verification. |
| Full validation | Use the [isolated verification command](../README.md#run-isolated-verification) to run `bin/ci` with RSpec and a separate PostgreSQL instance. Add browser tooling when an approved feature needs it. |
| Evidence and review | Use the Git-ignored `tmp/overwatch-delivery/<task-id>/` path for private evidence. Agree on the independent reviewer and verifier and exercise the immutable candidate build, exact-SHA verification, Notion report readback, and disposable Docker cleanup in the first delivery rehearsal. |

For an authorized feature, use the shared workflow to review and verify the committed candidate before publishing the PR. Record the evidence on its Notion task and obtain explicit acceptance of the exact SHA before merging. Heroku deployment is a separate approval.
