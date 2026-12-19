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

Use the shared `project-delivery` workflow for one authorized Rails implementation at a time. Select `gpt-6.3-astra` with high reasoning for the coordinator. The coordinator reads and updates the live task through the Notion connector and handles GitHub, environments and cleanup. Set `In progress` before execution and keep it through demo feedback and merge. Document unresolved blockers and the condition for resuming before setting `Blocked`.

### Start from current main

Fetch main from `gcigd/overwatch` for each new task. Require local main, origin/main and a live query of remote main to agree on one full SHA. Advance a behind main only by safe fast-forward in its clean checkout. Stop for local-only commits, divergence or an unverifiable remote. Preserve existing work when resuming a task.

Create one branch and one linked worktree per task from that SHA. Check the initial HEAD against all three refs again before Docker or editing. Record the time, origin, refs, branch and worktree path. Keep private evidence under the persistent primary checkout's ignored `tmp/overwatch-delivery/<task-id>/` directory, outside the task tree and Docker volumes.

### Develop, demonstrate and verify

Use the named roles in [the agent definitions](../.codex/agents) in this order. Each role returns its own evidence to the coordinator.

1. `delivery_developer` owns implementation, focused checks, corrections and the candidate commit. Use [one development Compose project](../README.md#run-a-task-worktree) for the task. Keep the project, data and URLs stable across edits.
2. For demonstrable work, `delivery_qa` tests the running change before the user sees it. Keep the one automated browser test per feature limit. After QA PASS, present the URL, scenarios and test access. Wait for explicit functional approval. Repeat corrections, QA and demo as needed. For other tasks, record why a demo is inapplicable. Then freeze the tested candidate.
3. `delivery_reviewer` reviews the committed diff against the original base, live task and focused evidence. Require PASS on that SHA.
4. A separate `delivery_verifier` reads the task independently and runs [isolated verification](../README.md#run-isolated-verification) on that same SHA. Record the image ID, executor, commands, outcomes and evidence per criterion. Require PASS for RuboCop, Brakeman, RSpec, all other required local checks and every mandatory criterion before publication.

### Publish and close

Publish the verified branch and PR to GitHub. Confirm origin, tracking branch, local HEAD, remote branch and PR head. Wait for required GitHub checks on the published SHA. Publish and read back the consolidated Notion report. Every new candidate SHA invalidates review, verification and merge authorization. Repeat the demo if the approved behavior changed or is uncertain.

Overwatch authorizes automatic merge for eligible implementation tasks once the shared gates pass. User instructions to hold, PR-only scope and task-specific approval requirements take precedence. Immediately before merging, confirm the exact SHA, current checks, mergeability, target and branch protections. For an authorized PR into main, use `gh pr merge "$pr" --merge --match-head-commit "$sha"`. Verify the merge on remote main. Deployment to Heroku requires separate approval.

Preserve evidence and inspect the task's Compose resources. Release only disposable task resources and verify their absence. After verifying the recorded path, branch, merged head and absence of pending work, remove the temporary worktree without force and verify removal. Preserve shared data. Reread the task, publish and read back the final evidence and cleanup results, then mark `Done`.
