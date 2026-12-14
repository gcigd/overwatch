require "rails_helper"

RSpec.describe User, type: :model do
  let(:now) { Time.current }
  let(:user) do
    described_class.new(email: "reader@example.test", email_key: "lookup", username: "public_name", age_confirmed_at: now)
  end

  def build_acceptances
    LegalAcceptance::CURRENT_VERSIONS.each do |document, version|
      user.legal_acceptances.build(document:, version:, accepted_at: now)
    end
  end

  it "requires the complete current version pair and an age declaration on creation" do
    user.age_confirmed_at = nil
    user.legal_acceptances.build(document: "terms", version: "previous", accepted_at: now)

    expect(user).not_to be_valid
    expect(user.errors.of_kind?(:age_confirmed_at, :blank)).to be(true)
    expect(user.errors.of_kind?(:base, :legal_versions)).to be(true)
  end

  it "validates the username format, boundaries and reserved names" do
    build_acceptances

    %w[ab 1reader Reader test@reader admin security].each do |invalid|
      user.username = invalid
      expect(user).not_to be_valid
      expect(user.errors[:username]).not_to be_empty
    end

    user.username = "a" * 25
    expect(user).not_to be_valid
    user.username = "a" * 24
    expect(user).to be_valid
  end

  it "keeps the public username permanent after persistence" do
    build_acceptances
    user.save!

    expect { user.update!(username: "different_name") }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    expect(user.reload.username).to eq("public_name")
  end
end
