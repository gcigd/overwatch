# Overwatch

A minimal Ruby on Rails application with PostgreSQL for development in Docker.

The initial Rails deployment runs on [Heroku as `lumetral`](https://lumetral-c9f9a53a4a41.herokuapp.com/).

## Feature planning

See [AGENTS.md](AGENTS.md) for Rails conventions, RSpec and Pundit, the limit on browser tests, and the image deferral. The [feature delivery draft](docs/feature-delivery.md) records the OverwatchJS inventory, where to track Rails work in Notion, and the readiness checks for `project-delivery`.

## Start the development environment

With Docker running, run this command from the project root.

```sh
docker-compose up
```

Compose builds the Rails image on the first run and waits for PostgreSQL and Mailpit to be ready. Rails prepares the databases and serves the application at [http://localhost:3000](http://localhost:3000).

Use a synthetic email address to request a code on the [sign-in page](http://localhost:3000/access). Open the [Mailpit inbox](http://localhost:8025) to read it.

To try code reloading, edit `app/controllers/home_controller.rb` and refresh the page. The source code is mounted in the container, and Rails detects changes on the next request.

Press `Ctrl+C` to stop the services. PostgreSQL data persists in the `postgres_data` volume and captured mail persists in `mailpit_data`.

### Run a task worktree

After the [main and worktree checks](docs/feature-delivery.md#project-delivery-compatibility), choose a unique project name and two free loopback ports. Run from the task worktree. For example, for task 123:

```sh
export COMPOSE_PROJECT_NAME=overwatch-dev-123
export OVERWATCH_WEB_PORT=13001 OVERWATCH_MAILPIT_PORT=18025
docker-compose up -d --build --wait
```

Keep these settings for every development command in this task, including retries and teardown. Compose mounts this worktree and scopes the database and inbox volumes to this project. The server uses `http://localhost:13001` and Mailpit uses `http://localhost:18025` in this example. An explicit `LUMETRAL_PUBLIC_ORIGIN` overrides the default derived from the web port. Reuse the same server for corrections and demo approval.

Use a separate browser profile or isolated browser context for each concurrent authenticated demo. Cookies on `localhost` are shared across ports within the same profile.

## Run development commands

Run **all development commands** inside Docker with the `docker-compose exec` prefix. Use the `web` service for Ruby, Rails, Bundler, and tests. Use `db` for the PostgreSQL client.

```sh
docker-compose exec web bin/rails console
docker-compose exec web bin/rails db:migrate
docker-compose exec web bundle exec rspec
docker-compose exec web bundle exec rubocop
docker-compose exec web bundle exec brakeman --quiet --no-pager
docker-compose exec web bundle check
docker-compose exec db psql -U overwatch -d overwatch_development
```

When `Gemfile` dependencies or the `Dockerfile` change, rebuild the image with `docker-compose up --build`.

## Turnstile for access codes

**Development.** Once the Docker images and dependencies are available, run
`docker-compose up -d --no-build --pull never --wait` offline. Leave
`LUMETRAL_TURNSTILE_PREVIEW` unset or set it to `false`. Rails skips the widget
and Siteverify. Use a synthetic address on [the access page](http://localhost:3000/access),
read the code in [Mailpit](http://localhost:8025), wait 60 seconds, request a new
code and enter the replacement. The normal email and IP limits apply.

**Connected preview.** Run
`LUMETRAL_TURNSTILE_PREVIEW=true docker-compose up -d --wait web` to recreate
the development server with Cloudflare's [visible test widget and matching test secret](https://developers.cloudflare.com/turnstile/troubleshooting/testing/).
Repeat the flow at mobile and desktop widths. The email form shows the
widget immediately. The code page contacts Cloudflare only when you request
a resend. After the 60-second countdown, activate **Send a new code** by mouse
or keyboard. A fresh check runs and the form submits automatically on success.
Only an interactive challenge should become visible. Disconnect before
requesting a resend, reconnect and retry. You can still enter the original code
while the resend check is pending or unavailable.
Run `LUMETRAL_TURNSTILE_PREVIEW=false docker-compose up -d --wait web` to
return to offline mode. Network errors never switch modes.

**Test and CI.** No external connectivity or real keys are needed for the tests.
Run `docker-compose exec web bundle exec rspec spec/requests/turnstile_spec.rb spec/requests/access_spec.rb spec/models/email_challenge_spec.rb`.
The Turnstile request specs simulate the Siteverify HTTP exchange, including
timeouts, replay, hostname checks and recovery. The concurrency spec simulates
two successful provider validations and tests the database constraint.

**Production preparation.** Before activation, review the privacy notice impact
and confirm every actual sign-in hostname. Rails accepts only `lumetral.com`.
Configure a [Managed widget](https://developers.cloudflare.com/turnstile/get-started/widget-management/dashboard/)
for that domain in Rest of World with pre-clearance off. Exclude development
hosts. Provision `LUMETRAL_TURNSTILE_SITE_KEY` and
`LUMETRAL_TURNSTILE_SECRET_KEY` through Heroku's secure configuration channel.
Only the site key is public. Run the database migration before serving traffic.
Production ignores preview and blocks new sends on missing or test credentials.
Existing codes and signed-in sessions remain usable.

Rails checks the IP quota before contacting
[Siteverify](https://developers.cloudflare.com/turnstile/get-started/server-side-validation/).
Only a successful check allows the email quota and delivery step. To cover
delayed replay detection, PostgreSQL atomically records a digest of each
approved production token. Later approvals prune digests older than five
minutes. Monitor the `turnstile` log counters by operation (`send`, `resend`)
and result (`approved`, `rejected`, `unavailable`).

## Web identity and sharing

Set `LUMETRAL_PUBLIC_ORIGIN` to the public HTTPS origin without a path or
trailing slash. The Rails layout uses it for canonical and social URLs. When
the origin is missing or invalid, pages still serve their titles, descriptions,
icons, and manifest. Development Compose defaults to `http://localhost:3000`.

Home is indexable. Access, publication details and private routes carry
`noindex`. Public publication previews use the Lumetral cover and metadata
from the public publication read.

## Run isolated verification

From the worktree root, supply the full SHA approved by the independent reviewer. For a self-check, use `bin/verify "$(git rev-parse HEAD)"`.

```sh
bin/verify "$reviewed_sha"
```

The host wrapper checks HEAD, exports the committed tree with Git and starts a unique Compose project from that snapshot. Local edits are excluded. The test container runs `bin/ci` with a temporary PostgreSQL instance, no mounted source and no published ports. It prepares the database, runs RuboCop without autocorrection, scans Rails with Brakeman and runs the full RSpec suite.

Capture the output privately, including the commit, project and image ID. Check the exit status. The wrapper tears down its CI services and local image on success or failure. If teardown fails, use the reported project and snapshot for recovery. Check the inventory before closing the task. Development services remain separate.

If the delivery contract needs a later runtime check, run `bin/verify --keep-image "$reviewed_sha"`. A successful run then retains the project image. Use the recorded image ID for that check. At cleanup, confirm the task tag still points to that ID before removing the tag.

## Render deployment option

Use `./Dockerfile.production` with the repository root as the build context. The image starts Rails in production mode and listens on `PORT`, which defaults to `10000`.

Set `DATABASE_URL` to the internal Render PostgreSQL URL and provide a `SECRET_KEY_BASE` as a runtime secret. Configure Render to run `bin/rails db:migrate` as its pre-deploy command and use `/up` as its health check path.

## Deploy to Heroku

Use a Cedar app with the Ruby buildpack (`heroku/ruby`). Attach Heroku Postgres as the primary database to set `DATABASE_URL`, and set `SECRET_KEY_BASE` in the app's config vars before the first deploy.

A push to the Heroku Git remote builds the application with the Ruby version and dependencies locked in `Gemfile.lock`. The `Procfile` runs `bin/rails db:migrate` during the release phase and starts Puma on the `PORT` assigned by Heroku. Verify the deployment at `/up`.

## Configure production email on Heroku

Access, registration, channel membership, and publishing are enabled in every
environment. Finish and approve the [legal pages](docs/legal.md) and verify
Mailgun delivery before deploying the release.

Supply `LUMETRAL_MAILGUN_SMTP_HOST` for the sending domain's Mailgun region
(`smtp.mailgun.org`, `smtp.eu.mailgun.org`, or `smtp.au.mailgun.org`), and set
`LUMETRAL_MAILGUN_SMTP_USERNAME` and `LUMETRAL_MAILGUN_SMTP_PASSWORD` through
the deployment's secret channel. Verify `noreply@lumetral.com` for sending
with that domain. The app authenticates on port 587 with required STARTTLS,
peer certificate verification and bounded connect/read timeouts.

Participation is intended for requests forwarded directly by the Heroku router.
Rails redirects HTTP to HTTPS using the protocol set by that router.
The rate limiter uses the final client address appended by that router and keeps
the existing independent limits by email. Invalid or missing router addresses
share a conservative bucket. Run the release checks using two controlled
clients and deliver a one-time code to a controlled inbox as part of release verification.

## Project language

Product URLs are shared across languages. Rails selects a configured locale for each request using the browser’s `Accept-Language` header. English is the current supported language and the default.

English is the canonical language for this project. Use English for source code identifiers and comments, documentation, application text, commit messages, and pull requests.
