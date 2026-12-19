# Working on Overwatch

## Scope and conventions

- Implement one explicitly approved feature or increment at a time. Use the [feature delivery draft](docs/feature-delivery.md) to trace the approved scope to the existing product behavior.
- Follow Rails conventions for routing, controllers, models, views, jobs, mailers, migrations, and persistence. If a custom pattern or abstraction seems necessary, explain the need and get approval before introducing it.
- Use Pundit policies and scopes for authorization. Use standard Rails mechanisms for authentication, validation, and persistence where they fit the approved behavior.
- Use English for code, comments, repository documentation, commits, and pull requests. Use the intended locale for translated product strings.
- Schedule image work after the other features. Move the text, place, and authorization behavior forward without image upload, storage, processing, delivery, previews, or evidence attachments. See the [image scope](docs/feature-delivery.md#image-deferral) for mixed features.

## Tests and local tools

- Use RSpec for new tests. Prefer fast model, policy, request, job, or mailer specs, using the smallest scope that exercises the behavior. Cover permission failures, invalid data, boundaries, and recovery in fast specs.
- Add at most one system or end-to-end test that uses a browser per feature. Use it for the representative happy path when a browser is needed. This limit applies to Chromium, Playwright, and other browser runners.
- Run Ruby, Bundler, Rails, tests, and automated browsers in Docker. Once the services are running, use `docker-compose exec web` for application commands and `docker-compose exec db` for database commands. Do not install project dependencies on the host.

## Task delivery

- Use `project-delivery` for an authorized Notion implementation task. Read the live task through the Notion connector and use its actual statuses and agreed acceptance criteria.
- Follow the [repository delivery setup](docs/feature-delivery.md#project-delivery-compatibility). Synchronize local and remote main before creating the task worktree. Use the four roles in `.codex/agents` as applicable. Only the developer edits the candidate.
- For demonstrable work, get QA PASS and explicit user approval of the demo before independent code review. Require independent review and isolated verification of the same commit before publishing a PR.
- Automatic authorization and merge apply only to eligible delivery tasks after all gates pass. Honor any explicit hold, PR-only request or requirement for manual approval.
- Keep secrets and private logs out of evidence. Use read-only Heroku operations for inspection. Get explicit approval before writing to Heroku, changing paid resources, or deploying to production.
