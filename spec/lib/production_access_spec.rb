require "rails_helper"
require "tmpdir"
require Rails.root.join("lib/overwatch/production_access").to_s

RSpec.describe Overwatch::ProductionAccess do
  let(:version) { "fixture-1" }
  let(:today) { Date.new(2026, 12, 13) }
  let(:document) do
    {
      "effectiveDate" => "2026-12-12",
      "sections" => [{ "heading" => "Fixture heading", "blocks" => [{ "text" => "Local test content." }] }]
    }
  end
  let(:environment) do
    {
      "DYNO" => "web.1",
      "LUMETRAL_PARTICIPATION_OPEN" => "1",
      "LUMETRAL_TERMS_VERSION" => version,
      "LUMETRAL_PRIVACY_VERSION" => version,
      "LUMETRAL_MAILGUN_SMTP_HOST" => "smtp.eu.mailgun.org",
      "LUMETRAL_MAILGUN_SMTP_USERNAME" => "synthetic@example.test",
      "LUMETRAL_MAILGUN_SMTP_PASSWORD" => "synthetic-password"
    }
  end

  around do |example|
    Dir.mktmpdir do |path|
      @directory = Pathname(path)
      example.run
    end
  end

  def write_snapshot(terms: document, privacy: document)
    @directory.join("#{version}.json").write(JSON.generate(
      domain: "lumetral.com", contact: "contacto@lumetral.com", terms:, privacy:
    ))
  end

  def settings(env = environment)
    described_class.new(env, legal_directory: @directory, today:)
  end

  it "requires an explicit opening and authenticates through Mailgun with verified STARTTLS" do
    write_snapshot

    read_only = settings(environment.except("LUMETRAL_PARTICIPATION_OPEN"))
    expect(read_only).not_to be_open
    expect(read_only.documents.keys).to eq(%w[terms privacy])
    expect(read_only.smtp_settings).to be_nil

    open = settings
    expect(open).to be_open
    expect(open.smtp_settings).to include(address: "smtp.eu.mailgun.org", port: 587,
      authentication: :plain, enable_starttls: true, enable_starttls_auto: false,
      openssl_verify_mode: "peer", open_timeout: 5, read_timeout: 5)
    expect(described_class::SENDER).to eq("noreply@lumetral.com")
  end

  it "keeps participation closed without the router context or complete Mailgun settings" do
    write_snapshot

    expect(settings(environment.except("DYNO"))).not_to be_open
    expect(settings(environment.merge("LUMETRAL_MAILGUN_SMTP_PASSWORD" => " "))).not_to be_open
    expect(settings(environment.merge("LUMETRAL_MAILGUN_SMTP_HOST" => "smtp.example.test"))).not_to be_open
  end

  it "keeps the entire legal pair unavailable when only one selected document is valid" do
    write_snapshot(privacy: document.merge("effectiveDate" => "2026-12-14"))
    expect(settings.documents).to be_empty
    expect(settings).not_to be_open

    write_snapshot
    expect(settings(environment.merge("LUMETRAL_PRIVACY_VERSION" => "missing")).documents).to be_empty
    expect(settings(environment.merge("LUMETRAL_PRIVACY_VERSION" => "../fixture-1")).documents).to be_empty
    expect(settings(environment.merge("LUMETRAL_PRIVACY_VERSION" => "lumetral-draft-v3")).documents).to be_empty
  end

  it "rejects the unresolved operator and processing-region markers" do
    blocks = [{ "text" => "[Legal name of the responsible person or entity] is the operator." }]
    write_snapshot(terms: document.merge("sections" => [{ "heading" => "Operator", "blocks" => blocks }]))
    expect(settings.documents).to be_empty

    blocks = [{ "items" => ["[Specify the actual regions for the application, database, images, backups and email.]"] }]
    write_snapshot(privacy: document.merge("sections" => [{ "heading" => "Regions", "blocks" => blocks }]))
    expect(settings.documents).to be_empty
  end
end
