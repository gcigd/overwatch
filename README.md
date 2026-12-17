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

## Run development commands

Run **all development commands** inside Docker with the `docker-compose exec` prefix. Use the `web` service for Ruby, Rails, Bundler, and tests. Use `db` for the PostgreSQL client.

```sh
docker-compose exec web bin/rails console
docker-compose exec web bin/rails db:migrate
docker-compose exec web bundle exec rspec
docker-compose exec web bundle check
docker-compose exec db psql -U overwatch -d overwatch_development
```

When `Gemfile` dependencies or the `Dockerfile` change, rebuild the image with `docker-compose up --build`.

## Web identity and sharing

Set `LUMETRAL_PUBLIC_ORIGIN` to the public HTTPS origin without a path or
trailing slash. The Rails layout uses it for canonical and social URLs. When
the origin is missing or invalid, pages still serve their titles, descriptions,
icons, and manifest. Development Compose defaults to `http://localhost:3000`.

Home is indexable. Access, publication details and private routes carry
`noindex`. Public publication previews use the Lumetral cover and metadata
from the public publication read.

## Run isolated verification

Run this from the project root to build a test image, prepare a fresh PostgreSQL database, and run RSpec through `bin/ci`. The services have no published ports, and Compose removes the CI resources when the shell exits.

```sh
(
  export COMPOSE_FILE=compose.ci.yaml
  export COMPOSE_PROJECT_NAME="overwatch-ci-$(date +%s)-$$"
  trap 'docker-compose down --volumes --rmi local' EXIT
  docker-compose up -d --build --wait &&
    docker-compose exec -T web bin/ci
)
```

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
