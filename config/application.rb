require_relative "boot"
require_relative "../lib/overwatch/heroku_request"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
# require "active_job/railtie"
require "active_record/railtie"
# require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
# require "action_cable/engine"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Overwatch
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Action Mailer delivery logs can contain the entire access message.
    config.action_mailer.logger = nil
    config.action_mailer.default_options = { from: "access@example.test" }
    config.i18n.available_locales = [:en]
    config.i18n.default_locale = :en
    config.x.lumetral.public_origin = ENV["LUMETRAL_PUBLIC_ORIGIN"]
    config.x.lumetral.trust_heroku_router = false

    # Rails can log malformed request bodies before parameter filters run.
    config.middleware.insert_before Rails::Rack::Logger, Rails::Rack::SilenceRequest,
      path: %r{\A/+(?:(?:access|onboarding|(?:channels|events)/+create/+new)(?:[./]|\z)|events/+[^/]+/*\z)}
    config.middleware.insert_before 0, Overwatch::HerokuRequest

    initializer "overwatch.encryption_keys", before: "active_record_encryption.configuration" do |app|
      keys = app.config.active_record.encryption
      keys.primary_key = app.key_generator.generate_key("active record encryption primary key", 32).unpack1("H*")
      keys.key_derivation_salt = app.key_generator.generate_key("active record encryption salt", 32).unpack1("H*")
    end

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Don't generate system test files.
    config.generators.system_tests = nil
  end
end
