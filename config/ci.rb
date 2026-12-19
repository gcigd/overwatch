# Run using bin/ci

abort "Run bin/ci with compose.ci.yaml in the Rails test environment." unless ENV["RAILS_ENV"] == "test"
abort "Run bin/ci with the Compose test database and no DATABASE_URL override." if ENV.key?("DATABASE_URL")

CI.run do
  step "Prepare the test database", "bin/rails db:prepare"
  step "Ruby style", "bundle exec rubocop"
  step "Rails security", "bundle exec brakeman --quiet --no-pager"
  step "RSpec", "bundle exec rspec"
end
