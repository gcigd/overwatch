require_relative "published_legal_documents"

module Overwatch
  class ProductionAccess
    MAILGUN_HOSTS = %w[smtp.mailgun.org smtp.eu.mailgun.org smtp.au.mailgun.org].freeze
    SENDER = "noreply@lumetral.com".freeze

    attr_reader :documents, :smtp_settings, :diagnostics

    def initialize(env, legal_directory:, today: Date.today)
      @diagnostics = []
      @requested = env["LUMETRAL_PARTICIPATION_OPEN"] == "1"
      @documents = load_documents(env, legal_directory, today)
      return unless @requested

      @diagnostics << "Heroku router is required for participation" if env["DYNO"].to_s.empty?
      @diagnostics << "Published legal documents are required for participation" if @documents.empty?
      @smtp_settings = mailgun_settings(env)
    end

    def open?
      @requested && @diagnostics.empty?
    end

    private

    def load_documents(env, directory, today)
      versions = { "terms" => env["LUMETRAL_TERMS_VERSION"], "privacy" => env["LUMETRAL_PRIVACY_VERSION"] }
      return {}.freeze if versions.values.all? { |version| version.to_s.empty? }

      PublishedLegalDocuments.load(versions, directory:, today:)
    rescue PublishedLegalDocuments::InvalidDocuments => error
      @diagnostics << error.message
      {}.freeze
    end

    def mailgun_settings(env)
      host = env["LUMETRAL_MAILGUN_SMTP_HOST"]
      username = env["LUMETRAL_MAILGUN_SMTP_USERNAME"]
      password = env["LUMETRAL_MAILGUN_SMTP_PASSWORD"]
      unless MAILGUN_HOSTS.include?(host) && !username.to_s.strip.empty? && !password.to_s.strip.empty?
        @diagnostics << "Mailgun host and SMTP credentials are required for participation"
        return
      end

      {
        address: host, port: 587, domain: "lumetral.com", user_name: username, password:,
        authentication: :plain, enable_starttls: true, enable_starttls_auto: false,
        openssl_verify_mode: "peer", open_timeout: 5, read_timeout: 5
      }
    end
  end
end
